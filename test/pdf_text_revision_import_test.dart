import 'dart:convert';
import 'dart:typed_data';

import 'package:eighthpage/codecs/pdf_text_importer.dart';
import 'package:eighthpage/codecs/smart_text_importer.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _buildMinimalTwoPagePdf() {
  const page1Stream = '''
BT
/F1 12 Tf
1 0 0 1 108 720 Tm
(INT. LAB - DAY) Tj
1 0 0 1 108 696 Tm
(A quiet room. Nothing moves.) Tj
ET
''';

  const page2Stream = '''
BT
/F1 12 Tf
1 0 0 1 300 756 Tm
(2ND PINK REV. \\(12/17/26\\)) Tj
1 0 0 1 510 756 Tm
(2.) Tj
1 0 0 1 108 720 Tm
(INT. HALLWAY - NIGHT) Tj
1 0 0 1 108 696 Tm
(Flickering fluorescent light.) Tj
ET
''';

  final objects = <String>[
    '1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n',
    '2 0 obj\n<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>\nendobj\n',
    '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 5 0 R >> >> /Contents 6 0 R >>\nendobj\n',
    '4 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 5 0 R >> >> /Contents 7 0 R >>\nendobj\n',
    '5 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>\nendobj\n',
    '6 0 obj\n<< /Length ${page1Stream.length} >>\nstream\n$page1Stream\nendstream\nendobj\n',
    '7 0 obj\n<< /Length ${page2Stream.length} >>\nstream\n$page2Stream\nendstream\nendobj\n',
  ];

  final buf = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[0];
  for (final obj in objects) {
    offsets.add(buf.length);
    buf.write(obj);
  }
  final xrefOffset = buf.length;
  buf.write('xref\n0 ${objects.length + 1}\n');
  buf.write('0000000000 65535 f \n');
  for (var i = 1; i < offsets.length; i++) {
    buf.write('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
  }
  buf.write(
    'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
    'startxref\n$xrefOffset\n%%EOF\n',
  );
  return Uint8List.fromList(latin1.encode(buf.toString()));
}

void main() {
  test('PdfTextImporter preserves form feeds and top-right page numbers', () {
    final pdfBytes = _buildMinimalTwoPagePdf();
    final extracted = PdfTextImporter.extractTextFromBytes(pdfBytes);

    // 1. Page break must be preserved as form feed
    expect(extracted.contains('\f'), isTrue);

    // 2. Top-right page number must still be present for header regex matching
    expect(extracted.contains('2.'), isTrue);

    // 3. SmartTextImporter should strip the running header & page number cleanly
    final imported = SmartTextImporter.importPlainText(
      id: 'pdf_rev_test',
      rawText: extracted,
    );
    expect(imported.elements, isNotEmpty);
    expect(
      imported.elements.any((e) => e.text.trim() == '2.'),
      isFalse,
      reason: 'Running page number should be stripped by SmartTextImporter',
    );
    expect(
      imported.elements.any((e) => e.text.contains('2ND PINK REV.')),
      isFalse,
      reason: 'Running revision header should not leak into script body',
    );
  });
}
