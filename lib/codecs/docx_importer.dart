import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import '../models/screenplay_document.dart';
import 'smart_text_importer.dart';

class DocxImporter {
  static const int _maxXmlBytes = 50 * 1024 * 1024;
  static const double _twipsPerCourierChar = 144.0;
  static const int _tabStopWidth = 5;

  static Future<ScreenplayDocument> importDocxFile({
    required String id,
    required String filePath,
    String? fallbackTitle,
    DateTime? lastModified,
  }) async {
    final bytes = await File(filePath).readAsBytes();
    return importDocxBytes(
      id: id,
      bytes: bytes,
      fallbackTitle: fallbackTitle,
      lastModified: lastModified,
    );
  }

  static ScreenplayDocument importDocxBytes({
    required String id,
    required Uint8List bytes,
    String? fallbackTitle,
    DateTime? lastModified,
  }) {
    final plainText = extractPlainText(bytes);
    return SmartTextImporter.importPlainText(
      id: id,
      rawText: plainText,
      filePath: null,
      fallbackTitle: fallbackTitle,
      lastModified: lastModified,
    );
  }

  static String extractPlainText(Uint8List zipBytes) {
    final entries = _readZipEntries(zipBytes);
    final docBytes = entries['word/document.xml'];
    if (docBytes == null) {
      throw const FormatException(
        'Not a valid .docx file (missing word/document.xml).',
      );
    }

    final stylesBytes = entries['word/styles.xml'];
    final styles = stylesBytes != null
        ? _parseStyles(utf8.decode(stylesBytes, allowMalformed: true))
        : const <String, _ParagraphStyle>{};

    final xmlText = utf8.decode(docBytes, allowMalformed: true);
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(xmlText);
    } on XmlException catch (e) {
      throw FormatException('Malformed word/document.xml: ${e.message}');
    }

