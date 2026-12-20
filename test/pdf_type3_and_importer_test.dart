import 'dart:convert';
import 'dart:typed_data';

import 'package:eighthpage/codecs/pdf_text_importer.dart';
import 'package:eighthpage/codecs/smart_text_importer.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _buildType3ChromiumPdf() {
  const toUnicode = '/CIDInit /ProcSet findresource begin\n'
      '12 dict begin\n'
      'begincmap\n'
      '1 begincodespacerange\n'
      '<00> <FF>\n'
      'endcodespacerange\n'
      '7 beginbfchar\n'
      '<01> <0048>\n'
      '<02> <0049>\n'
      '<03> <0020>\n'
      '<04> <004D>\n'
      '<05> <0041>\n'
      '<06> <0052>\n'
      '<07> <004B>\n'
      'endbfchar\n'
      'endcmap\n'
      'end\n'
      'end\n';

  const contentStream = '1 0 0 -1 0 792 cm\n'
      'BT\n'
      '/F4 26.66 Tf\n'
      '1 0 0 -1 72 100 Tm\n'
      '<01> Tj\n'
      '18.13 0 Td <02> Tj\n'
      '18.13 0 Td <03> Tj\n'
      '18.13 0 Td <04> Tj\n'
      '18.13 0 Td <05> Tj\n'
      '18.13 0 Td <06> Tj\n'
      '18.13 0 Td <07> Tj\n'
      'ET\n'
      'BT\n'
      '/F4 14.66 Tf\n'
      '1 0 0 -1 72 140 Tm\n'
      '<01> Tj\n'
      '8.795 0 Td <02> Tj\n'
      '8.795 0 Td <03> Tj\n'
      '8.795 0 Td <04> Tj\n'
      '8.795 0 Td <05> Tj\n'
      '8.795 0 Td <06> Tj\n'
      '8.795 0 Td <07> Tj\n'
      'ET\n';

  final toUnicodeBytes = ascii.encode(toUnicode);
  final streamBytes = ascii.encode(contentStream);
  final buf = BytesBuilder(copy: false);
  final offsets = <int>[0];

  void writeStr(String s) => buf.add(ascii.encode(s));
  void writeObj(int id, String body, [Uint8List? stream]) {
    offsets.add(buf.length);
    writeStr('$id 0 obj\n$body\n');
    if (stream != null) {
      writeStr('stream\n');
      buf.add(stream);
      writeStr('\nendstream\n');
    }
    writeStr('endobj\n');
  }

  writeStr('%PDF-1.4\n');
  writeObj(1, '<< /Type /Catalog /Pages 2 0 R >>');
  writeObj(2, '<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  writeObj(
    3,
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] '
    '/Resources << /Font << /F4 4 0 R >> >> /Contents 5 0 R >>',
  );
  writeObj(
    4,
    '<< /Type /Font /Subtype /Type3 '
    '/FontMatrix [0.00048828125 0 0 -0.00048828125 0 0] '
    '/FirstChar 0 /LastChar 12 /FontBBox [0 425 1229 -1514] '
    '/ToUnicode 6 0 R /FontDescriptor 7 0 R '
    '/Widths [1229 1229 1229 1229 1229 1229 1229 1229 1229 1229 1229 1229 1229] >>',
  );
  writeObj(5, '<< /Length ${streamBytes.length} >>', streamBytes);
  writeObj(6, '<< /Length ${toUnicodeBytes.length} >>', toUnicodeBytes);
  writeObj(
    7,
    '<< /Type /FontDescriptor /FontName /BAAAAA+LiberationMono >>',
  );

  final xrefOffset = buf.length;
  writeStr('xref\n0 ${offsets.length}\n');
  writeStr('0000000000 65535 f \n');
  for (int i = 1; i < offsets.length; i++) {
    writeStr('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
  }
  writeStr(
    'trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\n'
    'startxref\n$xrefOffset\n%%EOF\n',
  );
  return buf.takeBytes();
}

void main() {
  test('preserves word spaces for Type3 fonts with custom FontMatrix', () {
    final extracted = PdfTextImporter.extractTextFromBytes(
      _buildType3ChromiumPdf(),
    );
    final lines = extracted
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    expect(lines, ['HI MARK', 'HI MARK']);
  });

  test(
    'strips Page X of Y footers, keeps wrapped colon dialogue, splits TO BLACK, and parses two-column title pages',
    () {
      const raw = 'THE NIGHT SHIFT AT STATION NINE\n'
          'Written by\n'
          'Test Author Placeholder\n'
          'Based on the short story “Signal Lost”\n'
          '\n'
          'Draft: Blue Shooting Script    [Contact Name]\n'
          'Revision Date: Rev. 12/20/26 (Blue)    [Agency / Representation]\n'
          'Purpose: Import Stress Test    © 2026 [Copyright Holder]\n'
          '\n'
          'Page 1 of 2\n'
          '\f\n'
          'Rev. 12/20/26 (Blue Shooting Script)    2.\n'
          '1    EXT. STATION NINE PLATFORM -- NIGHT    1\n'
          'She reads page 2 of 3 reports before turning.\n'
          'us: SOMEONE BREATHING behind the machine.\n'
          'Dr. Smith: Don’t touch that breaker yet. The relay hasn’t cleared from the\n'
          'last storm.\n'
          'TITLE CARD: “PART ONE”\n'
          'SMASH CUT TO BLACK.\n'
          '\n'
          'FADE OUT.\n'
          'The Night Shift at Station Nine (Test Script)    Page 2 of 2\n';

      final doc = SmartTextImporter.importPlainText(
        id: 'type3-importer-regression',
        rawText: raw,
      );

      final tp = doc.titlePage;
      expect(tp.title, 'THE NIGHT SHIFT AT STATION NINE');
      expect(tp.credit, 'Written by');
      expect(tp.author, 'Test Author Placeholder');
      expect(tp.source, 'Based on the short story “Signal Lost”');
      expect(tp.draftDate, 'Blue Shooting Script');
      expect(tp.contact, '[Contact Name]\n[Agency / Representation]');
      expect(tp.copyright, '© 2026 [Copyright Holder]');
      expect(doc.activeRevisionKey, 'blue');
      expect(doc.revisionDate, '12/20/26');

      expect(doc.elements.where((e) => e.text.contains('Page 1 of 2')), isEmpty);
      expect(doc.elements.where((e) => e.text.contains('Page 2 of 2')), isEmpty);
      expect(
        doc.elements.any(
          (e) =>
              e.type.name == 'action' &&
              e.text.contains('page 2 of 3 reports'),
        ),
        isTrue,
      );
      expect(
        doc.elements.any(
          (e) => e.type.name == 'character' && e.text == 'US',
        ),
        isFalse,
      );
      expect(
        doc.elements.any(
          (e) => e.type.name == 'character' && e.text == 'DR. SMITH',
        ),
        isTrue,
      );
      expect(
        doc.elements.any(
          (e) =>
              e.type.name == 'dialogue' &&
              e.text ==
                  'Don’t touch that breaker yet. The relay hasn’t cleared from the last storm.',
        ),
        isTrue,
      );
      expect(
        doc.elements.any(
          (e) => e.type.name == 'action' && e.text == 'TITLE CARD: “PART ONE”',
        ),
        isTrue,
      );
      expect(
        doc.elements.any(
          (e) => e.type.name == 'transition' && e.text == 'SMASH CUT TO BLACK.',
        ),
        isTrue,
      );
      expect(
        doc.elements.any(
          (e) => e.type.name == 'transition' && e.text == 'FADE OUT.',
        ),
        isTrue,
      );
    },
  );
}
