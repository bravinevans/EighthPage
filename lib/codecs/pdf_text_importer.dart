import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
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

  static bool _looksGarbled(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return true;
    int bad = 0;
    for (int i = 0; i < trimmed.length; i++) {
      final c = trimmed.codeUnitAt(i);
      if (c == 0xFFFD || c < 0x09 || (c > 0x0D && c < 0x20)) {
        bad++;
      }
    }
    return bad > math.max(5, trimmed.length ~/ 100);
  }

  static Map<String, Object?> _resolvePageExtGStates(
    _PdfDocument doc,
    Map<String, Object?> pageDict,
  ) {
    final Map<String, Object?> out = {};
    final List<Map<String, Object?>> chain = [];
    Map<String, Object?>? cur = pageDict;
    final Set<int> seen = {};
    while (cur != null && seen.add(identityHashCode(cur))) {
      chain.add(cur);
      final parentRef = cur['Parent'];
      cur = parentRef != null ? doc.resolveDict(parentRef) : null;
    }
    for (int i = chain.length - 1; i >= 0; i--) {
      final res = doc.resolveDict(chain[i]['Resources']);
      if (res == null) continue;
      final gs = doc.resolveDict(res['ExtGState']);
      if (gs != null) out.addAll(gs);
    }
    return out;
  }

  static Future<String> extractTextFromFile(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    final stats = extractTextWithStats(bytes);

    // Prefer Dart's graphics-state-filtered output when live watermarks or
    // rotated margin stamps are detected, since pdftotext splices them in.
    if (!stats.isEncrypted &&
        stats.filteredWatermarkCount > 0 &&
        !_looksGarbled(stats.text)) {
      return stats.text;
    }

    if (!Platform.isWindows) {
      try {
        final result = await Process.run(
          'pdftotext',
          ['-layout', '-enc', 'UTF-8', filePath, '-'],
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

    return stats.text;
  }

  static String extractTextFromBytes(Uint8List bytes) =>
      extractTextWithStats(bytes).text;

  static ({String text, int filteredWatermarkCount, bool isEncrypted})
      extractTextWithStats(Uint8List bytes) {
    final doc = _PdfDocument.parse(bytes);
    final pages = doc.collectPages();
    final pageOutputs = <String>[];
    int filteredWatermarkCount = 0;

    if (pages.isNotEmpty) {
      for (int pageIdx = 0; pageIdx < pages.length; pageIdx++) {
        final page = pages[pageIdx];
        final contentBytes = doc.readPageContentBytes(page.dict);
        if (contentBytes.isEmpty) continue;

        final fragments = <_TextFragment>[];
        final renderer = _PageContentExtractor(
          doc: doc,
          fragments: fragments,
          onFilteredWatermark: () => filteredWatermarkCount++,
        );
        renderer.processStream(
          contentBytes,
          fontResources: page.fonts,
          xObjectResources: page.xObjects,
          extGStateResources: _resolvePageExtGStates(doc, page.dict),
          pageIndex: pageIdx,
          depth: 0,
        );
        final pageText = _layoutFragments(fragments);
        if (pageText.trim().isNotEmpty) {
          pageOutputs.add(pageText);
        }
      }
    } else {
      int fallbackIdx = 0;
      for (final id in doc.fallbackContentStreamIds()) {
        final streamBytes = doc.getDecodedStream(id);
        if (streamBytes == null || streamBytes.isEmpty) continue;
        final fragments = <_TextFragment>[];
        final renderer = _PageContentExtractor(
          doc: doc,
          fragments: fragments,
          onFilteredWatermark: () => filteredWatermarkCount++,
        );
        renderer.processStream(
          streamBytes,
          fontResources: const <String, Object?>{},
          xObjectResources: const <String, Object?>{},
          pageIndex: fallbackIdx++,
          depth: 0,
        );
        final pageText = _layoutFragments(fragments);
        if (pageText.trim().isNotEmpty) {
          pageOutputs.add(pageText);
        }
      }
    }

    final joined = pageOutputs.join('\n\f\n').trim();
    if (joined.isNotEmpty) {
      return (
        text: joined,
        filteredWatermarkCount: filteredWatermarkCount,
        isEncrypted: doc.isEncrypted,
      );
    }

    // Last-resort fallback for minimal uncompressed PDFs with bare BT..ET blocks.
    final fragments = <_TextFragment>[];
    final renderer = _PageContentExtractor(
      doc: doc,
      fragments: fragments,
      onFilteredWatermark: () => filteredWatermarkCount++,
    );
    renderer.processStream(
      bytes,
      fontResources: const <String, Object?>{},
      xObjectResources: const <String, Object?>{},
      depth: 0,
    );
    return (
      text: _layoutFragments(fragments).trim(),
      filteredWatermarkCount: filteredWatermarkCount,
      isEncrypted: doc.isEncrypted,
    );
  }

  static String _layoutFragments(List<_TextFragment> rawFragments) {
    final fragments = <_TextFragment>[];
    for (final raw in rawFragments) {
      final normalized = raw.trimmedForLayout();
      if (normalized != null) fragments.add(normalized);
    }
    if (fragments.isEmpty) return '';

    // Strict weak ordering: highest baseline Y first, then left-to-right X.
    fragments.sort((a, b) {
      final dy = b.y.compareTo(a.y);
      if (dy != 0) return dy;
      return a.x.compareTo(b.x);
    });

    final lines = <_VisualLine>[];
    for (final frag in fragments) {
      if (lines.isEmpty) {
        lines.add(_VisualLine(
          baselineY: frag.y,
          maxHeight: frag.height,
          items: [frag],
        ));
        continue;
      }
      final current = lines.last;
      final tol = math.max(2.8, math.min(frag.height, current.maxHeight) * 0.45);
      if ((frag.y - current.baselineY).abs() <= tol) {
        current.items.add(frag);
        if (frag.height > current.maxHeight) current.maxHeight = frag.height;
      } else {
        lines.add(_VisualLine(
          baselineY: frag.y,
          maxHeight: frag.height,
          items: [frag],
        ));
      }
    }

    const charWidth = 7.2; // 12pt Courier monospace grid (10 cpi)
    const leftMargin = 72.0; // 1.0 in US Letter margin anchor

    final out = StringBuffer();
    double? prevBaselineY;
    double prevMaxHeight = 12.0;

    for (final line in lines) {
      line.items.sort((a, b) => a.x.compareTo(b.x));

      // Deduplicate faux-bold / shadow overprints drawn at identical offsets.
      final deduped = <_TextFragment>[];
      for (final frag in line.items) {
        if (deduped.isNotEmpty) {
          final prev = deduped.last;
          if (prev.text == frag.text && (frag.x - prev.x).abs() < 1.5) {
            continue;
          }
        }
        deduped.add(frag);
      }
      if (deduped.isEmpty) continue;

      if (prevBaselineY != null) {
        out.writeln();
        final verticalGap = prevBaselineY - line.baselineY;
        final blankThreshold = math.max(18.0, prevMaxHeight * 1.45);
        if (verticalGap > blankThreshold) out.writeln();
      }

      final first = deduped.first;
      final indent = ((first.x - leftMargin) / charWidth).round().clamp(0, 75);
      if (indent > 0) out.write(' ' * indent);

      out.write(first.text);
      double cursorX = first.endX;

      for (int i = 1; i < deduped.length; i++) {
        final frag = deduped[i];
        final gap = frag.x - cursorX;
        final minSpaceGap = math.max(2.2, frag.height * 0.22);

        final multiSpaceThreshold = math.max(charWidth * 1.15, frag.height * 0.85);
        if (gap > multiSpaceThreshold) {
          final spaces = (gap / charWidth).round().clamp(1, 75);
          out.write(' ' * spaces);
        } else if (gap > minSpaceGap) {
          out.write(' ');
        }

        out.write(frag.text);
        if (frag.endX > cursorX) cursorX = frag.endX;
      }

      prevBaselineY = line.baselineY;
      prevMaxHeight = line.maxHeight;
    }

    return out.toString();
  }
}

class _XRefEntry {
  const _XRefEntry({
    required this.type,
    required this.field2,
    required this.field3,
  });

  /// 0 = free, 1 = uncompressed byte offset, 2 = compressed in /ObjStm
  final int type;
  final int field2;
  final int field3;
}

class _PdfRef {
  const _PdfRef(this.objId);
  final int objId;
}

class _PdfName {
  const _PdfName(this.value);
  final String value;
}

class _PdfRawObject {
  _PdfRawObject({required this.objId, required this.value, this.rawStream});

  final int objId;
  final Object? value;
  final Uint8List? rawStream;
  Uint8List? _decodedStream;
  bool _decodedAttempted = false;
}

class _PdfPageInfo {
  const _PdfPageInfo({
    required this.dict,
    required this.fonts,
    required this.xObjects,
  });

  final Map<String, Object?> dict;
  final Map<String, Object?> fonts;
  final Map<String, Object?> xObjects;
}

class _PdfDocument {
  _PdfDocument._(this.bytes);

  final Uint8List bytes;
  final Map<int, _XRefEntry> _xref = <int, _XRefEntry>{};
  final Map<int, _PdfRawObject> _objects = <int, _PdfRawObject>{};
  final Map<int, Map<int, Object?>> _objStmCache = <int, Map<int, Object?>>{};
  final Map<int, _PdfFontInfo?> _fontCache = <int, _PdfFontInfo?>{};
  final Set<int> _resolvingObjs = <int>{};
  int? _rootObjId;
  bool _usedXRef = false;
  bool _isEncrypted = false;
  bool get isEncrypted => _isEncrypted;

  static _PdfDocument parse(Uint8List bytes) {
    final doc = _PdfDocument._(bytes);
    doc._parseXRefChain();
    if (!doc._usedXRef || doc._xref.isEmpty) {
      doc._scanSequentialFallback();
    }
    return doc;
  }

  void _parseXRefChain() {
    int? offset = _findLastStartXRef();
    final visited = <int>{};

    while (offset != null &&
        offset >= 0 &&
        offset < bytes.length &&
        visited.add(offset)) {
      _usedXRef = true;
      final reader = _PdfByteReader(bytes, offset);
      reader.skipWsAndComments();

      if (reader.matchesKeyword('xref')) {
        offset = _parseClassicXRefAt(reader);
      } else {
        offset = _parseXRefStreamAt(reader.pos);
      }
    }
  }

  int? _findLastStartXRef() {
    final searchStart = math.max(0, bytes.length - 65536);
    const needle = [
      0x73, 0x74, 0x61, 0x72, 0x74, 0x78, 0x72, 0x65, 0x66, // startxref
    ];
    for (int i = bytes.length - needle.length; i >= searchStart; i--) {
      if (bytes[i] != needle[0]) continue;
      bool match = true;
      for (int j = 1; j < needle.length; j++) {
        if (bytes[i + j] != needle[j]) {
          match = false;
          break;
        }
      }
      if (!match) continue;
      if (i > 0 && !_isWsOrDelim(bytes[i - 1])) continue;
      final after = i + needle.length;
      if (after >= bytes.length || !_isWsOrDelim(bytes[after])) continue;

      final reader = _PdfByteReader(bytes, after);
      reader.skipWsAndComments();
      final val = reader.readInt();
      if (val != null && val >= 0 && val < bytes.length) return val;
    }
    return null;
  }

  int? _parseClassicXRefAt(_PdfByteReader reader) {
    reader.pos += 4;
    reader.skipWsAndComments();

    while (!reader.isEof) {
      if (reader.matchesKeyword('trailer')) {
        reader.pos += 7;
        reader.skipWsAndComments();
        final trailerVal = reader.readValue();
        if (trailerVal is Map<String, Object?>) {
          _rootObjId ??= _asRefId(trailerVal['Root']);
          if (trailerVal['Encrypt'] != null) _isEncrypted = true;
          final xrefStmOffset = _asInt(trailerVal['XRefStm']);
          if (xrefStmOffset != null &&
              xrefStmOffset >= 0 &&
              xrefStmOffset < bytes.length) {
            _parseXRefStreamAt(xrefStmOffset);
          }
          return _asInt(trailerVal['Prev']);
        }
        return null;
      }

      final startObj = reader.readInt();
      reader.skipWsAndComments();
      final count = reader.readInt();
      if (startObj == null || count == null || count < 0) break;

      for (int i = 0; i < count; i++) {
        reader.skipWsAndComments();
        final off = reader.readInt();
        reader.skipWsAndComments();
        final gen = reader.readInt();
        reader.skipWsAndComments();
        final flag = reader.readWord();
        if (off == null || gen == null || flag.isEmpty) break;
        _xref.putIfAbsent(
          startObj + i,
          () => _XRefEntry(type: flag == 'f' ? 0 : 1, field2: off, field3: gen),
        );
      }
      reader.skipWsAndComments();
    }
    return null;
  }

  int? _parseXRefStreamAt(int offset) {
    final obj = _readIndirectObjectAt(offset);
    if (obj == null) return null;
    final dict = obj.value;
    final raw = obj.rawStream;
    if (dict is! Map<String, Object?> || raw == null) return null;

    _rootObjId ??= _asRefId(dict['Root']);

    final wRaw = dict['W'];
    if (wRaw is! List<Object?> || wRaw.length < 3) return _asInt(dict['Prev']);
    final w1 = _asInt(wRaw[0]) ?? 0;
    final w2 = _asInt(wRaw[1]) ?? 0;
    final w3 = _asInt(wRaw[2]) ?? 0;
    final entrySize = w1 + w2 + w3;
    if (w1 < 0 || w2 < 0 || w3 < 0 || entrySize <= 0) {
      return _asInt(dict['Prev']);
    }

    final decoded = _decodeStreamBytes(dict, raw);
    final size = _asInt(dict['Size']) ?? 0;
    final indexList = <int>[];
    final idxRaw = dict['Index'];
    if (idxRaw is List<Object?> && idxRaw.length >= 2) {
      for (final item in idxRaw) {
        final v = _asInt(item);
        if (v != null) indexList.add(v);
      }
    } else if (size > 0) {
      indexList.addAll([0, size]);
    }

    int dataPos = 0;
    for (int i = 0; i + 1 < indexList.length; i += 2) {
      final startId = indexList[i];
      final count = indexList[i + 1];
      for (int k = 0; k < count; k++) {
        if (dataPos + entrySize > decoded.length) break;
        final type = w1 == 0 ? 1 : _readBeInt(decoded, dataPos, w1);
        final f2 = _readBeInt(decoded, dataPos + w1, w2);
        final f3 = _readBeInt(decoded, dataPos + w1 + w2, w3);
        dataPos += entrySize;
        _xref.putIfAbsent(
          startId + k,
          () => _XRefEntry(type: type, field2: f2, field3: f3),
        );
      }
    }

    return _asInt(dict['Prev']);
  }

  void _scanSequentialFallback() {
    int pos = 0;
    final len = bytes.length;
    while (pos < len) {
      final reader = _PdfByteReader(bytes, pos);
      reader.skipWsAndComments();
      if (reader.isEof) break;

      final objStart = reader.pos;
      final objNum = reader.readInt();
      if (objNum != null && objNum >= 0) {
        reader.skipWsAndComments();
        final genNum = reader.readInt();
        if (genNum != null && genNum >= 0) {
          reader.skipWsAndComments();
          if (reader.matchesKeyword('obj')) {
            final parsed = _readIndirectObjectAt(objStart);
            if (parsed != null) {
              _objects[parsed.objId] = parsed;
              final dict = parsed.value;
              if (dict is Map<String, Object?> &&
                  _asName(dict['Type']) == 'Catalog') {
                _rootObjId = parsed.objId;
              }
              pos = _findAfterEndObj(objStart, parsed.rawStream);
              continue;
            }
          }
        }
      }

      while (pos < len && bytes[pos] != 0x0A && bytes[pos] != 0x0D) {
        pos++;
      }
      while (pos < len && (bytes[pos] == 0x0A || bytes[pos] == 0x0D)) {
        pos++;
      }
    }

    final objStmIds = _objects.entries
        .where((e) {
          final v = e.value.value;
          return v is Map<String, Object?> && _asName(v['Type']) == 'ObjStm';
        })
        .map((e) => e.key)
        .toList()
      ..sort();
    for (final stmId in objStmIds) {
      final unpacked = _unpackObjStm(stmId);
      for (final entry in unpacked.entries) {
        _objects.putIfAbsent(
          entry.key,
          () => _PdfRawObject(objId: entry.key, value: entry.value),
        );
      }
    }
  }

  int _findAfterEndObj(int start, Uint8List? rawStream) {
    final searchFrom = rawStream != null
        ? math.min(bytes.length, start + rawStream.length)
        : start + 1;
    final idx = _findKeyword(bytes, searchFrom, 'endobj');
    if (idx >= 0) return idx + 6;
    return math.min(bytes.length, searchFrom + 16);
  }

  _PdfRawObject? _readIndirectObjectAt(int offset) {
    if (offset < 0 || offset >= bytes.length) return null;
    final reader = _PdfByteReader(bytes, offset);
    reader.skipWsAndComments();
    final objId = reader.readInt();
    reader.skipWsAndComments();
    final gen = reader.readInt();
    reader.skipWsAndComments();
    if (objId == null || gen == null || !reader.matchesKeyword('obj')) {
      return null;
    }
    reader.pos += 3;
    reader.skipWsAndComments();

    final val = reader.readValue();
    reader.skipWsAndComments();

    Uint8List? rawStream;
    if (val is Map<String, Object?> && reader.matchesKeyword('stream')) {
      reader.pos += 6;
      if (reader.pos < bytes.length && bytes[reader.pos] == 0x0D) {
        reader.pos++;
        if (reader.pos < bytes.length && bytes[reader.pos] == 0x0A) {
          reader.pos++;
        }
      } else if (reader.pos < bytes.length && bytes[reader.pos] == 0x0A) {
        reader.pos++;
      }
      rawStream = _sliceStreamBytes(val, reader.pos);
    }

    return _PdfRawObject(objId: objId, value: val, rawStream: rawStream);
  }

  Uint8List? _sliceStreamBytes(Map<String, Object?> dict, int dataStart) {
    if (dataStart >= bytes.length) return null;

    final declaredLength = _resolveLength(dict['Length']);
    if (declaredLength != null &&
        declaredLength >= 0 &&
        dataStart + declaredLength <= bytes.length) {
      final expectedEnd = dataStart + declaredLength;
      if (_matchesEndStreamNear(expectedEnd)) {
        return Uint8List.sublistView(bytes, dataStart, expectedEnd);
      }
      if (expectedEnd >= dataStart + 2 &&
          _matchesEndStreamNear(expectedEnd - 1)) {
        return Uint8List.sublistView(bytes, dataStart, expectedEnd - 1);
      }
      if (expectedEnd >= dataStart + 2 &&
          _matchesEndStreamNear(expectedEnd - 2)) {
        return Uint8List.sublistView(bytes, dataStart, expectedEnd - 2);
      }
      if (declaredLength > 0 &&
          _findKeyword(bytes, expectedEnd, 'endstream',
                  limit: math.min(bytes.length, expectedEnd + 64)) >=
              0) {
        return Uint8List.sublistView(bytes, dataStart, expectedEnd);
      }
    }

    final endIdx = _findKeyword(bytes, dataStart, 'endstream');
    if (endIdx < 0) return null;
    var dataEnd = endIdx;
    while (dataEnd > dataStart &&
        (bytes[dataEnd - 1] == 0x0A || bytes[dataEnd - 1] == 0x0D)) {
      dataEnd--;
    }
    return dataEnd > dataStart
        ? Uint8List.sublistView(bytes, dataStart, dataEnd)
        : Uint8List(0);
  }

  bool _matchesEndStreamNear(int pos) {
    var p = pos;
    while (p < bytes.length &&
        (bytes[p] == 0x20 ||
            bytes[p] == 0x09 ||
            bytes[p] == 0x0D ||
            bytes[p] == 0x0A)) {
      p++;
    }
    return _matchAsciiAt(bytes, p, 'endstream');
  }

  int? _resolveLength(Object? raw) {
    final direct = _asInt(raw);
    if (direct != null) return direct;
    if (raw is _PdfRef) {
      if (!_resolvingObjs.add(raw.objId)) return null;
      try {
        return _asInt(getObject(raw.objId)?.value);
      } finally {
        _resolvingObjs.remove(raw.objId);
      }
    }
    return null;
  }

  _PdfRawObject? getObject(int objId) {
    final cached = _objects[objId];
    if (cached != null) return cached;

    if (!_usedXRef) return null;
    final entry = _xref[objId];
    if (entry == null || entry.type == 0) return null;

    if (entry.type == 1) {
      final obj = _readIndirectObjectAt(entry.field2);
      if (obj != null) _objects[objId] = obj;
      return obj;
    }

    if (entry.type == 2) {
      final unpacked = _unpackObjStm(entry.field2);
      final val = unpacked[objId];
      if (val != null) {
        final obj = _PdfRawObject(objId: objId, value: val);
        _objects[objId] = obj;
        return obj;
      }
    }
    return null;
  }

  Map<int, Object?> _unpackObjStm(int stmObjId) {
    final cached = _objStmCache[stmObjId];
    if (cached != null) return cached;

    final result = <int, Object?>{};
    _objStmCache[stmObjId] = result;

    final entry = _usedXRef ? _xref[stmObjId] : null;
    final stmObj = _objects[stmObjId] ??
        (entry != null && entry.type == 1
            ? _readIndirectObjectAt(entry.field2)
            : null);
    if (stmObj == null) return result;
    final dict = stmObj.value;
    if (dict is! Map<String, Object?>) return result;
    _objects[stmObjId] = stmObj;

    final n = _asInt(dict['N']) ?? 0;
    final first = _asInt(dict['First']) ?? 0;
    final decoded = getDecodedStream(stmObjId);
    if (decoded == null || n <= 0 || first < 0 || first > decoded.length) {
      return result;
    }

    final headerReader = _PdfByteReader(decoded, 0, limit: first);
    final indexPairs = <(int, int)>[];
    for (int i = 0; i < n; i++) {
      headerReader.skipWsAndComments();
      final id = headerReader.readInt();
      headerReader.skipWsAndComments();
      final relOffset = headerReader.readInt();
      if (id == null || relOffset == null) break;
      indexPairs.add((id, relOffset));
    }

    for (int i = 0; i < indexPairs.length; i++) {
      final (id, relOff) = indexPairs[i];
      final start = first + relOff;
      if (start < 0 || start >= decoded.length) continue;
      final rawEnd = (i + 1 < indexPairs.length)
          ? math.min(decoded.length, first + indexPairs[i + 1].$2)
          : decoded.length;
      final end = rawEnd > start ? rawEnd : decoded.length;
      final valReader = _PdfByteReader(decoded, start, limit: end);
      valReader.skipWsAndComments();
      result[id] = valReader.readValue();
    }

    return result;
  }

  Object? resolve(Object? val) {
    var cur = val;
    for (int hop = 0; hop < 8 && cur is _PdfRef; hop++) {
      cur = getObject(cur.objId)?.value;
    }
    return cur;
  }

  Map<String, Object?>? resolveDict(Object? val) {
    final resolved = resolve(val);
    return resolved is Map<String, Object?> ? resolved : null;
  }

  Uint8List? getDecodedStream(int objId) {
    final obj = getObject(objId);
    if (obj == null) return null;
    if (obj._decodedAttempted) return obj._decodedStream;
    obj._decodedAttempted = true;
    final raw = obj.rawStream;
    if (raw == null) return null;
    final val = obj.value;
    final dict =
        val is Map<String, Object?> ? val : const <String, Object?>{};
    obj._decodedStream = _decodeStreamBytes(dict, raw);
    return obj._decodedStream;
  }

  Uint8List _decodeStreamBytes(Map<String, Object?> dict, Uint8List raw) {
    final filters = <String>[];
    final filterRaw = resolve(dict['Filter']);
    if (filterRaw is _PdfName) {
      filters.add(filterRaw.value);
    } else if (filterRaw is List<Object?>) {
      for (final f in filterRaw) {
        final name = _asName(resolve(f));
        if (name != null) filters.add(name);
      }
    }

    final parmsList = <Map<String, Object?>?>[];
    final parmsRaw = resolve(dict['DecodeParms']);
    if (parmsRaw is Map<String, Object?>) {
      parmsList.add(parmsRaw);
    } else if (parmsRaw is List<Object?>) {
      for (final p in parmsRaw) {
        parmsList.add(resolveDict(p));
      }
    }

    var current = raw;
    if (filters.isEmpty) {
      if (raw.length > 2 && raw[0] == 0x78) {
        try {
          current = Uint8List.fromList(zlib.decode(raw));
        } catch (_) {}
      }
      return current;
    }

    for (int i = 0; i < filters.length; i++) {
      final f = filters[i];
      final parms = i < parmsList.length ? parmsList[i] : null;
      if (f == 'FlateDecode' || f == 'Fl') {
        try {
          current = Uint8List.fromList(zlib.decode(current));
        } catch (_) {
          try {
            current = Uint8List.fromList(ZLibCodec(raw: true).decode(current));
          } catch (_) {
            return current;
          }
        }
        if (parms != null) current = _applyPredictor(current, parms);
      }
    }
    return current;
  }

  static Uint8List _applyPredictor(Uint8List data, Map<String, Object?> parms) {
    final predictor = _asInt(parms['Predictor']) ?? 1;
    if (predictor <= 1 || data.isEmpty) return data;

    final colors = _asInt(parms['Colors']) ?? 1;
    final bpc = _asInt(parms['BitsPerComponent']) ?? 8;
    final columns = _asInt(parms['Columns']) ?? 1;
    final bytesPerPixel = math.max(1, ((colors * bpc) + 7) ~/ 8);
    final rowBytes = math.max(1, ((columns * colors * bpc) + 7) ~/ 8);

    if (predictor == 2) {
      if (bpc != 8) return data;
      final out = Uint8List.fromList(data);
      for (int rowStart = 0; rowStart < out.length; rowStart += rowBytes) {
        final rowEnd = math.min(out.length, rowStart + rowBytes);
        for (int i = rowStart + bytesPerPixel; i < rowEnd; i++) {
          out[i] = (out[i] + out[i - bytesPerPixel]) & 0xFF;
        }
      }
      return out;
    }

    if (predictor >= 10 && predictor <= 15) {
      final stride = rowBytes + 1;
      final out = BytesBuilder(copy: false);
      Uint8List prevRow = Uint8List(rowBytes);

      for (int offset = 0; offset < data.length; offset += stride) {
        final filterType = data[offset];
        final avail = math.min(rowBytes, data.length - offset - 1);
        if (avail <= 0) break;

        final curRow = Uint8List(rowBytes);
        for (int i = 0; i < avail; i++) {
          final x = data[offset + 1 + i];
          final left = i >= bytesPerPixel ? curRow[i - bytesPerPixel] : 0;
          final up = prevRow[i];
          final upLeft = i >= bytesPerPixel ? prevRow[i - bytesPerPixel] : 0;
          curRow[i] = switch (filterType) {
            0 => x,
            1 => (x + left) & 0xFF,
            2 => (x + up) & 0xFF,
            3 => (x + ((left + up) >> 1)) & 0xFF,
            4 => (x + _paethPredictor(left, up, upLeft)) & 0xFF,
            _ => x,
          };
        }
        out.add(Uint8List.sublistView(curRow, 0, avail));
        prevRow = curRow;
      }
      return out.toBytes();
    }

    return data;
  }

  static int _paethPredictor(int a, int b, int c) {
    final p = a + b - c;
    final pa = (p - a).abs();
    final pb = (p - b).abs();
    final pc = (p - c).abs();
    if (pa <= pb && pa <= pc) return a;
    if (pb <= pc) return b;
    return c;
  }

  List<_PdfPageInfo> collectPages() {
    int? rootId = _rootObjId;
    if (rootId == null) {
      for (final id in _allKnownObjIdsSorted()) {
        final dict = resolveDict(_PdfRef(id));
        if (dict != null && _asName(dict['Type']) == 'Catalog') {
          rootId = id;
          break;
        }
      }
    }

    final pages = <_PdfPageInfo>[];
    if (rootId != null) {
      final catalog = resolveDict(_PdfRef(rootId));
      final pagesRef = catalog?['Pages'];
      if (pagesRef is _PdfRef) {
        _walkPageTree(
          pagesRef.objId,
          const <String, Object?>{},
          const <String, Object?>{},
          pages,
          <int>{},
          0,
        );
      }
    }
    if (pages.isNotEmpty) return pages;

    for (final id in _allKnownObjIdsSorted()) {
      final dict = resolveDict(_PdfRef(id));
      if (dict == null || _asName(dict['Type']) != 'Page') continue;
      final res = resolveDict(dict['Resources']);
      pages.add(_PdfPageInfo(
        dict: dict,
        fonts: resolveDict(res?['Font']) ?? const <String, Object?>{},
        xObjects: resolveDict(res?['XObject']) ?? const <String, Object?>{},
      ));
    }
    return pages;
  }

  void _walkPageTree(
    int nodeId,
    Map<String, Object?> inheritedFonts,
    Map<String, Object?> inheritedXObjects,
    List<_PdfPageInfo> out,
    Set<int> visited,
    int depth,
  ) {
    if (depth > 64 || !visited.add(nodeId)) return;
    final dict = resolveDict(_PdfRef(nodeId));
    if (dict == null) return;

    final mergedFonts = <String, Object?>{...inheritedFonts};
    final mergedXObjects = <String, Object?>{...inheritedXObjects};
    final resDict = resolveDict(dict['Resources']);
    if (resDict != null) {
      final fonts = resolveDict(resDict['Font']);
      if (fonts != null) mergedFonts.addAll(fonts);
      final xObjs = resolveDict(resDict['XObject']);
      if (xObjs != null) mergedXObjects.addAll(xObjs);
    }

    final type = _asName(dict['Type']);
    final kids = resolve(dict['Kids']);
    if (type == 'Page' ||
        (type != 'Pages' && dict.containsKey('Contents') && kids is! List)) {
      out.add(_PdfPageInfo(
        dict: dict,
        fonts: mergedFonts,
        xObjects: mergedXObjects,
      ));
      return;
    }

    if (kids is List<Object?>) {
      for (final kid in kids) {
        if (kid is _PdfRef) {
          _walkPageTree(
            kid.objId,
            mergedFonts,
            mergedXObjects,
            out,
            visited,
            depth + 1,
          );
        }
      }
    }
  }

  Uint8List readPageContentBytes(Map<String, Object?> pageDict) {
    final contents = pageDict['Contents'];
    if (contents == null) return Uint8List(0);
    if (contents is _PdfRef) {
      final resolved = getObject(contents.objId);
      if (resolved == null) return Uint8List(0);
      if (resolved.rawStream != null) {
        return getDecodedStream(contents.objId) ?? Uint8List(0);
      }
      final val = resolved.value;
      if (val is List<Object?>) return _concatContentArray(val);
    } else if (contents is List<Object?>) {
      return _concatContentArray(contents);
    }
    return Uint8List(0);
  }

  Uint8List _concatContentArray(List<Object?> refs) {
    final out = BytesBuilder(copy: false);
    for (final item in refs) {
      if (item is _PdfRef) {
        final chunk = getDecodedStream(item.objId);
        if (chunk != null && chunk.isNotEmpty) {
          if (out.isNotEmpty) out.addByte(0x0A);
          out.add(chunk);
        }
      }
    }
    return out.toBytes();
  }

  List<int> _allKnownObjIdsSorted() {
    return <int>{
      ..._objects.keys,
      ..._xref.entries.where((e) => e.value.type != 0).map((e) => e.key),
    }.toList()
      ..sort();
  }

  List<int> fallbackContentStreamIds() {
    final result = <int>[];
    for (final id in _allKnownObjIdsSorted()) {
      final obj = getObject(id);
      if (obj == null || obj.rawStream == null) continue;
      final val = obj.value;
      if (val is Map<String, Object?>) {
        final type = _asName(val['Type']);
        if (type == 'XRef' || type == 'ObjStm' || type == 'Metadata') continue;
      }
      final decoded = getDecodedStream(id);
      if (decoded == null || decoded.isEmpty) continue;
      final preview = latin1.decode(decoded, allowInvalid: true);
      if (preview.contains('beginbfchar') ||
          preview.contains('beginbfrange') ||
          preview.contains('begincodespacerange')) {
        continue;
      }
      if (preview.contains('BT') && preview.contains('ET')) result.add(id);
    }
    return result;
  }

  _PdfFontInfo? getFontInfo(Object? refOrDict) {
    if (refOrDict is _PdfRef) {
      if (_fontCache.containsKey(refOrDict.objId)) {
        return _fontCache[refOrDict.objId];
      }
      final dict = resolveDict(refOrDict);
      final info = dict == null ? null : _buildFontInfo(dict);
      _fontCache[refOrDict.objId] = info;
      return info;
    }
    if (refOrDict is Map<String, Object?>) return _buildFontInfo(refOrDict);
    return null;
  }

  _PdfFontInfo _buildFontInfo(Map<String, Object?> dict) {
    final subtype = _asName(dict['Subtype']) ?? '';
    final baseFont = _asName(dict['BaseFont']) ?? '';
    final descriptor = resolveDict(dict['FontDescriptor']);
    final fontNameLower =
        '$baseFont ${_asName(descriptor?['FontName']) ?? ''}'.toLowerCase();
    final isCourier = fontNameLower.contains('courier') ||
        fontNameLower.contains('mono');

    final encodingRaw = dict['Encoding'];
    final encodingName = _asName(encodingRaw) ?? '';
    final isIdentityEncoding = encodingName == 'Identity-H' ||
        encodingName == 'Identity-V' ||
        subtype == 'Type0';

    Map<int, String>? singleByteEncoding;
    if (encodingName == 'MacRomanEncoding') {
      singleByteEncoding = _macRomanDiffs;
    } else if (encodingRaw is _PdfRef || encodingRaw is Map<String, Object?>) {
      final encDict = resolveDict(encodingRaw);
      if (encDict != null) {
        final baseEnc = _asName(encDict['BaseEncoding']) ?? 'WinAnsiEncoding';
        final map = <int, String>{
          if (baseEnc == 'MacRomanEncoding')
            ..._macRomanDiffs
          else
            ..._winAnsiHighMap,
        };
        final diffs = resolve(encDict['Differences']);
        if (diffs is List<Object?>) {
          int curCode = 0;
          for (final item in diffs) {
            final numVal = _asInt(item);
            if (numVal != null) {
              curCode = numVal;
            } else {
              final glyphName = _asName(item);
              if (glyphName != null) {
                final mapped = _glyphNameToUnicode(glyphName);
                if (mapped != null) map[curCode] = mapped;
                curCode++;
              }
            }
          }
        }
        singleByteEncoding = map;
      }
    }

    _ParsedCMap? cmap;
    final toUnicodeRef = dict['ToUnicode'];
    if (toUnicodeRef is _PdfRef) {
      final cmapBytes = getDecodedStream(toUnicodeRef.objId);
      if (cmapBytes != null && cmapBytes.isNotEmpty) {
        cmap = _parseToUnicodeCmap(latin1.decode(cmapBytes, allowInvalid: true));
      }
    }

    return _PdfFontInfo(
      isCourier: isCourier,
      isTwoByte: isIdentityEncoding || (cmap?.hasMultiByteCodes ?? false),
      cmap: cmap,
      singleByteMap: singleByteEncoding ?? _winAnsiHighMap,
      widths: _FontWidthTable.fromFontDict(
        this,
        dict,
        subtype: subtype,
        isCourier: isCourier,
      ),
    );
  }
}

class _CodeSpaceRange {
  const _CodeSpaceRange(this.start, this.end, this.byteLen);
  final int start;
  final int end;
  final int byteLen;
}

class _ParsedCMap {
  const _ParsedCMap({
    required this.map,
    required this.codeSpaceRanges,
    required this.hasMultiByteCodes,
  });

  final Map<int, String> map;
  final List<_CodeSpaceRange> codeSpaceRanges;
  final bool hasMultiByteCodes;
}

_ParsedCMap _parseToUnicodeCmap(String cmapText) {
  final map = <int, String>{};
  final codeSpaceRanges = <_CodeSpaceRange>[];
  bool hasMultiByte = false;

  final csBlock =
      RegExp(r'begincodespacerange\s*([\s\S]*?)\s*endcodespacerange');
  final hexPair = RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>');
  for (final block in csBlock.allMatches(cmapText)) {
    for (final pair in hexPair.allMatches(block.group(1)!)) {
      final sHex = pair.group(1)!;
      final byteLen = (sHex.length + 1) ~/ 2;
      final s = int.tryParse(sHex, radix: 16);
      final e = int.tryParse(pair.group(2)!, radix: 16);
      if (s != null && e != null && e >= s && byteLen >= 1 && byteLen <= 4) {
        codeSpaceRanges.add(_CodeSpaceRange(s, e, byteLen));
        if (byteLen >= 2) hasMultiByte = true;
      }
    }
  }
  codeSpaceRanges.sort((a, b) => a.byteLen.compareTo(b.byteLen));

  final bfCharBlock = RegExp(r'beginbfchar\s*([\s\S]*?)\s*endbfchar');
  for (final block in bfCharBlock.allMatches(cmapText)) {
    for (final pair in hexPair.allMatches(block.group(1)!)) {
      final srcHex = pair.group(1)!;
      final src = int.tryParse(srcHex, radix: 16);
      final dst = _decodeUtf16BeHex(pair.group(2)!);
      if (src != null && dst.isNotEmpty) {
        map[src] = dst;
        if (srcHex.length > 2) hasMultiByte = true;
      }
    }
  }

  // Single alternation avoids matching <...> triples inside [...] arrays.
  final bfRangeBlock = RegExp(r'beginbfrange\s*([\s\S]*?)\s*endbfrange');
  final rangeCombined = RegExp(
    r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*(?:\[([^\]]+)\]|<([0-9A-Fa-f]+)>)',
  );
  final hexItem = RegExp(r'<([0-9A-Fa-f]+)>');

  for (final block in bfRangeBlock.allMatches(cmapText)) {
    for (final m in rangeCombined.allMatches(block.group(1)!)) {
      final srcHex = m.group(1)!;
      final start = int.tryParse(srcHex, radix: 16);
      final end = int.tryParse(m.group(2)!, radix: 16);
      if (srcHex.length > 2) hasMultiByte = true;
      if (start == null || end == null || end < start) continue;

      final arrayBody = m.group(3);
      final dstStartHex = m.group(4);
      if (arrayBody != null) {
        final items = hexItem.allMatches(arrayBody).toList();
        for (int i = 0; i < items.length && (start + i) <= end; i++) {
          final dst = _decodeUtf16BeHex(items[i].group(1)!);
          if (dst.isNotEmpty) map[start + i] = dst;
        }
      } else if (dstStartHex != null) {
        final dstUnits = _hexToUtf16Units(dstStartHex);
        if (dstUnits.isNotEmpty) {
          final limit = math.min(end, start + 4095);
          for (int c = start; c <= limit; c++) {
            final curUnits = List<int>.from(dstUnits);
            curUnits[curUnits.length - 1] =
                (curUnits.last + (c - start)) & 0xFFFF;
            map[c] = String.fromCharCodes(curUnits);
          }
        }
      }
    }
  }

  return _ParsedCMap(
    map: map,
    codeSpaceRanges: codeSpaceRanges,
    hasMultiByteCodes: hasMultiByte,
  );
}

List<int> _hexToUtf16Units(String hex) {
  final cleaned = hex.replaceAll(RegExp(r'\s+'), '');
  if (cleaned.isEmpty) return const <int>[];
  if (cleaned.length <= 2) {
    final code = int.tryParse(cleaned, radix: 16);
    return code == null ? const <int>[] : <int>[code];
  }
  final units = <int>[];
  for (int i = 0; i + 3 < cleaned.length; i += 4) {
    final unit = int.tryParse(cleaned.substring(i, i + 4), radix: 16);
    if (unit != null) units.add(unit);
  }
  return units;
}

String _decodeUtf16BeHex(String hex) {
  final units = _hexToUtf16Units(hex).where((u) => u != 0).toList();
  return units.isEmpty ? '' : String.fromCharCodes(units);
}

class _WidthRange {
  const _WidthRange(this.first, this.last, this.width);
  final int first;
  final int last;
  final double width;
}

class _FontWidthTable {
  const _FontWidthTable({
    required this.exact,
    required this.ranges,
    required this.defaultWidth,
    required this.isCourier,
  });

  final Map<int, double> exact;
  final List<_WidthRange> ranges;
  final double defaultWidth;
  final bool isCourier;

  double widthFor(int code, String decoded) {
    final e = exact[code];
    if (e != null) return e;
    for (final r in ranges) {
      if (code >= r.first && code <= r.last) return r.width;
    }
    if (isCourier) return 600.0;
    if (decoded == ' ') return 278.0;
    return defaultWidth;
  }

  static _FontWidthTable fromFontDict(
    _PdfDocument doc,
    Map<String, Object?> dict, {
    required String subtype,
    required bool isCourier,
  }) {
    final exact = <int, double>{};
    final ranges = <_WidthRange>[];
    double defaultWidth = isCourier ? 600.0 : 520.0;

    if (subtype == 'Type0') {
      final descendants = doc.resolve(dict['DescendantFonts']);
      if (descendants is List<Object?> && descendants.isNotEmpty) {
        final cidFont = doc.resolveDict(descendants.first);
        if (cidFont != null) {
          final dw = _asDouble(cidFont['DW']);
          if (dw != null && dw > 0) defaultWidth = dw;
          final wRaw = doc.resolve(cidFont['W']);
          if (wRaw is List<Object?>) {
            int i = 0;
            while (i < wRaw.length) {
              final cFirst = _asInt(wRaw[i]);
              if (cFirst == null || i + 1 >= wRaw.length) {
                i++;
                continue;
              }
              final next = doc.resolve(wRaw[i + 1]);
              if (next is List<Object?>) {
                for (int j = 0; j < next.length; j++) {
                  final w = _asDouble(next[j]);
                  if (w != null) exact[cFirst + j] = w;
                }
                i += 2;
              } else {
                final cLast = _asInt(next);
                final w = i + 2 < wRaw.length ? _asDouble(wRaw[i + 2]) : null;
                if (cLast != null && w != null && cLast >= cFirst) {
                  ranges.add(_WidthRange(cFirst, cLast, w));
                }
                i += 3;
              }
            }
          }
        }
      }
    } else {
      double widthTo1000 = 1.0;
      if (subtype == 'Type3') {
        final fm = doc.resolve(dict['FontMatrix']);
        if (fm is List<Object?> && fm.isNotEmpty) {
          final scaleX = _asDouble(fm[0]);
          if (scaleX != null && scaleX.abs() > 1e-9) {
            widthTo1000 = scaleX.abs() * 1000.0;
          }
        }
      }
      final firstChar = _asInt(dict['FirstChar']);
      final widthsRaw = doc.resolve(dict['Widths']);
      if (firstChar != null && widthsRaw is List<Object?>) {
        for (int i = 0; i < widthsRaw.length; i++) {
          final w = _asDouble(widthsRaw[i]);
          if (w != null) exact[firstChar + i] = w * widthTo1000;
        }
      }
      final descriptor = doc.resolveDict(dict['FontDescriptor']);
      final missing = _asDouble(descriptor?['MissingWidth']);
      if (missing != null && missing > 0) defaultWidth = missing * widthTo1000;
    }

    return _FontWidthTable(
      exact: exact,
      ranges: ranges,
      defaultWidth: defaultWidth,
      isCourier: isCourier,
    );
  }
}

class _PdfFontInfo {
  const _PdfFontInfo({
    required this.isCourier,
    required this.isTwoByte,
    required this.cmap,
    required this.singleByteMap,
    required this.widths,
  });

  final bool isCourier;
  final bool isTwoByte;
  final _ParsedCMap? cmap;
  final Map<int, String> singleByteMap;
  final _FontWidthTable widths;

  List<({int code, int byteLen, String text})> decodeGlyphs(Uint8List raw) {
    final out = <({int code, int byteLen, String text})>[];
    if (raw.isEmpty) return out;

    final parsedCmap = cmap;
    if (parsedCmap != null && parsedCmap.map.isNotEmpty) {
      int idx = 0;
      if (parsedCmap.codeSpaceRanges.isNotEmpty) {
        while (idx < raw.length) {
          bool matched = false;
          for (final r in parsedCmap.codeSpaceRanges) {
            if (r.byteLen <= 0 || r.byteLen > 8 || idx + r.byteLen > raw.length) continue;
            final code = _readBeInt(raw, idx, r.byteLen);
            if (code >= r.start && code <= r.end) {
              out.add((
                code: code,
                byteLen: r.byteLen,
                text: parsedCmap.map[code] ?? '',
              ));
              idx += r.byteLen;
              matched = true;
              break;
            }
          }
          if (!matched) {
            final step = (isTwoByte && idx + 2 <= raw.length) ? 2 : 1;
            final code = _readBeInt(raw, idx, step);
            out.add((
              code: code,
              byteLen: step,
              text: parsedCmap.map[code] ?? '',
            ));
            idx += step;
          }
        }
        return out;
      }

      if (isTwoByte && raw.length >= 2) {
        while (idx + 1 < raw.length) {
          final cid = (raw[idx] << 8) | raw[idx + 1];
          out.add((code: cid, byteLen: 2, text: parsedCmap.map[cid] ?? ''));
          idx += 2;
        }
        return out;
      }

      for (final b in raw) {
        final mapped = parsedCmap.map[b] ??
            ((b >= 0x20 && b <= 0x7E) ? String.fromCharCode(b) : '');
        out.add((code: b, byteLen: 1, text: mapped));
      }
      return out;
    }

    for (final b in raw) {
      if (b == 0x00) continue;
      final high = singleByteMap[b];
      if (high != null) {
        out.add((code: b, byteLen: 1, text: high));
      } else if (b == 0x09 ||
          b == 0x0A ||
          b == 0x0D ||
          (b >= 0x20 && (b < 0x80 || b >= 0xA0))) {
        out.add((code: b, byteLen: 1, text: String.fromCharCode(b)));
      }
    }
    return out;
  }
}

class _Matrix2D {
  const _Matrix2D(this.a, this.b, this.c, this.d, this.e, this.f);
  static const _Matrix2D identity = _Matrix2D(1, 0, 0, 1, 0, 0);

  final double a;
  final double b;
  final double c;
  final double d;
  final double e;
  final double f;

  _Matrix2D multiply(_Matrix2D m) => _Matrix2D(
        a * m.a + b * m.c,
        a * m.b + b * m.d,
        c * m.a + d * m.c,
        c * m.b + d * m.d,
        e * m.a + f * m.c + m.e,
        e * m.b + f * m.d + m.f,
      );
}

class _GraphicsState {
  _GraphicsState({
    required this.ctm,
    required this.fontInfo,
    required this.fontSize,
    required this.leading,
    required this.charSpace,
    required this.wordSpace,
    required this.horizScale,
    required this.rise,
    this.fillAlpha = 1.0,
    this.fillGray = 0.0,
    this.fillColorSpace = 'DeviceGray',
  });

  _Matrix2D ctm;
  _PdfFontInfo? fontInfo;
  double fontSize;
  double leading;
  double charSpace;
  double wordSpace;
  double horizScale;
  double rise;
  double fillAlpha;
  double fillGray;
  String fillColorSpace;

  _GraphicsState clone() => _GraphicsState(
        ctm: ctm,
        fontInfo: fontInfo,
        fontSize: fontSize,
        leading: leading,
        charSpace: charSpace,
        wordSpace: wordSpace,
        horizScale: horizScale,
        rise: rise,
        fillAlpha: fillAlpha,
        fillGray: fillGray,
        fillColorSpace: fillColorSpace,
      );
}

class _TextFragment {
  const _TextFragment({
    required this.x,
    required this.y,
    required this.endX,
    required this.height,
    required this.text,
  });

  final double x;
  final double y;
  final double endX;
  final double height;
  final String text;

  _TextFragment? trimmedForLayout() {
    if (text.isEmpty) return null;
    final avgW = math.max(0.0, (endX - x) / text.length);
    int leftTrim = 0;
    while (leftTrim < text.length &&
        (text.codeUnitAt(leftTrim) <= 0x20 ||
            text.codeUnitAt(leftTrim) == 0xA0)) {
      leftTrim++;
    }
    int rightTrim = text.length;
    while (rightTrim > leftTrim &&
        (text.codeUnitAt(rightTrim - 1) <= 0x20 ||
            text.codeUnitAt(rightTrim - 1) == 0xA0)) {
      rightTrim--;
    }
    if (leftTrim >= rightTrim) return null;
    final sX = x + leftTrim * avgW;
    final eX = endX - (text.length - rightTrim) * avgW;
    return _TextFragment(
      x: sX,
      y: y,
      endX: math.max(sX, eX),
      height: height,
      text: text.substring(leftTrim, rightTrim),
    );
  }
}

class _VisualLine {
  _VisualLine({
    required this.baselineY,
    required this.maxHeight,
    required this.items,
  });

  final double baselineY;
  double maxHeight;
  final List<_TextFragment> items;
}

class _PageContentExtractor {
  _PageContentExtractor({
    required this.doc,
    required this.fragments,
    this.onFilteredWatermark,
  });

  final _PdfDocument doc;
  final List<_TextFragment> fragments;
  final void Function()? onFilteredWatermark;

  void processStream(
    Uint8List streamBytes, {
    required Map<String, Object?> fontResources,
    required Map<String, Object?> xObjectResources,
    Map<String, Object?> extGStateResources = const <String, Object?>{},
    int pageIndex = 0,
    int initialWatermarkDepth = 0,
    _GraphicsState? initialState,
    required int depth,
  }) {
    if (depth > 8 || streamBytes.isEmpty) return;

    final tokens = _tokenizeContentStream(streamBytes);
    final stateStack = <_GraphicsState>[];
    var gs = initialState != null
        ? initialState.clone()
        : _GraphicsState(
            ctm: _Matrix2D.identity,
            fontInfo: null,
            fontSize: 12.0,
            leading: 12.0,
            charSpace: 0.0,
            wordSpace: 0.0,
            horizScale: 100.0,
            rise: 0.0,
          );

    final artifactStack = <bool>[];
    int watermarkDepth = initialWatermarkDepth;
    bool inText = false;
    _Matrix2D tm = _Matrix2D.identity;
    _Matrix2D tlm = _Matrix2D.identity;
    final operandStack = <_ContentToken>[];

    void emitStringOrArray(List<_ContentPiece> pieces) {
      final fullM = tm.multiply(gs.ctm);
      final effScaleX = math.sqrt(fullM.a * fullM.a + fullM.b * fullM.b);
      final effScaleY = math.sqrt(fullM.c * fullM.c + fullM.d * fullM.d);
      if (effScaleX <= 0.0001 || effScaleY <= 0.0001) return;

      final th = gs.horizScale / 100.0;
      final font = gs.fontInfo;
      final effFontSize = gs.fontSize.abs() * effScaleY;
      final isRotatedOrSkewed = fullM.b.abs() / effScaleX > 0.12 ||
          fullM.c.abs() / effScaleY > 0.12;
      final isWatermarkArtifact = watermarkDepth > 0;
      final isTranslucent = gs.fillAlpha < 0.60;
      final isFaintGray = gs.fillGray > 0.68 && gs.fillGray < 0.995;
      final isOversizedStamp = effFontSize > (pageIndex == 0 ? 32.0 : 24.0) &&
          (pageIndex > 0 || gs.fillAlpha < 0.85 || gs.fillGray > 0.45);
      final skipEmit = isWatermarkArtifact ||
          isRotatedOrSkewed ||
          isTranslucent ||
          isFaintGray ||
          isOversizedStamp;

      final isCourier = font?.isCourier ?? false;
      final spaceThreshold = effFontSize * (isCourier ? 0.25 : 0.18);
      final splitThreshold = effFontSize * 1.8;

      final buf = StringBuffer();
      double fragStartX = 0.0;
      double fragStartY = 0.0;
      double fragEndX = 0.0;
      bool pendingSpace = false;

      void flushFrag() {
        if (buf.isNotEmpty) {
          final str = buf.toString();
          if (skipEmit) {
            if (str.trim().isNotEmpty) onFilteredWatermark?.call();
          } else {
            fragments.add(_TextFragment(
              x: fragStartX,
              y: fragStartY,
              endX: fragEndX,
              height: effFontSize,
              text: str,
            ));
          }
          buf.clear();
        }
        pendingSpace = false;
      }

      for (final piece in pieces) {
        final adj = piece.adjust;
        if (adj != null) {
          final txAdj = (-adj / 1000.0) * gs.fontSize * th;
          final gapPt = txAdj * effScaleX;
          if (gapPt >= splitThreshold) {
            flushFrag();
          } else if (gapPt >= spaceThreshold && buf.isNotEmpty) {
            pendingSpace = true;
          }
          tm = _Matrix2D(1, 0, 0, 1, txAdj, 0).multiply(tm);
          continue;
        }

        final rawBytes = piece.bytes;
        if (rawBytes == null || rawBytes.isEmpty) continue;

        final glyphs = font != null
            ? font.decodeGlyphs(rawBytes)
            : _decodeFallbackSingleByte(rawBytes);

        for (final g in glyphs) {
          final w0 = font != null
              ? font.widths.widthFor(g.code, g.text)
              : (g.text == ' ' ? 278.0 : 520.0);
          final wordSp =
              (g.byteLen == 1 && g.code == 0x20) ? gs.wordSpace : 0.0;
          final tx =
              ((w0 / 1000.0) * gs.fontSize + gs.charSpace + wordSp) * th;

          if (g.text.isEmpty ||
              g.text == '\u0000' ||
              g.text == '\r' ||
              g.text == '\n') {
            tm = _Matrix2D(1, 0, 0, 1, tx, 0).multiply(tm);
            continue;
          }
          if (g.text == ' ' || g.text == '\u00A0' || g.text == '\t') {
            if (buf.isNotEmpty) pendingSpace = true;
            tm = _Matrix2D(1, 0, 0, 1, tx, 0).multiply(tm);
            continue;
          }

          final riseM = _Matrix2D(1, 0, 0, 1, 0, gs.rise);
          final glyphOrigin = riseM.multiply(tm).multiply(gs.ctm);
          final nextTm = _Matrix2D(1, 0, 0, 1, tx, 0).multiply(tm);
          final glyphEnd = riseM.multiply(nextTm).multiply(gs.ctm);

          if (buf.isEmpty) {
            fragStartX = glyphOrigin.e;
            fragStartY = glyphOrigin.f;
          } else if (pendingSpace) {
            buf.write(' ');
            pendingSpace = false;
          }
          buf.write(g.text);
          fragEndX = math.max(glyphOrigin.e, glyphEnd.e);
          tm = nextTm;
        }
      }

      flushFrag();
    }

    for (final tok in tokens) {
      if (tok.kind != _CTokenKind.operator) {
        operandStack.add(tok);
        continue;
      }

      switch (tok.text) {
        case 'q':
          if (stateStack.length < 64) stateStack.add(gs.clone());
          break;
        case 'Q':
          if (stateStack.isNotEmpty) gs = stateStack.removeLast();
          break;
        case 'gs':
          if (operandStack.isNotEmpty &&
              operandStack.last.kind == _CTokenKind.name) {
            final gsDict = doc.resolveDict(
              extGStateResources[operandStack.last.text],
            );
            if (gsDict != null) {
              final ca = _asDouble(gsDict['ca']);
              if (ca != null) gs.fillAlpha = ca.clamp(0.0, 1.0);
            }
          }
          break;
        case 'g':
          if (operandStack.isNotEmpty && operandStack.last.numVal != null) {
            gs.fillColorSpace = 'DeviceGray';
            gs.fillGray = operandStack.last.numVal!.clamp(0.0, 1.0);
          }
          break;
        case 'rg':
          if (operandStack.length >= 3) {
            final n = operandStack.length;
            final r = (operandStack[n - 3].numVal ?? 0.0).clamp(0.0, 1.0);
            final g = (operandStack[n - 2].numVal ?? 0.0).clamp(0.0, 1.0);
            final b = (operandStack[n - 1].numVal ?? 0.0).clamp(0.0, 1.0);
            gs.fillColorSpace = 'DeviceRGB';
            gs.fillGray = (0.299 * r + 0.587 * g + 0.114 * b).clamp(0.0, 1.0);
          }
          break;
        case 'k':
          if (operandStack.length >= 4) {
            final n = operandStack.length;
            final c = (operandStack[n - 4].numVal ?? 0.0).clamp(0.0, 1.0);
            final m = (operandStack[n - 3].numVal ?? 0.0).clamp(0.0, 1.0);
            final y = (operandStack[n - 2].numVal ?? 0.0).clamp(0.0, 1.0);
            final k = (operandStack[n - 1].numVal ?? 0.0).clamp(0.0, 1.0);
            final r = (1.0 - c) * (1.0 - k);
            final g = (1.0 - m) * (1.0 - k);
            final b = (1.0 - y) * (1.0 - k);
            gs.fillColorSpace = 'DeviceCMYK';
            gs.fillGray = (0.299 * r + 0.587 * g + 0.114 * b).clamp(0.0, 1.0);
          }
          break;
        case 'cs':
          if (operandStack.isNotEmpty &&
              operandStack.last.kind == _CTokenKind.name) {
            gs.fillColorSpace = operandStack.last.text;
          }
          break;
        case 'sc':
        case 'scn':
          final nums = operandStack
              .where((t) => t.numVal != null)
              .map((t) => t.numVal!.clamp(0.0, 1.0))
              .toList();
          if ((gs.fillColorSpace == 'DeviceGray' ||
                  gs.fillColorSpace == 'CalGray') &&
              nums.length == 1) {
            gs.fillGray = nums[0];
          } else if ((gs.fillColorSpace == 'DeviceRGB' ||
                  gs.fillColorSpace == 'CalRGB') &&
              nums.length == 3) {
            gs.fillGray = 0.299 * nums[0] + 0.587 * nums[1] + 0.114 * nums[2];
          } else if (gs.fillColorSpace == 'DeviceCMYK' && nums.length == 4) {
            final r = (1.0 - nums[0]) * (1.0 - nums[3]);
            final g = (1.0 - nums[1]) * (1.0 - nums[3]);
            final b = (1.0 - nums[2]) * (1.0 - nums[3]);
            gs.fillGray = 0.299 * r + 0.587 * g + 0.114 * b;
          }
          break;
        case 'BMC':
          bool isWm = false;
          if (operandStack.isNotEmpty &&
              operandStack.last.kind == _CTokenKind.name) {
            final tag = operandStack.last.text.toLowerCase();
            isWm = tag == 'watermark' || tag == 'background';
          }
          artifactStack.add(isWm);
          if (isWm) watermarkDepth++;
          break;
        case 'BDC':
          bool isWm = false;
          for (final t in operandStack) {
            final low = t.text.toLowerCase();
            if (t.kind == _CTokenKind.name &&
                (low == 'watermark' || low == 'background')) {
              isWm = true;
              break;
            }
            if (low.contains('watermark') || low.contains('/background')) {
              isWm = true;
              break;
            }
          }
          artifactStack.add(isWm);
          if (isWm) watermarkDepth++;
          break;
        case 'EMC':
          if (artifactStack.isNotEmpty && artifactStack.removeLast()) {
            if (watermarkDepth > 0) watermarkDepth--;
          }
          break;
        case 'cm':
          if (operandStack.length >= 6) {
            final n = operandStack.length;
            gs.ctm = _Matrix2D(
              operandStack[n - 6].numVal ?? 1.0,
              operandStack[n - 5].numVal ?? 0.0,
              operandStack[n - 4].numVal ?? 0.0,
              operandStack[n - 3].numVal ?? 1.0,
              operandStack[n - 2].numVal ?? 0.0,
              operandStack[n - 1].numVal ?? 0.0,
            ).multiply(gs.ctm);
          }
          break;
        case 'BT':
          inText = true;
          tm = _Matrix2D.identity;
          tlm = _Matrix2D.identity;
          break;
        case 'ET':
          inText = false;
          break;
        case 'Tf':
          if (operandStack.length >= 2) {
            final n = operandStack.length;
            final nameTok = operandStack[n - 2];
            final sizeTok = operandStack[n - 1];
            if (nameTok.kind == _CTokenKind.name) {
              gs.fontInfo = doc.getFontInfo(fontResources[nameTok.text]);
            }
            if (sizeTok.numVal != null) gs.fontSize = sizeTok.numVal!;
          }
          break;
        case 'TL':
          if (operandStack.isNotEmpty && operandStack.last.numVal != null) {
            gs.leading = operandStack.last.numVal!;
          }
          break;
        case 'Tc':
          if (operandStack.isNotEmpty && operandStack.last.numVal != null) {
            gs.charSpace = operandStack.last.numVal!;
          }
          break;
        case 'Tw':
          if (operandStack.isNotEmpty && operandStack.last.numVal != null) {
            gs.wordSpace = operandStack.last.numVal!;
          }
          break;
        case 'Tz':
          if (operandStack.isNotEmpty && operandStack.last.numVal != null) {
            gs.horizScale = operandStack.last.numVal!;
          }
          break;
        case 'Ts':
          if (operandStack.isNotEmpty && operandStack.last.numVal != null) {
            gs.rise = operandStack.last.numVal!;
          }
          break;
        case 'Tm':
          if (operandStack.length >= 6) {
            final n = operandStack.length;
            tm = tlm = _Matrix2D(
              operandStack[n - 6].numVal ?? 1.0,
              operandStack[n - 5].numVal ?? 0.0,
              operandStack[n - 4].numVal ?? 0.0,
              operandStack[n - 3].numVal ?? 1.0,
              operandStack[n - 2].numVal ?? 0.0,
              operandStack[n - 1].numVal ?? 0.0,
            );
          }
          break;
        case 'Td':
          if (operandStack.length >= 2) {
            final n = operandStack.length;
            final tx = operandStack[n - 2].numVal ?? 0.0;
            final ty = operandStack[n - 1].numVal ?? 0.0;
            tlm = _Matrix2D(1, 0, 0, 1, tx, ty).multiply(tlm);
            tm = tlm;
          }
          break;
        case 'TD':
          if (operandStack.length >= 2) {
            final n = operandStack.length;
            final tx = operandStack[n - 2].numVal ?? 0.0;
            final ty = operandStack[n - 1].numVal ?? 0.0;
            gs.leading = -ty;
            tlm = _Matrix2D(1, 0, 0, 1, tx, ty).multiply(tlm);
            tm = tlm;
          }
          break;
        case 'T*':
          tlm = _Matrix2D(1, 0, 0, 1, 0, -gs.leading).multiply(tlm);
          tm = tlm;
          break;
        case 'Tj':
          final b = operandStack.isNotEmpty ? operandStack.last.bytes : null;
          if (inText && b != null) emitStringOrArray([_ContentPiece.bytes(b)]);
          break;
        case 'TJ':
          final arr = operandStack.isNotEmpty ? operandStack.last.array : null;
          if (inText && arr != null) {
            final pieces = <_ContentPiece>[];
            for (final item in arr) {
              if (item.numVal != null) {
                pieces.add(_ContentPiece.adjust(item.numVal!));
              } else if (item.bytes != null) {
                pieces.add(_ContentPiece.bytes(item.bytes!));
              }
            }
            emitStringOrArray(pieces);
          }
          break;
        case "'":
          tlm = _Matrix2D(1, 0, 0, 1, 0, -gs.leading).multiply(tlm);
          tm = tlm;
          final b = operandStack.isNotEmpty ? operandStack.last.bytes : null;
          if (inText && b != null) emitStringOrArray([_ContentPiece.bytes(b)]);
          break;
        case '"':
          if (operandStack.length >= 3) {
            final n = operandStack.length;
            if (operandStack[n - 3].numVal != null) {
              gs.wordSpace = operandStack[n - 3].numVal!;
            }
            if (operandStack[n - 2].numVal != null) {
              gs.charSpace = operandStack[n - 2].numVal!;
            }
          }
          tlm = _Matrix2D(1, 0, 0, 1, 0, -gs.leading).multiply(tlm);
          tm = tlm;
          final b = operandStack.isNotEmpty ? operandStack.last.bytes : null;
          if (inText && b != null) emitStringOrArray([_ContentPiece.bytes(b)]);
          break;
        case 'Do':
          if (operandStack.isNotEmpty &&
              operandStack.last.kind == _CTokenKind.name) {
            final xObjRef = xObjectResources[operandStack.last.text];
            if (xObjRef is _PdfRef) {
              final xObjDict = doc.resolveDict(xObjRef);
              if (xObjDict != null && _asName(xObjDict['Subtype']) == 'Form') {
                final formBytes = doc.getDecodedStream(xObjRef.objId);
                if (formBytes != null && formBytes.isNotEmpty) {
                  final saved = gs.clone();
                  final mat = doc.resolve(xObjDict['Matrix']);
                  if (mat is List<Object?> && mat.length >= 6) {
                    gs.ctm = _Matrix2D(
                      _asDouble(mat[0]) ?? 1.0,
                      _asDouble(mat[1]) ?? 0.0,
                      _asDouble(mat[2]) ?? 0.0,
                      _asDouble(mat[3]) ?? 1.0,
                      _asDouble(mat[4]) ?? 0.0,
                      _asDouble(mat[5]) ?? 0.0,
                    ).multiply(gs.ctm);
                  }
                  final formFonts = <String, Object?>{...fontResources};
                  final formXObjs = <String, Object?>{...xObjectResources};
                  final formExtGStates = <String, Object?>{...extGStateResources};
                  final res = doc.resolveDict(xObjDict['Resources']);
                  if (res != null) {
                    final rf = doc.resolveDict(res['Font']);
                    if (rf != null) formFonts.addAll(rf);
                    final rx = doc.resolveDict(res['XObject']);
                    if (rx != null) formXObjs.addAll(rx);
                    final rgs = doc.resolveDict(res['ExtGState']);
                    if (rgs != null) formExtGStates.addAll(rgs);
                  }
                  processStream(
                    formBytes,
                    fontResources: formFonts,
                    xObjectResources: formXObjs,
                    extGStateResources: formExtGStates,
                    pageIndex: pageIndex,
                    initialWatermarkDepth: watermarkDepth,
                    initialState: gs,
                    depth: depth + 1,
                  );
                  gs = saved;
                }
              }
            }
          }
          break;
      }
      operandStack.clear();
    }
  }

  static List<({int code, int byteLen, String text})> _decodeFallbackSingleByte(
    Uint8List raw,
  ) {
    final out = <({int code, int byteLen, String text})>[];
    for (final b in raw) {
      if (b == 0x00) continue;
      final high = _winAnsiHighMap[b];
      if (high != null) {
        out.add((code: b, byteLen: 1, text: high));
      } else if (b == 0x09 ||
          b == 0x0A ||
          b == 0x0D ||
          (b >= 0x20 && (b < 0x80 || b >= 0xA0))) {
        out.add((code: b, byteLen: 1, text: String.fromCharCode(b)));
      }
    }
    return out;
  }
}

enum _CTokenKind { name, number, string, array, operator }

class _ContentToken {
  const _ContentToken._({
    required this.kind,
    this.text = '',
    this.numVal,
    this.bytes,
    this.array,
  });

  const _ContentToken.name(String name)
      : this._(kind: _CTokenKind.name, text: name);

  const _ContentToken.number(double value)
      : this._(kind: _CTokenKind.number, numVal: value);

  const _ContentToken.string(Uint8List raw)
      : this._(kind: _CTokenKind.string, bytes: raw);

  const _ContentToken.array(List<_ContentToken> items)
      : this._(kind: _CTokenKind.array, array: items);

  const _ContentToken.op(String op)
      : this._(kind: _CTokenKind.operator, text: op);

  final _CTokenKind kind;
  final String text;
  final double? numVal;
  final Uint8List? bytes;
  final List<_ContentToken>? array;
}

class _ContentPiece {
  const _ContentPiece.bytes(this.bytes) : adjust = null;
  const _ContentPiece.adjust(this.adjust) : bytes = null;

  final Uint8List? bytes;
  final double? adjust;
}

List<_ContentToken> _tokenizeContentStream(Uint8List data) {
  final reader = _PdfByteReader(data, 0);
  final tokens = <_ContentToken>[];

  while (!reader.isEof) {
    reader.skipWsAndComments();
    if (reader.isEof) break;

    final c = reader.bytes[reader.pos];
    if (c == 0x28) {
      tokens.add(_ContentToken.string(reader.readLiteralString()));
      continue;
    }
    if (c == 0x3C) {
      if (reader.pos + 1 < reader.limit &&
          reader.bytes[reader.pos + 1] == 0x3C) {
        reader.skipDict();
      } else {
        tokens.add(_ContentToken.string(reader.readHexString()));
      }
      continue;
    }
    if (c == 0x5B) {
      reader.pos++;
      final items = <_ContentToken>[];
      while (!reader.isEof) {
        reader.skipWsAndComments();
        if (reader.isEof) break;
        final ic = reader.bytes[reader.pos];
        if (ic == 0x5D) {
          reader.pos++;
          break;
        }
        final prevPos = reader.pos;
        if (ic == 0x28) {
          items.add(_ContentToken.string(reader.readLiteralString()));
        } else if (ic == 0x3C) {
          if (reader.pos + 1 < reader.limit &&
              reader.bytes[reader.pos + 1] == 0x3C) {
            reader.skipDict();
          } else {
            items.add(_ContentToken.string(reader.readHexString()));
          }
        } else if (ic == 0x2F) {
          items.add(_ContentToken.name(reader.readName()));
        } else {
          final w = reader.readWord();
          final numVal = double.tryParse(w);
          if (numVal != null) items.add(_ContentToken.number(numVal));
        }
        if (reader.pos == prevPos) reader.pos++;
      }
      tokens.add(_ContentToken.array(items));
      continue;
    }
    if (c == 0x2F) {
      tokens.add(_ContentToken.name(reader.readName()));
      continue;
    }
    if (c == 0x27 || c == 0x22) {
      tokens.add(_ContentToken.op(String.fromCharCode(c)));
      reader.pos++;
      continue;
    }
    if (c == 0x5D || c == 0x29 || c == 0x3E || c == 0x7B || c == 0x7D) {
      reader.pos++;
      continue;
    }

    final word = reader.readWord();
    if (word.isEmpty) {
      reader.pos++;
      continue;
    }
    if (word == 'BI') {
      reader.skipInlineImage();
      continue;
    }
    final numVal = double.tryParse(word);
    if (numVal != null) {
      tokens.add(_ContentToken.number(numVal));
    } else if (word != 'true' && word != 'false' && word != 'null') {
      tokens.add(_ContentToken.op(word));
    }
  }

  return tokens;
}

class _PdfByteReader {
  _PdfByteReader(this.bytes, this.pos, {int? limit})
      : limit = limit ?? bytes.length;

  final Uint8List bytes;
  int pos;
  final int limit;

  bool get isEof => pos >= limit;

  void skipWsAndComments() {
    while (pos < limit) {
      final b = bytes[pos];
      if (b <= 0x20) {
        pos++;
      } else if (b == 0x25) {
        pos++;
        while (pos < limit && bytes[pos] != 0x0A && bytes[pos] != 0x0D) {
          pos++;
        }
      } else {
        break;
      }
    }
  }

  bool matchesKeyword(String kw) {
    if (!_matchAsciiAt(bytes, pos, kw, limit: limit)) return false;
    final after = pos + kw.length;
    return after >= limit || _isWsOrDelim(bytes[after]);
  }

  String readWord() {
    skipWsAndComments();
    final start = pos;
    while (pos < limit && !_isWsOrDelim(bytes[pos])) {
      pos++;
    }
    return String.fromCharCodes(bytes, start, pos);
  }

  int? readInt() {
    skipWsAndComments();
    final saved = pos;
    final word = readWord();
    final val = int.tryParse(word);
    if (val == null) pos = saved;
    return val;
  }

  String readName() {
    skipWsAndComments();
    if (isEof || bytes[pos] != 0x2F) return '';
    pos++;
    final out = <int>[];
    while (pos < limit && !_isWsOrDelim(bytes[pos])) {
      final b = bytes[pos];
      if (b == 0x23 && pos + 2 < limit) {
        final h1 = _hexVal(bytes[pos + 1]);
        final h2 = _hexVal(bytes[pos + 2]);
        if (h1 >= 0 && h2 >= 0) {
          out.add((h1 << 4) | h2);
          pos += 3;
          continue;
        }
      }
      out.add(b);
      pos++;
    }
    return String.fromCharCodes(out);
  }

  Uint8List readLiteralString() {
    if (isEof || bytes[pos] != 0x28) return Uint8List(0);
    pos++;
    final out = <int>[];
    int depth = 1;
    while (pos < limit && depth > 0) {
      final b = bytes[pos++];
      if (b == 0x5C) {
        if (pos >= limit) break;
        final esc = bytes[pos++];
        switch (esc) {
          case 0x6E:
            out.add(0x0A);
            break;
          case 0x72:
            out.add(0x0D);
            break;
          case 0x74:
            out.add(0x09);
            break;
          case 0x62:
            out.add(0x08);
            break;
          case 0x66:
            out.add(0x0C);
            break;
          case 0x28:
          case 0x29:
          case 0x5C:
            out.add(esc);
            break;
          case 0x0D:
            if (pos < limit && bytes[pos] == 0x0A) pos++;
            break;
          case 0x0A:
            break;
          default:
            if (esc >= 0x30 && esc <= 0x37) {
              int val = esc - 0x30;
              for (int k = 0; k < 2 && pos < limit; k++) {
                final d = bytes[pos];
                if (d < 0x30 || d > 0x37) break;
                val = (val << 3) | (d - 0x30);
                pos++;
              }
              out.add(val & 0xFF);
            } else {
              out.add(esc);
            }
        }
      } else if (b == 0x28) {
        depth++;
        out.add(b);
      } else if (b == 0x29) {
        depth--;
        if (depth > 0) out.add(b);
      } else if (b == 0x0D) {
        if (pos < limit && bytes[pos] == 0x0A) pos++;
        out.add(0x0A);
      } else {
        out.add(b);
      }
    }
    return Uint8List.fromList(out);
  }

  Uint8List readHexString() {
    if (isEof || bytes[pos] != 0x3C) return Uint8List(0);
    final out = <int>[];
    pos++;
    int? high;
    while (pos < limit) {
      final c = bytes[pos++];
      if (c == 0x3E) break;
      final v = _hexVal(c);
      if (v < 0) continue;
      if (high == null) {
        high = v;
      } else {
        out.add((high << 4) | v);
        high = null;
      }
    }
    if (high != null) out.add(high << 4);
    return Uint8List.fromList(out);
  }

  void skipDict() {
    if (pos + 1 >= limit || bytes[pos] != 0x3C || bytes[pos + 1] != 0x3C) {
      return;
    }
    pos += 2;
    int depth = 1;
    while (pos < limit && depth > 0) {
      final c = bytes[pos];
      if (c == 0x28) {
        readLiteralString();
      } else if (c == 0x25) {
        skipWsAndComments();
      } else if (c == 0x3C && pos + 1 < limit && bytes[pos + 1] == 0x3C) {
        depth++;
        pos += 2;
      } else if (c == 0x3E && pos + 1 < limit && bytes[pos + 1] == 0x3E) {
        depth--;
        pos += 2;
      } else {
        pos++;
      }
    }
  }

  void skipInlineImage() {
    final idPos = _findKeyword(bytes, pos, 'ID', limit: limit);
    if (idPos < 0) {
      pos = limit;
      return;
    }
    var cur = idPos + 2;
    if (cur < limit && bytes[cur] <= 0x20) cur++;
    while (cur < limit) {
      final eiPos = _findKeyword(bytes, cur, 'EI', limit: limit);
      if (eiPos < 0) {
        pos = limit;
        return;
      }
      if (eiPos > cur && bytes[eiPos - 1] <= 0x20) {
        pos = eiPos + 2;
        return;
      }
      cur = eiPos + 2;
    }
    pos = limit;
  }

  Object? readValue() {
    skipWsAndComments();
    if (isEof) return null;

    final c = bytes[pos];
    if (c == 0x3C) {
      if (pos + 1 < limit && bytes[pos + 1] == 0x3C) {
        return _readDict();
      }
      return readHexString();
    }
    if (c == 0x5B) return _readArray();
    if (c == 0x2F) return _PdfName(readName());
    if (c == 0x28) return readLiteralString();

    final word = readWord();
    if (word.isEmpty) {
      pos++;
      return null;
    }
    if (word == 'true') return true;
    if (word == 'false') return false;
    if (word == 'null') return null;

    final intVal = int.tryParse(word);
    if (intVal != null) {
      if (intVal >= 0) {
        final saved = pos;
        skipWsAndComments();
        final gen = readInt();
        if (gen != null && gen >= 0) {
          skipWsAndComments();
          if (matchesKeyword('R')) {
            pos += 1;
            return _PdfRef(intVal);
          }
        }
        pos = saved;
      }
      return intVal;
    }

    final dblVal = double.tryParse(word);
    if (dblVal != null) return dblVal;

    return _PdfName(word);
  }

  Map<String, Object?> _readDict() {
    final map = <String, Object?>{};
    pos += 2;
    while (!isEof) {
      skipWsAndComments();
      if (isEof) break;
      if (pos + 1 < limit && bytes[pos] == 0x3E && bytes[pos + 1] == 0x3E) {
        pos += 2;
        break;
      }
      if (bytes[pos] != 0x2F) {
        pos++;
        continue;
      }
      final key = readName();
      final value = readValue();
      if (key.isNotEmpty) map[key] = value;
    }
    return map;
  }

  List<Object?> _readArray() {
    final list = <Object?>[];
    pos++;
    while (!isEof) {
      skipWsAndComments();
      if (isEof) break;
      if (bytes[pos] == 0x5D) {
        pos++;
        break;
      }
      final prevPos = pos;
      final item = readValue();
      if (pos == prevPos) {
        pos++;
        continue;
      }
      list.add(item);
    }
    return list;
  }
}

bool _isWsOrDelim(int b) {
  return b <= 0x20 ||
      b == 0x28 ||
      b == 0x29 ||
      b == 0x3C ||
      b == 0x3E ||
      b == 0x5B ||
      b == 0x5D ||
      b == 0x7B ||
      b == 0x7D ||
      b == 0x2F ||
      b == 0x25;
}

int _hexVal(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
  if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
  return -1;
}

int _readBeInt(Uint8List data, int offset, int byteCount) {
  if (byteCount <= 0 || offset < 0 || offset + byteCount > data.length) {
    return 0;
  }
  int val = 0;
  for (int i = 0; i < byteCount; i++) {
    val = (val << 8) | data[offset + i];
  }
  return val;
}

bool _matchAsciiAt(Uint8List bytes, int pos, String word, {int? limit}) {
  final end = limit ?? bytes.length;
  if (pos < 0 || pos + word.length > end) return false;
  for (int i = 0; i < word.length; i++) {
    if (bytes[pos + i] != word.codeUnitAt(i)) return false;
  }
  return true;
}

int _findKeyword(Uint8List bytes, int start, String kw, {int? limit}) {
  final end = limit ?? bytes.length;
  final first = kw.codeUnitAt(0);
  for (int i = start; i <= end - kw.length; i++) {
    if (bytes[i] != first) continue;
    if (!_matchAsciiAt(bytes, i, kw, limit: end)) continue;
    if (i > start && !_isWsOrDelim(bytes[i - 1])) continue;
    final after = i + kw.length;
    if (after < end && !_isWsOrDelim(bytes[after])) continue;
    return i;
  }
  return -1;
}

int? _asInt(Object? v) {
  if (v is int) return v;
  if (v is double) return v.round();
  return null;
}

double? _asDouble(Object? v) {
  if (v is double) return v;
  if (v is int) return v.toDouble();
  return null;
}

String? _asName(Object? v) => v is _PdfName ? v.value : null;

int? _asRefId(Object? v) => v is _PdfRef ? v.objId : null;

const Map<int, String> _winAnsiHighMap = <int, String>{
  0x80: '\u20AC',
  0x82: '\u201A',
  0x83: '\u0192',
  0x84: '\u201E',
  0x85: '\u2026',
  0x86: '\u2020',
  0x87: '\u2021',
  0x88: '\u02C6',
  0x89: '\u2030',
  0x8A: '\u0160',
  0x8B: '\u2039',
  0x8C: '\u0152',
  0x8E: '\u017D',
  0x91: '\u2018',
  0x92: '\u2019',
  0x93: '\u201C',
  0x94: '\u201D',
  0x95: '\u2022',
  0x96: '\u2013',
  0x97: '\u2014',
  0x98: '\u02DC',
  0x99: '\u2122',
  0x9A: '\u0161',
  0x9B: '\u203A',
  0x9C: '\u0153',
  0x9E: '\u017E',
  0x9F: '\u0178',
};

const Map<int, String> _macRomanDiffs = <int, String>{
  0xA5: '\u2022',
  0xA9: '\u00A9',
  0xC9: '\u2026',
  0xD0: '\u2013',
  0xD1: '\u2014',
  0xD2: '\u201C',
  0xD3: '\u201D',
  0xD4: '\u2018',
  0xD5: '\u2019',
};

String? _glyphNameToUnicode(String name) => switch (name) {
      'space' || 'nbspace' => ' ',
      'hyphen' => '-',
      'endash' => '\u2013',
      'emdash' => '\u2014',
      'quoteleft' => '\u2018',
      'quoteright' => '\u2019',
      'quotedblleft' => '\u201C',
      'quotedblright' => '\u201D',
      'quotesingle' => "'",
      'quotedbl' => '"',
      'ellipsis' => '\u2026',
      'bullet' => '\u2022',
      'copyright' => '\u00A9',
      'trademark' => '\u2122',
      'registered' => '\u00AE',
      'period' => '.',
      'comma' => ',',
      'colon' => ':',
      'semicolon' => ';',
      'exclam' => '!',
      'question' => '?',
      'parenleft' => '(',
      'parenright' => ')',
      'slash' => '/',
      'asterisk' => '*',
      _ => null,
    };
