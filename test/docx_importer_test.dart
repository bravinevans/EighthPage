import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:eighthpage/codecs/docx_importer.dart';
import 'package:eighthpage/models/screenplay_element.dart';
import 'package:flutter_test/flutter_test.dart';

int _crc32(Uint8List data) {
  int crc = 0xFFFFFFFF;
  for (final b in data) {
    crc ^= b;
    for (int i = 0; i < 8; i++) {
      if ((crc & 1) != 0) {
        crc = (crc >>> 1) ^ 0xEDB88320;
      } else {
        crc = crc >>> 1;
      }
    }
  }
  return crc ^ 0xFFFFFFFF;
}

Uint8List _buildZip(
  Map<String, String> files, {
  bool deflate = true,
  int generalFlags = 0,
}) {
  final codec = ZLibCodec(raw: true);
  final out = BytesBuilder(copy: false);
  final central = BytesBuilder(copy: false);
  int offset = 0;

  for (final entry in files.entries) {
    final nameBytes = utf8.encode(entry.key);
    final raw = Uint8List.fromList(utf8.encode(entry.value));
    final comp = deflate ? Uint8List.fromList(codec.encode(raw)) : raw;
    final method = deflate ? 8 : 0;
    final crc = _crc32(raw);

    final lfh = ByteData(30);
    lfh.setUint32(0, 0x04034b50, Endian.little);
    lfh.setUint16(4, 20, Endian.little);
    lfh.setUint16(6, generalFlags, Endian.little);
    lfh.setUint16(8, method, Endian.little);
    lfh.setUint32(14, crc, Endian.little);
    lfh.setUint32(18, comp.length, Endian.little);
    lfh.setUint32(22, raw.length, Endian.little);
    lfh.setUint16(26, nameBytes.length, Endian.little);

    out.add(lfh.buffer.asUint8List());
    out.add(nameBytes);
    out.add(comp);

    final cdfh = ByteData(46);
    cdfh.setUint32(0, 0x02014b50, Endian.little);
    cdfh.setUint16(4, 20, Endian.little);
    cdfh.setUint16(6, 20, Endian.little);
    cdfh.setUint16(8, generalFlags, Endian.little);
    cdfh.setUint16(10, method, Endian.little);
    cdfh.setUint32(16, crc, Endian.little);
    cdfh.setUint32(20, comp.length, Endian.little);
    cdfh.setUint32(24, raw.length, Endian.little);
    cdfh.setUint16(28, nameBytes.length, Endian.little);
    cdfh.setUint32(42, offset, Endian.little);

    central.add(cdfh.buffer.asUint8List());
    central.add(nameBytes);

    offset += 30 + nameBytes.length + comp.length;
  }

  final cdBytes = central.takeBytes();
  final eocd = ByteData(22);
  eocd.setUint32(0, 0x06054b50, Endian.little);
  eocd.setUint16(8, files.length, Endian.little);
  eocd.setUint16(10, files.length, Endian.little);
  eocd.setUint32(12, cdBytes.length, Endian.little);
  eocd.setUint32(16, offset, Endian.little);

  out.add(cdBytes);
  out.add(eocd.buffer.asUint8List());
  return out.takeBytes();
}

const _sampleStylesXml = '''<?xml version="1.0" encoding="UTF-8"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:style w:type="paragraph" w:styleId="BaseScript">
    <w:pPr><w:ind w:left="0"/></w:pPr>
  </w:style>
  <w:style w:type="paragraph" w:styleId="CharacterCue">
    <w:basedOn w:val="BaseScript"/>
    <w:pPr><w:ind w:left="2880"/></w:pPr>
  </w:style>
</w:styles>''';

const _sampleDocXml = '''<?xml version="1.0" encoding="UTF-8"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:r><w:t>THE LAST SIGNAL</w:t></w:r></w:p>
    <w:p><w:r><w:t>by</w:t></w:r></w:p>
    <w:p><w:r><w:t>Jane Doe</w:t></w:r></w:p>
    <w:p><w:r><w:br w:type="page"/></w:r></w:p>
    <w:p><w:r><w:t>INT. OBSERVATORY - NIGHT</w:t></w:r></w:p>
    <w:p><w:r><w:t xml:space="preserve">Sparks &amp; static fill the room. </w:t></w:r><w:del><w:r><w:t>DELETED TEXT</w:t></w:r></w:del><w:ins><w:r><w:t>A dish turns.</w:t></w:r></w:ins></w:p>
    <w:p><w:pPr><w:pStyle w:val="CharacterCue"/></w:pPr><w:r><w:t>ELENA</w:t></w:r></w:p>
    <w:p><w:pPr><w:ind w:left="2160"/></w:pPr><w:r><w:t>(whispering)</w:t></w:r></w:p>
    <w:p><w:pPr><w:ind w:left="1440"/></w:pPr><w:r><w:t>Wait. Do you hear that?</w:t></w:r></w:p>
    <w:p><w:pPr><w:jc w:val="right"/></w:pPr><w:r><w:t>CUT TO:</w:t></w:r></w:p>
    <w:tbl><w:tr><w:tc>
      <w:p><w:r><w:t>EXT. ROOFTOP - DAWN</w:t></w:r></w:p>
      <w:p><w:r><w:t>Rain stops.</w:t><w:br/><w:t>Silence.</w:t></w:r></w:p>
    </w:tc></w:tr></w:tbl>
  </w:body>
</w:document>''';