    final body = _findFirstDescendant(doc.rootElement, 'body') ?? doc.rootElement;
    final lines = <String>[];
    _collectBlocks(body, styles, lines);
    return lines.join('\n');
  }

  static Map<String, _ParagraphStyle> _parseStyles(String rawXml) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(rawXml);
    } on XmlException {
      return const <String, _ParagraphStyle>{};
    }

    final styles = <String, _ParagraphStyle>{};
    for (final el in doc.rootElement.descendants.whereType<XmlElement>()) {
      if (el.name.local != 'style') continue;
      final styleType = (_attr(el, 'type') ?? '').toLowerCase();
      if (styleType.isNotEmpty && styleType != 'paragraph') continue;
      final styleId = _attr(el, 'styleId');
      if (styleId == null || styleId.isEmpty) continue;

      final basedOnEl = _findDirectChild(el, 'basedOn');
      final basedOn = basedOnEl != null ? _attr(basedOnEl, 'val') : null;
      final pPr = _findDirectChild(el, 'pPr');
      final props = pPr != null ? _parseParagraphProps(pPr) : const _ParagraphProps();
      styles[styleId] = _ParagraphStyle(basedOn: basedOn, props: props);
    }
    return styles;
  }

  static _ParagraphProps _resolveProps(
    XmlElement? pPr,
    Map<String, _ParagraphStyle> styles,
  ) {
    final direct = pPr != null ? _parseParagraphProps(pPr) : const _ParagraphProps();
    var merged = const _ParagraphProps();

    final startStyle = direct.styleId;
    if (startStyle != null && styles.containsKey(startStyle)) {
      final chain = <_ParagraphProps>[];
      final seen = <String>{};
      String? cur = startStyle;
      while (cur != null && seen.add(cur) && chain.length < 16) {
        final st = styles[cur];
        if (st == null) break;
        chain.add(st.props);
        cur = st.basedOn;
      }
      for (int i = chain.length - 1; i >= 0; i--) {
        merged = merged.merge(chain[i]);
      }
    }
    return merged.merge(direct);
  }

  static _ParagraphProps _parseParagraphProps(XmlElement pPr) {
    String? styleId;
    int? leftTwips;
    int? firstLineTwips;
    int? hangingTwips;
    String? alignment;
    bool? pageBreakBefore;

    for (final child in pPr.childElements) {
      switch (child.name.local) {
        case 'pStyle':
          styleId = _attr(child, 'val');
        case 'ind':
          final leftRaw = _attr(child, 'left') ?? _attr(child, 'start');
          final firstRaw = _attr(child, 'firstLine');
          final hangRaw = _attr(child, 'hanging');
          if (leftRaw != null) leftTwips = _parseTwips(leftRaw);
          if (firstRaw != null) firstLineTwips = _parseTwips(firstRaw);
          if (hangRaw != null) hangingTwips = _parseTwips(hangRaw);
        case 'jc':
          alignment = _attr(child, 'val')?.toLowerCase();
        case 'pageBreakBefore':
          final val = (_attr(child, 'val') ?? '1').toLowerCase();
          pageBreakBefore = val != '0' && val != 'false' && val != 'off';
      }
    }

    return _ParagraphProps(
      styleId: styleId,
      leftTwips: leftTwips,
      firstLineTwips: firstLineTwips,
      hangingTwips: hangingTwips,
      alignment: alignment,
      pageBreakBefore: pageBreakBefore,
    );
  }

  static int? _parseTwips(String raw) {
    final trimmed = raw.trim();
    final direct = int.tryParse(trimmed);
    if (direct != null) return direct;
    final asDouble = double.tryParse(trimmed);
    return asDouble?.round();
  }

  static void _collectBlocks(
    XmlElement container,
    Map<String, _ParagraphStyle> styles,
    List<String> outLines,
  ) {
    for (final child in container.childElements) {
      switch (child.name.local) {
        case 'p':
          _emitParagraph(child, styles, outLines);
        case 'del':
        case 'moveFrom':
        case 'sectPr':
        case 'bookmarkStart':
        case 'bookmarkEnd':
        case 'commentRangeStart':
        case 'commentRangeEnd':
          continue;
        default:
          _collectBlocks(child, styles, outLines);
      }
    }
  }

  static void _emitParagraph(
    XmlElement pEl,
    Map<String, _ParagraphStyle> styles,
    List<String> outLines,
  ) {
    final pPr = _findDirectChild(pEl, 'pPr');
    final props = _resolveProps(pPr, styles);

    if (props.pageBreakBefore == true && outLines.isNotEmpty) {
      outLines.add('\f');
    }

    final left = props.leftTwips ?? 0;
    final firstLineDelta = (props.firstLineTwips ?? 0) - (props.hangingTwips ?? 0);
    final firstIndentChars = ((left + firstLineDelta) / _twipsPerCourierChar)
        .round()
        .clamp(0, 60);
    final contIndentChars = (left / _twipsPerCourierChar).round().clamp(0, 60);

    final segments = <String>[];
    final current = StringBuffer();
    int col = firstIndentChars;

    void flushSegment({required bool isPageBreak}) {
      final rawLine = current.toString();
      current.clear();
      if (rawLine.trim().isEmpty) {
        segments.add('');
      } else {
        final effectiveIndent =
            segments.isEmpty ? firstIndentChars : contIndentChars;
        final trimmedLeft = rawLine.trimLeft();
        if (effectiveIndent == 0 &&
            (props.alignment == 'right' || props.alignment == 'end') &&
            trimmedLeft.length <= 35) {
          final rightPad = (60 - trimmedLeft.length).clamp(25, 45);
          segments.add('${' ' * rightPad}$trimmedLeft');
        } else if (effectiveIndent > 0) {
          segments.add('${' ' * effectiveIndent}$rawLine');
        } else {
          segments.add(rawLine);
        }
      }
      if (isPageBreak) {
        segments.add('\f');
      }
      col = contIndentChars;
    }

    void walkInline(XmlNode node) {
      if (node is! XmlElement) return;
      switch (node.name.local) {
        case 'pPr':
        case 'rPr':
        case 'del':
        case 'moveFrom':
        case 'instrText':
        case 'bookmarkStart':
        case 'bookmarkEnd':
        case 'commentRangeStart':
        case 'commentRangeEnd':
        case 'proofErr':
          return;
        case 't':
          final text = node.innerText;
          current.write(text);
          col += text.length;
        case 'tab':
          final pad = _tabStopWidth - (col % _tabStopWidth);
          current.write(' ' * pad);
          col += pad;
        case 'noBreakHyphen':
          current.write('-');
          col += 1;
        case 'softHyphen':
          return;
        case 'cr':
          flushSegment(isPageBreak: false);
        case 'br':
          final brType = (_attr(node, 'type') ?? '').toLowerCase();
          flushSegment(isPageBreak: brType == 'page');
        case 'p':
          _emitParagraph(node, styles, outLines);
        default:
          for (final child in node.children) {
            walkInline(child);
          }
      }
    }

    for (final child in pEl.children) {
      walkInline(child);
    }

    if (segments.isEmpty) {
      final rawLine = current.toString();
      if (rawLine.trim().isEmpty) {
        outLines.add('');
        return;
      }
      final trimmedLeft = rawLine.trimLeft();
      if (firstIndentChars == 0 &&
          (props.alignment == 'right' || props.alignment == 'end') &&
          trimmedLeft.length <= 35) {
        final rightPad = (60 - trimmedLeft.length).clamp(25, 45);
        outLines.add('${' ' * rightPad}$trimmedLeft');
      } else if (firstIndentChars > 0) {
        outLines.add('${' ' * firstIndentChars}$rawLine');
      } else {
        outLines.add(rawLine);
      }
      return;
    }

    flushSegment(isPageBreak: false);
    outLines.addAll(segments);
  }

  static XmlElement? _findDirectChild(XmlElement parent, String localName) {
    for (final child in parent.childElements) {
      if (child.name.local == localName) return child;
    }
    return null;
  }

  static XmlElement? _findFirstDescendant(XmlElement root, String localName) {
    for (final el in root.descendants.whereType<XmlElement>()) {
      if (el.name.local == localName) return el;
    }
    return null;
  }

  static String? _attr(XmlElement el, String localName) {
    for (final attr in el.attributes) {
      if (attr.name.local == localName) return attr.value;
    }
    return null;
  }

  static Map<String, Uint8List> _readZipEntries(Uint8List bytes) {
    if (bytes.length < 22) {
      throw const FormatException('File is not a valid .docx archive.');
    }
    final bd = ByteData.sublistView(bytes);
    final minEocd = (bytes.length - 22 - 65535).clamp(0, bytes.length - 22);
    int eocdOffset = -1;
    for (int i = bytes.length - 22; i >= minEocd; i--) {
      if (bd.getUint32(i, Endian.little) == 0x06054b50) {
        final commentLen = bd.getUint16(i + 20, Endian.little);
        if (i + 22 + commentLen == bytes.length) {
          eocdOffset = i;
          break;
        }
      }
    }
    if (eocdOffset < 0) {
      throw const FormatException('File is not a valid .docx archive.');
    }

    final entryCount = bd.getUint16(eocdOffset + 10, Endian.little);
    final cdSize = bd.getUint32(eocdOffset + 12, Endian.little);
    final cdOffset = bd.getUint32(eocdOffset + 16, Endian.little);
    if (cdOffset + cdSize > eocdOffset) {
      throw const FormatException('Corrupt .docx central directory.');
    }

    final wanted = <String>{'word/document.xml', 'word/styles.xml'};
    final extracted = <String, Uint8List>{};
    final rawDeflate = ZLibCodec(raw: true);

    int pos = cdOffset;
    for (int i = 0; i < entryCount && pos + 46 <= eocdOffset; i++) {
      if (bd.getUint32(pos, Endian.little) != 0x02014b50) {
        throw const FormatException('Corrupt .docx directory entry.');
      }
      final flags = bd.getUint16(pos + 8, Endian.little);
      final method = bd.getUint16(pos + 10, Endian.little);
      final compSize = bd.getUint32(pos + 20, Endian.little);
      final uncompSize = bd.getUint32(pos + 24, Endian.little);
      final nameLen = bd.getUint16(pos + 28, Endian.little);
      final extraLen = bd.getUint16(pos + 30, Endian.little);
      final commentLen = bd.getUint16(pos + 32, Endian.little);
      final localHeaderOffset = bd.getUint32(pos + 42, Endian.little);

      final nameEnd = pos + 46 + nameLen;
      if (nameEnd > eocdOffset) {
        throw const FormatException('Corrupt .docx entry name.');
      }
      final entryName = utf8
          .decode(Uint8List.sublistView(bytes, pos + 46, nameEnd), allowMalformed: true)
          .replaceAll('\\', '/')
          .toLowerCase();
      pos = nameEnd + extraLen + commentLen;

      if (!wanted.contains(entryName)) continue;
      if ((flags & 0x1) != 0) {
        throw const FormatException('Password-protected .docx files are not supported.');
      }
      if (compSize == 0xFFFFFFFF ||
          uncompSize == 0xFFFFFFFF ||
          localHeaderOffset == 0xFFFFFFFF) {
        throw const FormatException('ZIP64 .docx files are not supported.');
      }
      if (uncompSize > _maxXmlBytes) {
        throw const FormatException('.docx document XML exceeds 50 MB limit.');
      }
      if (localHeaderOffset + 30 > bytes.length ||
          bd.getUint32(localHeaderOffset, Endian.little) != 0x04034b50) {
        throw const FormatException('Corrupt .docx local file header.');
      }

      final localNameLen = bd.getUint16(localHeaderOffset + 26, Endian.little);
      final localExtraLen = bd.getUint16(localHeaderOffset + 28, Endian.little);
      final dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen;
      final dataEnd = dataStart + compSize;
      if (dataEnd > bytes.length) {
        throw const FormatException('Truncated .docx entry data.');
      }

      final slice = Uint8List.sublistView(bytes, dataStart, dataEnd);
      if (method == 0) {
        if (slice.length > _maxXmlBytes) {
          throw const FormatException('.docx document XML exceeds 50 MB limit.');
        }
        extracted[entryName] = slice;
      } else if (method == 8) {
        final decoded = rawDeflate.decode(slice);
        if (decoded.length > _maxXmlBytes) {
          throw const FormatException('.docx document XML exceeds 50 MB limit.');
        }
        extracted[entryName] = Uint8List.fromList(decoded);
      } else {
        throw FormatException(
          'Unsupported compression method ($method) in .docx file.',
        );
      }
    }

    return extracted;
  }
}

class _ParagraphStyle {
  const _ParagraphStyle({this.basedOn, required this.props});

  final String? basedOn;
  final _ParagraphProps props;
}

class _ParagraphProps {
  const _ParagraphProps({
    this.styleId,
    this.leftTwips,
    this.firstLineTwips,
    this.hangingTwips,
    this.alignment,
    this.pageBreakBefore,
  });

  final String? styleId;
  final int? leftTwips;
  final int? firstLineTwips;
  final int? hangingTwips;
  final String? alignment;
  final bool? pageBreakBefore;

  _ParagraphProps merge(_ParagraphProps other) => _ParagraphProps(
        styleId: other.styleId ?? styleId,
        leftTwips: other.leftTwips ?? leftTwips,
        firstLineTwips: other.firstLineTwips ?? firstLineTwips,
        hangingTwips: other.hangingTwips ?? hangingTwips,
        alignment: other.alignment ?? alignment,
        pageBreakBefore: other.pageBreakBefore ?? pageBreakBefore,
      );
}
