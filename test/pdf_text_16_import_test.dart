import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:eighthpage/codecs/pdf_text_importer.dart';
import 'package:eighthpage/codecs/smart_text_importer.dart';
import 'package:eighthpage/models/screenplay_element.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _encodePngUpRows(List<int> raw, int rowBytes) {
  final out = <int>[];
  var prev = List<int>.filled(rowBytes, 0);
  for (int off = 0; off < raw.length; off += rowBytes) {
    out.add(2); // PNG Up filter
    final cur = raw.sublist(off, off + rowBytes);
    for (int i = 0; i < rowBytes; i++) {
      out.add((cur[i] - prev[i]) & 0xFF);
    }
    prev = cur;
  }
  return Uint8List.fromList(zlib.encode(out));
}

Uint8List _buildPdf16ObjStmXRefPdf() {
  const cmap1 = '''
/CIDInit /ProcSet findresource begin
12 dict begin
begincodespacerange
<0000> <FFFF>
endcodespacerange
2 beginbfchar
<0001> <0048>
<0002> <0049>
endbfchar
end
''';
  const cmap2 = '''
/CIDInit /ProcSet findresource begin
12 dict begin
begincodespacerange
<0000> <FFFF>
endcodespacerange
2 beginbfchar
<0001> <004F>
<0002> <004B>
endbfchar
end
''';

  final p1PartA = latin1.encode('''
q
0.5 0 0 0.5 0 0 cm
BT
/C0_0 24 Tf
28 TL
1 0 0 1 216 1400 Tm
<00010002> Tj
ET
BT
/T1 24 Tf
1 0 0 1 216 1344 Tm
(Wait\\222s over.) Tj
1 0 0 1 216.6 1344 Tm
(Wait\\222s over.) Tj
T*
(literal endstream marker) Tj
ET
''');
  final p1PartB = latin1.encode('''
BT
/T1 24 Tf
1 0 0 1 600 1512 Tm
(PAGE ONE HEADER) Tj
ET
Q
''');
  final p2Content = latin1.encode('''
BT
/C0_0 12 Tf
1 0 0 1 108 720 Tm
<00010002> Tj
/T1 12 Tf
1 0 0 1 108 696 Tm
(INT. ROOF - NIGHT) Tj
ET
''');

  final cmap1Z = Uint8List.fromList(zlib.encode(latin1.encode(cmap1)));
  final cmap2Z = Uint8List.fromList(zlib.encode(latin1.encode(cmap2)));
  final p1AZ = Uint8List.fromList(zlib.encode(p1PartA));
  final p1BZ = Uint8List.fromList(zlib.encode(p1PartB));
  final p2Z = Uint8List.fromList(zlib.encode(p2Content));

  final stmObjects = <(int, String)>[
    (1, '<< /Type /Catalog /Pages 2 0 R >>'),
    (2, '<< /Type /Pages /Kids [10 0 R 5 0 R] /Count 2 >>'),
    (5, '<< /Type /Page /Parent 2 0 R /Resources << /Font << /C0_0 9 0 R /T1 11 0 R >> >> /Contents 7 0 R >>'),
    (8, '<< /Type /Font /Subtype /Type0 /Encoding /Identity-H /ToUnicode 3 0 R >>'),
    (9, '<< /Type /Font /Subtype /Type0 /Encoding /Identity-H /ToUnicode 4 0 R >>'),
    (10, '<< /Type /Page /Parent 2 0 R /Resources << /Font << /C0_0 8 0 R /T1 11 0 R >> >> /Contents [6 0 R 14 0 R] >>'),
    (11, '<< /Type /Font /Subtype /Type1 /BaseFont /Courier /Encoding /WinAnsiEncoding >>'),
  ];

  final headerBuf = StringBuffer();
  final bodyBuf = StringBuffer();
  for (final (id, txt) in stmObjects) {
    headerBuf.write('$id ${bodyBuf.length} ');
    bodyBuf.write('$txt\n');
  }
  final headerBytes = latin1.encode(headerBuf.toString());
  final objStmRaw = Uint8List.fromList([
    ...headerBytes,
    ...latin1.encode(bodyBuf.toString()),
  ]);
  final objStmZ = Uint8List.fromList(zlib.encode(objStmRaw));

  final out = BytesBuilder(copy: false);
  void writeStr(String s) => out.add(latin1.encode(s));
  writeStr('%PDF-1.6\n%\xE2\xE3\xCF\xD3\n');

  final offsets = <int, int>{};
  void writeStreamObj(int id, String dictExtra, Uint8List data) {
    offsets[id] = out.length;
    writeStr('$id 0 obj\n<< /Filter /FlateDecode $dictExtra /Length ${data.length} >>\nstream\n');
    out.add(data);
    writeStr('\nendstream\nendobj\n');
  }

  writeStreamObj(3, '', cmap1Z);
  writeStreamObj(4, '', cmap2Z);
  offsets[13] = out.length;
  writeStr('13 0 obj\n${p1AZ.length}\nendobj\n');
  offsets[6] = out.length;
  writeStr('6 0 obj\n<< /Filter /FlateDecode /Length 13 0 R >>\nstream\n');
  out.add(p1AZ);
  writeStr('\nendstream\nendobj\n');
  writeStreamObj(7, '', p2Z);
  writeStreamObj(14, '', p1BZ);
  writeStreamObj(12, '/Type /ObjStm /N ${stmObjects.length} /First ${headerBytes.length}', objStmZ);

  final xrefEntries = <int, (int, int, int)>{
    0: (0, 0, 255),
    1: (2, 12, 0),
    2: (2, 12, 1),
    3: (1, offsets[3]!, 0),
    4: (1, offsets[4]!, 0),
    5: (2, 12, 2),
    6: (1, offsets[6]!, 0),
    7: (1, offsets[7]!, 0),
    8: (2, 12, 3),
    9: (2, 12, 4),
    10: (2, 12, 5),
    11: (2, 12, 6),
    12: (1, offsets[12]!, 0),
    13: (1, offsets[13]!, 0),
    14: (1, offsets[14]!, 0),
  };
  final xrefOffset = out.length;
  xrefEntries[15] = (1, xrefOffset, 0);

  final rawRows = <int>[];
  for (int id = 0; id <= 15; id++) {
    final (t, f2, f3) = xrefEntries[id]!;
    rawRows.addAll([
      t,
      (f2 >> 24) & 0xFF,
      (f2 >> 16) & 0xFF,
      (f2 >> 8) & 0xFF,
      f2 & 0xFF,
      f3,
    ]);
  }
  final xrefZ = _encodePngUpRows(rawRows, 6);

  writeStr(
    '15 0 obj\n'
    '<< /Type /XRef /Size 16 /Root 1 0 R /W [1 4 1] '
    '/Filter /FlateDecode /DecodeParms << /Columns 6 /Predictor 12 >> '
    '/Length ${xrefZ.length} >>\nstream\n',
  );
  out.add(xrefZ);
  writeStr('\nendstream\nendobj\nstartxref\n$xrefOffset\n%%EOF\n');
  return out.toBytes();
}

