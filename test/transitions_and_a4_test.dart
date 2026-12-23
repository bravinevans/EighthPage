import 'dart:convert';

import 'package:eighthpage/codecs/fdx_codec.dart';
import 'package:eighthpage/codecs/smart_text_importer.dart';
import 'package:eighthpage/export/wga_pdf_exporter.dart';
import 'package:eighthpage/models/screenplay_document.dart';
import 'package:eighthpage/models/screenplay_element.dart';
import 'package:eighthpage/pagination/wga_paginator.dart';
import 'package:eighthpage/parser/fountain_parser.dart';
import 'package:eighthpage/parser/fountain_serializer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Transition parsing, serialization, import, and width parity', () {
    const cases = <String>[
      'FADE IN:',
      'FADE OUT.',
      'FADE OUT:',
      'FADE TO BLACK.',
      'CUT TO:',
      'CUT TO BLACK.',
      'SMASH CUT TO BLACK.',
      'TO BLACK.',
      'TO WHITE.',
      'HARD-CUT TO:',
      'DISSOLVE TO WHITE.',
    ];

    test('FountainParser recognizes transitions without falling back to character', () {
      for (final line in cases) {
        final res = FountainParser.parse(line);
        expect(res.elements.length, 1, reason: 'Failed count for "$line"');
        expect(
          res.elements.first.type,
          ScreenplayElementType.transition,
          reason: 'Misclassified "$line" as ${res.elements.first.type}',
        );
      }
    });

    test('FountainSerializer writes canonical transitions without redundant "> "', () {
      for (final line in cases) {
        final doc = ScreenplayDocument(
          id: 't_ser',
          elements: [
            ScreenplayElement(
              id: 'el_0',
              type: ScreenplayElementType.transition,
              text: line,
            ),
          ],
        );
        final out = FountainSerializer.serialize(doc).trim();
        expect(out, line, reason: 'Unexpected Fountain output for "$line"');
      }
    });

    test('SmartTextImporter recognizes standalone TO BLACK / TO WHITE and FADE OUT:', () {
      final doc = SmartTextImporter.importPlainText(
        id: 't_imp',
        rawText: [
          'FADE IN:',
          '',
          'INT. STATION - NIGHT',
          '',
          'Rain hammers the glass.',
          '',
          'SMASH CUT TO BLACK.',
          '',
          'TO WHITE',
          '',
          'HARD-CUT TO:',
          '',
          'FADE OUT:',
        ].join('\n'),
      );
      final transitions = doc.elements
          .where((e) => e.type == ScreenplayElementType.transition)
          .map((e) => e.text)
          .toList();
      expect(transitions, [
        'FADE IN:',
        'SMASH CUT TO BLACK.',
        'TO WHITE.',
        'HARD-CUT TO:',
        'FADE OUT.',
      ]);
    });

    test('WgaPaginator matches 5.0 in / 25-char right-aligned transition width', () {
      final pag = WgaPaginator.paginate([
        const ScreenplayElement(
          id: 't_1',
          type: ScreenplayElementType.transition,
          text: 'SMASH CUT TO BLACK.',
        ),
      ]);
      expect(pag.pages.first.lines.length, 1);
      final line = pag.pages.first.lines.first;
      expect(line.leftMarginIn, 5.0);
      expect(line.rightMarginIn, 1.0);
      expect(line.align, PaginatedLineAlign.right);
      expect(line.text, 'SMASH CUT TO BLACK.');
    });
  });

  group('A4 paper size support', () {
    test('WgaPaginator uses 55 lines/page on US Letter and 58 on A4 with same content width', () {
      final elements = [
        for (int i = 0; i < 60; i++)
          ScreenplayElement(
            id: 'a_$i',
            type: ScreenplayElementType.action,
            text: 'Line $i.',
          ),
      ];

      final letter = WgaPaginator.paginate(
        elements,
        paperSize: ScreenplayPaperSize.usLetter,
      );
      final a4 = WgaPaginator.paginate(
        elements,
        paperSize: ScreenplayPaperSize.a4,
      );

      expect(letter.pages.first.lines.length, 55);
      // Alternating single-line action + blank lines fit 29 blocks + 28 blanks = 57 rows on A4
      expect(a4.pages.first.lines.length, 57);

      // Continuous block fills full native capacity: 55 (Letter) vs 58 (A4)
      final continuous = [
        ScreenplayElement(
          id: 'cont_0',
          type: ScreenplayElementType.action,
          text: [for (int i = 0; i < 60; i++) 'Continuous line $i.'].join('\n'),
        ),
      ];
      expect(
        WgaPaginator.paginate(continuous, paperSize: ScreenplayPaperSize.usLetter)
            .pages
            .first
            .lines
            .length,
        55,
      );
      expect(
        WgaPaginator.paginate(continuous, paperSize: ScreenplayPaperSize.a4)
            .pages
            .first
            .lines
            .length,
        58,
      );

      final letterLine = letter.pages.first.lines.first;
      final a4Line = a4.pages.first.lines.first;
      final letterWidthIn = 8.5 - letterLine.leftMarginIn - letterLine.rightMarginIn;
      final a4WidthIn = (595.28 / 72.0) - a4Line.leftMarginIn - a4Line.rightMarginIn;
      expect(letterWidthIn, closeTo(6.0, 0.01));
      expect(a4WidthIn, closeTo(6.0, 0.01));
    });

    test('Dual dialogue preserves 2.9 in columns on A4', () {
      const els = [
        ScreenplayElement(id: 'c1', type: ScreenplayElementType.character, text: 'ALICE'),
        ScreenplayElement(id: 'd1', type: ScreenplayElementType.dialogue, text: 'One two three four.'),
        ScreenplayElement(
          id: 'c2',
          type: ScreenplayElementType.character,
          text: 'BOB',
          isDualDialogue: true,
        ),
        ScreenplayElement(id: 'd2', type: ScreenplayElementType.dialogue, text: 'Five six seven eight.'),
      ];
      final a4 = WgaPaginator.paginate(els, paperSize: ScreenplayPaperSize.a4);
      final row = a4.pages.first.lines.first;
      final right = row.dualRightLine!;
      final a4PageIn = 595.28 / 72.0;
      expect(a4PageIn - row.leftMarginIn - row.rightMarginIn, closeTo(2.9, 0.01));
      expect(a4PageIn - right.leftMarginIn - right.rightMarginIn, closeTo(2.9, 0.01));
    });

    test('FdxCodec round-trips A4 PageSize and imports external Final Draft A4 XML', () {
      final doc = ScreenplayDocument(
        id: 'fdx_a4',
        paperSize: ScreenplayPaperSize.a4,
        elements: const [
          ScreenplayElement(id: 'el_0', type: ScreenplayElementType.transition, text: 'FADE IN:'),
        ],
      );
      final xml = FdxCodec.encode(doc);
      expect(xml, contains('<PageSize Height="11.69" Width="8.27"/>'));
      final roundTripped = FdxCodec.decode(id: 'fdx_a4_2', rawXml: xml);
      expect(roundTripped.paperSize, ScreenplayPaperSize.a4);

      const externalA4 = '''<?xml version="1.0" encoding="UTF-8" standalone="no" ?>
<FinalDraft DocumentType="Script" Template="No" Version="5">
  <Content>
    <Paragraph Type="Transition"><Text>FADE IN:</Text></Paragraph>
  </Content>
  <PageLayout>
    <PageSize Height="11.69" Width="8.27"/>
  </PageLayout>
</FinalDraft>''';
      final imported = FdxCodec.decode(id: 'ext_a4', rawXml: externalA4);
      expect(imported.paperSize, ScreenplayPaperSize.a4);
    });

    test('WgaPdfExporter outputs US Letter (612x792) and A4 (595.28x841.89) MediaBox', () async {
      final base = ScreenplayDocument.blank(id: 'pdf_sz', title: 'PAPER TEST');
      final letterBytes = await WgaPdfExporter.buildPdfBytes(base);
      final a4Bytes = await WgaPdfExporter.buildPdfBytes(
        base.copyWith(paperSize: ScreenplayPaperSize.a4),
      );
      final letterAscii = latin1.decode(letterBytes, allowInvalid: true);
      final a4Ascii = latin1.decode(a4Bytes, allowInvalid: true);
      expect(letterAscii, matches(RegExp(r'/MediaBox\s*\[0 0 612 792\]')));
      expect(a4Ascii, matches(RegExp(r'/MediaBox\s*\[0 0 595\.2\d* 841\.8\d*\]')));
      expect(a4Ascii, contains('/BaseFont/CourierPrime-Regular'));
    });
  });
}
