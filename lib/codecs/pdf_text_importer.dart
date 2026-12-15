import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/screenplay_document.dart';
import 'smart_text_importer.dart';

class PdfTextImporter {
  static Future<ScreenplayDocument> importPdfFile({
    required String id,
    required String filePath,
    String? fallbackTitle,
    DateTime? lastModified,
  }) async {
    final extracted = await extractTextFromFile(filePath);
    if (extracted.trim().isEmpty) {
      throw const FormatException(
        'No extractable text found in PDF (it may be a scanned image).',
      );
    }

    return SmartTextImporter.importPlainText(
      id: id,
      rawText: extracted,
      filePath: filePath,
      fallbackTitle: fallbackTitle,
      lastModified: lastModified,
    );
  }

  static Future<String> extractTextFromFile(String filePath) async {
    if (!Platform.isWindows) {
      try {
        final result = await Process.run(
          'pdftotext',
          ['-layout', filePath, '-'],
        );
        if (result.exitCode == 0 && result.stdout is String) {
          final text = result.stdout as String;
          if (text.trim().isNotEmpty) {
            return text;
          }
        }
      } on ProcessException {
        // Fall through to built-in parser when pdftotext is unavailable.
      }
    }

    final bytes = await File(filePath).readAsBytes();
    return extractTextFromBytes(bytes);
  }

  static String extractTextFromBytes(Uint8List bytes) {
    final parsed = _parsePdfObjects(bytes);
    final cmapsByObj = <int, Map<int, String>>{};
    final globalCmap = <int, String>{};

    // 1. Parse all ToUnicode CMap streams
    for (final entry in parsed.streams.entries) {
      final streamText = latin1.decode(entry.value, allowInvalid: true);
      if (streamText.contains('beginbfchar') ||
          streamText.contains('beginbfrange')) {
        final cmap = _parseToUnicodeCmap(streamText);
        if (cmap.isNotEmpty) {
          cmapsByObj[entry.key] = cmap;
          globalCmap.addAll(cmap);
        }
      }
    }

    // 2. Map font object IDs -> ToUnicode CMap
    final cmapByFontObj = <int, Map<int, String>>{};
    final toUnicodeRef = RegExp(r'/ToUnicode\s+(\d+)\s+\d+\s+R');
    for (final entry in parsed.headers.entries) {
      final match = toUnicodeRef.firstMatch(entry.value);
      if (match != null) {
        final cmapObjId = int.tryParse(match.group(1)!);
        if (cmapObjId != null && cmapsByObj.containsKey(cmapObjId)) {
          cmapByFontObj[entry.key] = cmapsByObj[cmapObjId]!;
        }
      }
    }

    // 3. Collect font resource aliases (/F20 -> 20 0 R) across Page/Pages dicts
    final cmapByFontAlias = <String, Map<int, String>>{};
    final fontAliasRef = RegExp(r'/(F[A-Za-z0-9_.-]*)\s+(\d+)\s+\d+\s+R');
    for (final header in parsed.headers.values) {
      for (final m in fontAliasRef.allMatches(header)) {
        final alias = m.group(1)!;
        final fontObjId = int.tryParse(m.group(2)!);
        if (fontObjId != null && cmapByFontObj.containsKey(fontObjId)) {
          cmapByFontAlias[alias] = cmapByFontObj[fontObjId]!;
        }
      }
    }

    // 4. Determine ordered content streams via /Type /Page objects
    final orderedStreamIds = <int>[];
    final seenStreams = <int>{};
    final pageTypeRegex = RegExp(r'/Type\s*/Page\b(?!s)');
    final singleContentsRegex = RegExp(r'/Contents\s+(\d+)\s+\d+\s+R');
    final arrayContentsRegex = RegExp(r'/Contents\s*\[([^\]]+)\]');
    final objRefRegex = RegExp(r'(\d+)\s+\d+\s+R');

    final sortedObjIds = parsed.headers.keys.toList()..sort();
    for (final objId in sortedObjIds) {
      final header = parsed.headers[objId]!;
      if (!pageTypeRegex.hasMatch(header)) continue;

      final singleMatch = singleContentsRegex.firstMatch(header);
      if (singleMatch != null) {
        final cid = int.tryParse(singleMatch.group(1)!);
        if (cid != null &&
            parsed.streams.containsKey(cid) &&
            seenStreams.add(cid)) {
          orderedStreamIds.add(cid);
        }
        continue;
      }

      final arrayMatch = arrayContentsRegex.firstMatch(header);
      if (arrayMatch != null) {
        for (final ref in objRefRegex.allMatches(arrayMatch.group(1)!)) {
          final cid = int.tryParse(ref.group(1)!);
          if (cid != null &&
              parsed.streams.containsKey(cid) &&
              seenStreams.add(cid)) {
            orderedStreamIds.add(cid);
          }
        }
      }
    }

    // Fallback: walk all non-CMap streams in object order if /Type /Page wasn't matched
    if (orderedStreamIds.isEmpty) {
      for (final objId in sortedObjIds) {
        if (parsed.streams.containsKey(objId) &&
            !cmapsByObj.containsKey(objId)) {
          orderedStreamIds.add(objId);
        }
      }
    }

    final pageOutputs = <String>[];
    for (final streamId in orderedStreamIds) {
      final streamBytes = parsed.streams[streamId];
      if (streamBytes == null) continue;
      final content = latin1.decode(streamBytes, allowInvalid: true);
      final extracted = _extractFromContentStream(
        content,
        cmapByFontAlias: cmapByFontAlias,
        fallbackCmap: globalCmap,
      );
      if (extracted.trim().isNotEmpty) {
        pageOutputs.add(extracted);
      }
    }

    final joined = pageOutputs.join('\n\n').trim();
    if (joined.isNotEmpty) {
      return joined;
    }

    // Last-resort fallback for uncompressed plain text PDFs
    final latin = latin1.decode(bytes, allowInvalid: true);
    return _extractFromContentStream(
      latin,
      cmapByFontAlias: cmapByFontAlias,
      fallbackCmap: globalCmap,
    ).trim();
  }