void main() {
  for (final deflate in [true, false]) {
    test('DocxImporter parses ${deflate ? "deflated" : "stored"} .docx cleanly', () {
      final zipBytes = _buildZip(
        {
          'word/document.xml': _sampleDocXml,
          'word/styles.xml': _sampleStylesXml,
        },
        deflate: deflate,
      );

      final doc = DocxImporter.importDocxBytes(
        id: 'docx_1',
        bytes: zipBytes,
        fallbackTitle: 'fallback',
      );

      expect(doc.filePath, isNull);
      expect(doc.isDirty, isFalse);
      expect(doc.titlePage.title, 'THE LAST SIGNAL');

      final texts = doc.elements.map((e) => e.text).toList();
      expect(texts.any((t) => t.contains('DELETED TEXT')), isFalse);
      expect(texts.any((t) => t.contains('Sparks & static')), isTrue);
      expect(texts.any((t) => t.contains('A dish turns.')), isTrue);
      expect(
        doc.elements.any(
          (e) =>
              e.type == ScreenplayElementType.sceneHeading &&
              e.text == 'INT. OBSERVATORY - NIGHT',
        ),
        isTrue,
      );
      expect(
        doc.elements.any(
          (e) =>
              e.type == ScreenplayElementType.character && e.text == 'ELENA',
        ),
        isTrue,
      );
      expect(
        doc.elements.any(
          (e) =>
              e.type == ScreenplayElementType.parenthetical &&
              e.text == '(whispering)',
        ),
        isTrue,
      );
      expect(
        doc.elements.any(
          (e) =>
              e.type == ScreenplayElementType.dialogue &&
              e.text == 'Wait. Do you hear that?',
        ),
        isTrue,
      );
      expect(
        doc.elements.any(
          (e) =>
              e.type == ScreenplayElementType.transition && e.text == 'CUT TO:',
        ),
        isTrue,
      );
      expect(
        doc.elements.any(
          (e) =>
              e.type == ScreenplayElementType.sceneHeading &&
              e.text == 'EXT. ROOFTOP - DAWN',
        ),
        isTrue,
      );
    });
  }

  test('DocxImporter handles tabs and invalid/encrypted archives', () {
    final tabDoc = _buildZip({
      'word/document.xml': '''<?xml version="1.0" encoding="UTF-8"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:r><w:t>INT. LAB - DAY</w:t></w:r></w:p>
    <w:p><w:r><w:t>Oscilloscopes hum.</w:t></w:r></w:p>
    <w:p><w:r><w:tab/><w:tab/><w:tab/><w:tab/><w:t>MARCUS</w:t></w:r></w:p>
    <w:p><w:r><w:tab/><w:tab/><w:t>Loud and clear.</w:t></w:r></w:p>
  </w:body>
</w:document>''',
    });
    final parsed = DocxImporter.importDocxBytes(
      id: 'docx_tabs',
      bytes: tabDoc,
      fallbackTitle: 'Lab Test',
    );
    expect(
      parsed.elements.any(
        (e) => e.type == ScreenplayElementType.character && e.text == 'MARCUS',
      ),
      isTrue,
    );
    expect(
      parsed.elements.any(
        (e) =>
            e.type == ScreenplayElementType.dialogue &&
            e.text == 'Loud and clear.',
      ),
      isTrue,
    );

    expect(
      () => DocxImporter.importDocxBytes(
        id: 'bad',
        bytes: Uint8List.fromList([1, 2, 3, 4]),
      ),
      throwsA(isA<FormatException>()),
    );

    expect(
      () => DocxImporter.importDocxBytes(
        id: 'missing',
        bytes: _buildZip({'[Content_Types].xml': '<Types/>'}),
      ),
      throwsA(isA<FormatException>()),
    );

    expect(
      () => DocxImporter.importDocxBytes(
        id: 'enc',
        bytes: _buildZip({'word/document.xml': _sampleDocXml}, generalFlags: 1),
      ),
      throwsA(isA<FormatException>()),
    );
  });
}