void main() {
  test('handles PDF 1.6 XRef+Predictor, ObjStm, Kids order, per-page C0_0 fonts, cm, Y-sort, and WinAnsi', () {
    final extracted = PdfTextImporter.extractTextFromBytes(_buildPdf16ObjStmXRefPdf());
    final pages = extracted.split('\f');
    expect(pages.length, 2);

    final p1 = pages[0];
    final p2 = pages[1];
    expect(p1.indexOf('PAGE ONE HEADER'), lessThan(p1.indexOf('HI')));
    expect(p1, contains('HI'));
    expect(p1, isNot(contains('OK')));
    expect(p2, contains('OK'));
    expect(p2, contains('INT. ROOF - NIGHT'));
    expect(p1, contains('Wait\u2019s over.'));
    expect('Wait\u2019s over.'.allMatches(p1).length, 1);
    expect(p1, contains('literal endstream marker'));
  });

  test('ignores all-caps colon labels while keeping punctuated inline shouts', () {
    const raw = '''INT. CONTROL ROOM - NIGHT

CASE STATUS: INACTIVE
A red indicator blinks dead.

KAI: RUN!
''';
    final doc = SmartTextImporter.importPlainText(
      id: 'imp_caps_colon_label',
      rawText: raw,
    );
    expect(
      doc.elements.any(
        (e) =>
            e.type == ScreenplayElementType.character &&
            e.text.contains('CASE STATUS'),
      ),
      isFalse,
    );
    expect(
      doc.elements.any(
        (e) =>
            e.type == ScreenplayElementType.action &&
            e.text.contains('CASE STATUS: INACTIVE'),
      ),
      isTrue,
    );
    expect(
      doc.elements
          .where((e) => e.type == ScreenplayElementType.character)
          .map((e) => e.text)
          .toList(),
      ['KAI'],
    );
  });

  test('ignores lowercase colon prefixes while keeping capitalized inline speakers', () {
    const raw = '''INT. ALLEY - NIGHT

us: SOMEONE BREATHING heavily in the dark.

Dr. Smith: Come in before the rain starts.

THOMAS: (quietly) Not yet.
''';
    final doc = SmartTextImporter.importPlainText(
      id: 'imp_colon_case',
      rawText: raw,
    );
    expect(
      doc.elements.any((e) => e.type == ScreenplayElementType.character && e.text == 'US'),
      isFalse,
    );
    expect(
      doc.elements.any((e) => e.type == ScreenplayElementType.action && e.text.contains('us: SOMEONE BREATHING')),
      isTrue,
    );
    expect(
      doc.elements
          .where((e) => e.type == ScreenplayElementType.character)
          .map((e) => e.text)
          .toList(),
      ['DR. SMITH', 'THOMAS'],
    );
  });
}