  static _ParsedPdf _parsePdfObjects(Uint8List bytes) {
    final latin = latin1.decode(bytes, allowInvalid: true);
    final headers = <int, String>{};
    final streams = <int, Uint8List>{};

    final objStartRegex = RegExp(r'(?:^|[\r\n\s])(\d+)\s+\d+\s+obj\b');
    final endObjRegex = RegExp(r'\bendobj\b');
    final streamWordRegex = RegExp(r'\bstream\r?\n');
    final endStreamRegex = RegExp(r'\bendstream\b');

    for (final match in objStartRegex.allMatches(latin)) {
      final objId = int.tryParse(match.group(1)!);
      if (objId == null) continue;
      final bodyStart = match.end;

      final streamMatch = streamWordRegex.firstMatch(latin.substring(bodyStart));
      final endObjMatch = endObjRegex.firstMatch(latin.substring(bodyStart));
      if (endObjMatch == null) continue;

      if (streamMatch != null && streamMatch.start < endObjMatch.start) {
        final headerText = latin.substring(bodyStart, bodyStart + streamMatch.start);
        headers[objId] = headerText;

        final dataStart = bodyStart + streamMatch.end;
        final endStreamMatch = endStreamRegex.firstMatch(latin.substring(dataStart));
        if (endStreamMatch != null) {
          var dataEnd = dataStart + endStreamMatch.start;
          while (dataEnd > dataStart &&
              (bytes[dataEnd - 1] == 0x0A || bytes[dataEnd - 1] == 0x0D)) {
            dataEnd--;
          }
          if (dataEnd > dataStart) {
            final rawSlice = Uint8List.sublistView(bytes, dataStart, dataEnd);
            streams[objId] = _maybeInflateStream(headerText, rawSlice);
          }
        }
      } else {
        headers[objId] = latin.substring(bodyStart, bodyStart + endObjMatch.start);
      }
    }

    return _ParsedPdf(headers: headers, streams: streams);
  }

  static Uint8List _maybeInflateStream(String header, Uint8List rawSlice) {
    final isFlate = header.contains('/FlateDecode');
    if (isFlate) {
      try {
        return Uint8List.fromList(zlib.decode(rawSlice));
      } catch (_) {
        try {
          return Uint8List.fromList(ZLibCodec(raw: true).decode(rawSlice));
        } catch (_) {
          return rawSlice;
        }
      }
    }

    if (rawSlice.length > 2 && rawSlice[0] == 0x78) {
      try {
        return Uint8List.fromList(zlib.decode(rawSlice));
      } catch (_) {
        return rawSlice;
      }
    }
    return rawSlice;
  }

  static Map<int, String> _parseToUnicodeCmap(String cmapText) {
    final map = <int, String>{};

    final bfCharBlock = RegExp(r'beginbfchar\s*([\s\S]*?)\s*endbfchar');
    final hexPair = RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>');
    for (final block in bfCharBlock.allMatches(cmapText)) {
      for (final pair in hexPair.allMatches(block.group(1)!)) {
        final src = int.tryParse(pair.group(1)!, radix: 16);
        final dst = _decodeUtf16BeHex(pair.group(2)!);
        if (src != null && dst.isNotEmpty) {
          map[src] = dst;
        }
      }
    }

    final bfRangeBlock = RegExp(r'beginbfrange\s*([\s\S]*?)\s*endbfrange');
    final rangeDirect =
        RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>');
    final rangeArray =
        RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*\[([^\]]+)\]');
    final hexItem = RegExp(r'<([0-9A-Fa-f]+)>');

    for (final block in bfRangeBlock.allMatches(cmapText)) {
      final body = block.group(1)!;
      for (final m in rangeDirect.allMatches(body)) {
        final start = int.tryParse(m.group(1)!, radix: 16);
        final end = int.tryParse(m.group(2)!, radix: 16);
        final dstStart = int.tryParse(m.group(3)!, radix: 16);
        if (start != null && end != null && dstStart != null && end >= start) {
          for (int c = start; c <= end && (c - start) < 4096; c++) {
            map[c] = String.fromCharCode(dstStart + (c - start));
          }
        }
      }
      for (final m in rangeArray.allMatches(body)) {
        final start = int.tryParse(m.group(1)!, radix: 16);
        final end = int.tryParse(m.group(2)!, radix: 16);
        if (start != null && end != null && end >= start) {
          final items = hexItem.allMatches(m.group(3)!).toList();
          for (int i = 0; i < items.length && (start + i) <= end; i++) {
            final dst = _decodeUtf16BeHex(items[i].group(1)!);
            if (dst.isNotEmpty) {
              map[start + i] = dst;
            }
          }
        }
      }
    }

    return map;
  }

  static String _decodeUtf16BeHex(String hex) {
    final cleaned = hex.replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) return '';
    if (cleaned.length <= 2) {
      final code = int.tryParse(cleaned, radix: 16);
      return code == null ? '' : String.fromCharCode(code);
    }
    final units = <int>[];
    for (int i = 0; i + 3 < cleaned.length; i += 4) {
      final unit = int.tryParse(cleaned.substring(i, i + 4), radix: 16);
      if (unit != null && unit != 0) {
        units.add(unit);
      }
    }
    return String.fromCharCodes(units);
  }

  static String _extractFromContentStream(
    String content, {
    required Map<String, Map<int, String>> cmapByFontAlias,
    required Map<int, String> fallbackCmap,
  }) {
    final out = StringBuffer();
    final btEtRegex = RegExp(r'\bBT\b([\s\S]*?)\bET\b');

    double lastEmittedX = 0.0;
    double lastEmittedY = double.nan;

    for (final blockMatch in btEtRegex.allMatches(content)) {
      final block = blockMatch.group(1) ?? '';
      final tokens = _tokenizePdfOps(block);

      Map<int, String>? activeCmap =
          fallbackCmap.isNotEmpty ? fallbackCmap : null;
      double lineStartX = 0.0;
      double lineStartY = 0.0;
      double tmX = 0.0;
      double tmY = 0.0;
      double leading = 12.0;
      bool isRotated = false;

      final operandStack = <_PdfToken>[];

      void emitTextPieces(List<_PdfTextPiece> pieces) {
        if (isRotated) return; // Skip diagonal watermarks

        final decodedBuf = StringBuffer();
        for (final piece in pieces) {
          if (piece.kerningAdjust <= -150.0 &&
              decodedBuf.isNotEmpty &&
              !decodedBuf.toString().endsWith(' ')) {
            decodedBuf.write(' ');
          }
          decodedBuf.write(_decodeBytesWithCmap(piece.bytes, activeCmap));
        }

        final text = decodedBuf.toString();
        if (text.isEmpty) return;

        // Skip top-right running page numbers (e.g., "2.", "3.")
        if (tmY > 742.0 &&
            tmX > 470.0 &&
            RegExp(r'^\d+\.?$').hasMatch(text.trim())) {
          return;
        }

        const charWidth = 7.2; // 12pt Courier monospace width
        const leftMargin = 72.0;

        if (lastEmittedY.isNaN) {
          final indent = ((tmX - leftMargin) / charWidth).round().clamp(0, 45);
          if (indent > 0) out.write(' ' * indent);
        } else if ((tmY - lastEmittedY).abs() > 2.5) {
          out.writeln();
          if (lastEmittedY - tmY > 18.0) {
            out.writeln();
          }
          final indent = ((tmX - leftMargin) / charWidth).round().clamp(0, 45);
          if (indent > 0) out.write(' ' * indent);
        } else if (tmX - lastEmittedX > 4.0) {
          final gapSpaces =
              ((tmX - lastEmittedX) / charWidth).round().clamp(1, 30);
          out.write(' ' * gapSpaces);
        }

        out.write(text);
        lastEmittedY = tmY;
        lastEmittedX = tmX + text.length * charWidth;
        tmX = lastEmittedX;
      }

      for (final tok in tokens) {
        if (tok.kind != _TokenKind.operator) {
          operandStack.add(tok);
          continue;
        }

        final op = tok.text;
        switch (op) {
          case 'Tf':
            if (operandStack.length >= 2) {
              final fontTok = operandStack[operandStack.length - 2];
              if (fontTok.kind == _TokenKind.name) {
                activeCmap = cmapByFontAlias[fontTok.text] ??
                    (fallbackCmap.isNotEmpty ? fallbackCmap : null);
              }
            }
            break;
          case 'Tm':
            if (operandStack.length >= 6) {
              final b = operandStack[operandStack.length - 5].numVal ?? 0.0;
              final c = operandStack[operandStack.length - 4].numVal ?? 0.0;
              final e = operandStack[operandStack.length - 2].numVal ?? 0.0;
              final f = operandStack[operandStack.length - 1].numVal ?? 0.0;
              isRotated = b.abs() > 0.05 || c.abs() > 0.05;
              lineStartX = tmX = e;
              lineStartY = tmY = f;
            }
            break;
          case 'Td':
            if (operandStack.length >= 2) {
              final tx = operandStack[operandStack.length - 2].numVal ?? 0.0;
              final ty = operandStack[operandStack.length - 1].numVal ?? 0.0;
              lineStartX += tx;
              lineStartY += ty;
              tmX = lineStartX;
              tmY = lineStartY;
            }
            break;
          case 'TD':
            if (operandStack.length >= 2) {
              final tx = operandStack[operandStack.length - 2].numVal ?? 0.0;
              final ty = operandStack[operandStack.length - 1].numVal ?? 0.0;
              leading = -ty;
              lineStartX += tx;
              lineStartY += ty;
              tmX = lineStartX;
              tmY = lineStartY;
            }
            break;
          case 'TL':
            if (operandStack.isNotEmpty) {
              leading = operandStack.last.numVal ?? leading;
            }
            break;
          case 'T*':
            lineStartY -= leading;
            tmX = lineStartX;
            tmY = lineStartY;
            break;
          case 'Tj':
            if (operandStack.isNotEmpty && operandStack.last.bytes != null) {
              emitTextPieces([_PdfTextPiece(bytes: operandStack.last.bytes!)]);
            }
            break;
          case 'TJ':
            if (operandStack.isNotEmpty && operandStack.last.array != null) {
              final pieces = <_PdfTextPiece>[];
              double pendingKern = 0.0;
              for (final item in operandStack.last.array!) {
                if (item.numVal != null) {
                  pendingKern += item.numVal!;
                } else if (item.bytes != null) {
                  pieces.add(_PdfTextPiece(
                    bytes: item.bytes!,
                    kerningAdjust: pendingKern,
                  ));
                  pendingKern = 0.0;
                }
              }
              emitTextPieces(pieces);
            }
            break;
          case "'":
            lineStartY -= leading;
            tmX = lineStartX;
            tmY = lineStartY;
            if (operandStack.isNotEmpty && operandStack.last.bytes != null) {
              emitTextPieces([_PdfTextPiece(bytes: operandStack.last.bytes!)]);
            }
            break;
          case '"':
            lineStartY -= leading;
            tmX = lineStartX;
            tmY = lineStartY;
            if (operandStack.isNotEmpty && operandStack.last.bytes != null) {
              emitTextPieces([_PdfTextPiece(bytes: operandStack.last.bytes!)]);
            }
            break;
        }
        operandStack.clear();
      }
    }

    return out.toString();
  }

  static String _decodeBytesWithCmap(
    Uint8List rawBytes,
    Map<int, String>? cmap,
  ) {
    if (rawBytes.isEmpty) return '';
    if (cmap != null && cmap.isNotEmpty) {
      if (rawBytes.length >= 2 && rawBytes.length.isEven) {
        final buf = StringBuffer();
        int hits = 0;
        for (int i = 0; i + 1 < rawBytes.length; i += 2) {
          final cid = (rawBytes[i] << 8) | rawBytes[i + 1];
          final mapped = cmap[cid];
          if (mapped != null) {
            buf.write(mapped);
            hits++;
          } else if (cid >= 0x20 && cid <= 0x7E) {
            buf.writeCharCode(cid);
          }
        }
        if (hits > 0) {
          return buf.toString();
        }
      }

      // Single-byte CID fallback
      final singleBuf = StringBuffer();
      int singleHits = 0;
      for (final b in rawBytes) {
        final mapped = cmap[b];
        if (mapped != null) {
          singleBuf.write(mapped);
          singleHits++;
        } else if (b >= 0x20 && b <= 0x7E) {
          singleBuf.writeCharCode(b);
        }
      }
      if (singleHits > 0) {
        return singleBuf.toString();
      }
    }

    // Standard single-byte WinAnsi / Latin-1 text
    final buf = StringBuffer();
    for (final b in rawBytes) {
      if (b == 0x09 || b == 0x0A || b == 0x0D || (b >= 0x20 && b <= 0xFF)) {
        buf.writeCharCode(b);
      }
    }
    return buf.toString();
  }

  static List<_PdfToken> _tokenizePdfOps(String input) {
    final tokens = <_PdfToken>[];
    int i = 0;
    final len = input.length;

    while (i < len) {
      final ch = input.codeUnitAt(i);
      if (ch <= 0x20) {
        i++;
        continue;
      }

      // Comment % ...
      if (ch == 0x25) {
        while (i < len && input.codeUnitAt(i) != 0x0A && input.codeUnitAt(i) != 0x0D) {
          i++;
        }
        continue;
      }

      // Literal string (...)
      if (ch == 0x28) {
        final parsed = _readLiteralBytes(input, i);
        tokens.add(_PdfToken.bytes(parsed.bytes));
        i = parsed.nextIndex;
        continue;
      }

      // Hex string <...> or dict <<...>>
      if (ch == 0x3C) {
        if (i + 1 < len && input.codeUnitAt(i + 1) == 0x3C) {
          i += 2;
          continue;
        }
        final endHex = input.indexOf('>', i + 1);
        if (endHex == -1) break;
        final hexStr = input.substring(i + 1, endHex).replaceAll(RegExp(r'\s+'), '');
        final outBytes = <int>[];
        for (int j = 0; j < hexStr.length; j += 2) {
          final pair = j + 1 < hexStr.length
              ? hexStr.substring(j, j + 2)
              : '${hexStr[j]}0';
          final val = int.tryParse(pair, radix: 16);
          if (val != null) outBytes.add(val);
        }
        tokens.add(_PdfToken.bytes(Uint8List.fromList(outBytes)));
        i = endHex + 1;
        continue;
      }

      if (ch == 0x3E) {
        i++;
        continue;
      }

      // Array [...]
      if (ch == 0x5B) {
        final items = <_PdfToken>[];
        i++;
        while (i < len) {
          final c = input.codeUnitAt(i);
          if (c <= 0x20) {
            i++;
            continue;
          }
          if (c == 0x5D) {
            i++;
            break;
          }
          if (c == 0x28) {
            final parsed = _readLiteralBytes(input, i);
            items.add(_PdfToken.bytes(parsed.bytes));
            i = parsed.nextIndex;
            continue;
          }
          if (c == 0x3C) {
            final endHex = input.indexOf('>', i + 1);
            if (endHex == -1) {
              i = len;
              break;
            }
            final hexStr =
                input.substring(i + 1, endHex).replaceAll(RegExp(r'\s+'), '');
            final outBytes = <int>[];
            for (int j = 0; j < hexStr.length; j += 2) {
              final pair = j + 1 < hexStr.length
                  ? hexStr.substring(j, j + 2)
                  : '${hexStr[j]}0';
              final val = int.tryParse(pair, radix: 16);
              if (val != null) outBytes.add(val);
            }
            items.add(_PdfToken.bytes(Uint8List.fromList(outBytes)));
            i = endHex + 1;
            continue;
          }
          final start = i;
          while (i < len &&
              input.codeUnitAt(i) > 0x20 &&
              input.codeUnitAt(i) != 0x5D &&
              input.codeUnitAt(i) != 0x28 &&
              input.codeUnitAt(i) != 0x3C) {
            i++;
          }
          final word = input.substring(start, i);
          final numVal = double.tryParse(word);
          if (numVal != null) {
            items.add(_PdfToken.number(numVal));
          }
        }
        tokens.add(_PdfToken.array(items));
        continue;
      }

      // Name /Foo
      if (ch == 0x2F) {
        final start = i + 1;
        i++;
        while (i < len &&
            input.codeUnitAt(i) > 0x20 &&
            !'()<>[]{}/%'.contains(input[i])) {
          i++;
        }
        tokens.add(_PdfToken.name(input.substring(start, i)));
        continue;
      }

      // Number or operator
      final start = i;
      while (i < len &&
          input.codeUnitAt(i) > 0x20 &&
          !'()<>[]{}/%'.contains(input[i])) {
        i++;
      }
      final word = input.substring(start, i);
      final numVal = double.tryParse(word);
      if (numVal != null) {
        tokens.add(_PdfToken.number(numVal));
      } else {
        tokens.add(_PdfToken.operator(word));
      }
    }

    return tokens;
  }

  static ({Uint8List bytes, int nextIndex}) _readLiteralBytes(
    String input,
    int openIndex,
  ) {
    final out = <int>[];
    int depth = 1;
    int i = openIndex + 1;
    final len = input.length;

    while (i < len && depth > 0) {
      final ch = input.codeUnitAt(i);
      if (ch == 0x5C && i + 1 < len) {
        final next = input.codeUnitAt(i + 1);
        i += 2;
        switch (next) {
          case 0x6E: // n
            out.add(0x0A);
            break;
          case 0x72: // r
            out.add(0x0D);
            break;
          case 0x74: // t
            out.add(0x09);
            break;
          case 0x62: // b
            out.add(0x08);
            break;
          case 0x66: // f
            out.add(0x0C);
            break;
          case 0x0A: // line continuation \LF
            break;
          case 0x0D: // line continuation \CR or \CRLF
            if (i < len && input.codeUnitAt(i) == 0x0A) i++;
            break;
          default:
            if (next >= 0x30 && next <= 0x37) {
              var oct = String.fromCharCode(next);
              for (int j = 0; j < 2 && i < len; j++) {
                final d = input.codeUnitAt(i);
                if (d >= 0x30 && d <= 0x37) {
                  oct += String.fromCharCode(d);
                  i++;
                } else {
                  break;
                }
              }
              out.add(int.parse(oct, radix: 8) & 0xFF);
            } else {
              out.add(next & 0xFF);
            }
        }
      } else if (ch == 0x28) {
        depth++;
        out.add(0x28);
        i++;
      } else if (ch == 0x29) {
        depth--;
        if (depth > 0) out.add(0x29);
        i++;
      } else {
        out.add(ch & 0xFF);
        i++;
      }
    }

    return (bytes: Uint8List.fromList(out), nextIndex: i);
  }
}

class _ParsedPdf {
  const _ParsedPdf({required this.headers, required this.streams});
  final Map<int, String> headers;
  final Map<int, Uint8List> streams;
}

enum _TokenKind { name, number, bytes, array, operator }

class _PdfToken {
  const _PdfToken._(
    this.kind, {
    this.text = '',
    this.numVal,
    this.bytes,
    this.array,
  });

  factory _PdfToken.name(String name) =>
      _PdfToken._(_TokenKind.name, text: name);
  factory _PdfToken.number(double val) =>
      _PdfToken._(_TokenKind.number, numVal: val);
  factory _PdfToken.bytes(Uint8List data) =>
      _PdfToken._(_TokenKind.bytes, bytes: data);
  factory _PdfToken.array(List<_PdfToken> items) =>
      _PdfToken._(_TokenKind.array, array: items);
  factory _PdfToken.operator(String op) =>
      _PdfToken._(_TokenKind.operator, text: op);

  final _TokenKind kind;
  final String text;
  final double? numVal;
  final Uint8List? bytes;
  final List<_PdfToken>? array;
}

class _PdfTextPiece {
  const _PdfTextPiece({required this.bytes, this.kerningAdjust = 0.0});
  final Uint8List bytes;
  final double kerningAdjust;
}
