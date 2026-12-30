import 'dart:convert';
import 'dart:io';

import 'package:eighthpage/codecs/fdx_codec.dart';
import 'package:eighthpage/codecs/pdf_text_importer.dart';
import 'package:eighthpage/codecs/smart_text_importer.dart';
import 'package:eighthpage/export/wga_pdf_exporter.dart';
import 'package:eighthpage/models/screenplay_document.dart';
import 'package:eighthpage/models/screenplay_element.dart';
import 'package:eighthpage/models/title_page_metadata.dart';
import 'package:eighthpage/pagination/wga_paginator.dart';
import 'package:eighthpage/services/autosave_service.dart';
import 'package:eighthpage/widgets/scene_navigator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('SceneNavigator scene extraction & block reordering', () {
    test('extracts scenes with page numbers and reorders full scene blocks', () {
      const elements = [
        ScreenplayElement(
          id: 'e0',
          type: ScreenplayElementType.transition,
          text: 'FADE IN:',
        ),
        ScreenplayElement(
          id: 'e1',
          type: ScreenplayElementType.sceneHeading,
          text: 'INT. LAB - NIGHT',
        ),
        ScreenplayElement(
          id: 'e2',
          type: ScreenplayElementType.action,
          text: 'Sparks fly off the workbench.',
        ),
        ScreenplayElement(
          id: 'e3',
          type: ScreenplayElementType.sceneHeading,
          text: 'EXT. ROOFTOP - DAWN',
        ),
        ScreenplayElement(
          id: 'e4',
          type: ScreenplayElementType.character,
          text: 'MAYA',
        ),
        ScreenplayElement(
          id: 'e5',
          type: ScreenplayElementType.dialogue,
          text: 'We are out of time.',
        ),
      ];

      final pagination = WgaPaginator.paginate(elements);
      final scenes = SceneNavigator.extractScenes(elements, pagination);
      expect(scenes.length, 2);
      expect(scenes[0].heading, 'INT. LAB - NIGHT');
      expect(scenes[0].elementCount, 2);
      expect(scenes[1].heading, 'EXT. ROOFTOP - DAWN');
      expect(scenes[1].elementCount, 3);

      // ReorderableListView.onReorderItem passes adjusted target index
      final reordered = SceneNavigator.reorderSceneBlock(elements, 1, 0);
      expect(reordered.map((e) => e.id).toList(), [
        'e0',
        'e3',
        'e4',
        'e5',
        'e1',
        'e2',
      ]);
    });
  });

  group('FdxCodec & SmartTextImporter codecs', () {
    test('round-trips ScreenplayDocument through Final Draft .fdx XML', () {
      const doc = ScreenplayDocument(
        id: 'doc_fdx',
        titlePage: TitlePageMetadata(
          title: 'SOLSTICE',
          author: 'Bravin Evans',
        ),
        elements: [
          ScreenplayElement(
            id: '1',
            type: ScreenplayElementType.sceneHeading,
            text: 'INT. BUNKER - NIGHT',
            sceneNumber: '1A',
          ),
          ScreenplayElement(
            id: '2',
            type: ScreenplayElementType.character,
            text: 'COLE',
          ),
          ScreenplayElement(
            id: '3',
            type: ScreenplayElementType.parenthetical,
            text: '(quietly)',
          ),
          ScreenplayElement(
            id: '4',
            type: ScreenplayElementType.dialogue,
            text: 'Seal the bulkhead.',
          ),
        ],
      );

      final xml = FdxCodec.encode(doc);
      expect(xml, contains('<FinalDraft'));
      expect(xml, contains('Type="Scene Heading" Number="1A"'));

      final decoded = FdxCodec.decode(id: 'doc_fdx_2', rawXml: xml);
      expect(decoded.titlePage.title, 'SOLSTICE');
      expect(decoded.elements.length, 4);
      expect(decoded.elements[0].type, ScreenplayElementType.sceneHeading);
      expect(decoded.elements[0].sceneNumber, '1A');
      expect(decoded.elements[2].type, ScreenplayElementType.parenthetical);
      expect(decoded.elements[3].text, 'Seal the bulkhead.');
    });

    test('smart plain text importer parses inline dialogue and scene headings', () {
      const raw = '''
fade in
int harbor terminal night
Rain hammers the steel roof.
ELENA: (breathless) Did you bring the drive?
''';
      final imported = SmartTextImporter.importPlainText(
        id: 'txt_1',
        rawText: raw,
        fallbackTitle: 'Harbor Run',
      );

      expect(imported.titlePage.title, 'Harbor Run');
      expect(imported.elements[0].type, ScreenplayElementType.transition);
      expect(imported.elements[0].text, 'FADE IN:');
      expect(imported.elements[1].type, ScreenplayElementType.sceneHeading);
      expect(imported.elements[1].text, 'INT. HARBOR TERMINAL - NIGHT');
      expect(imported.elements[2].type, ScreenplayElementType.action);
      expect(imported.elements[3].type, ScreenplayElementType.character);
      expect(imported.elements[3].text, 'ELENA');
      expect(imported.elements[4].type, ScreenplayElementType.parenthetical);
      expect(imported.elements[4].text, '(breathless)');
      expect(imported.elements[5].type, ScreenplayElementType.dialogue);
      expect(imported.elements[5].text, 'Did you bring the drive?');
    });
  });

  group('WgaPdfExporter', () {
    test('compiles valid US Letter PDF bytes with title page and scene numbers', () async {
      const doc = ScreenplayDocument(
        id: 'pdf_1',
        titlePage: TitlePageMetadata(
          title: 'THE NIGHT TRAIN',
          author: 'Bravin Evans',
          draftDate: 'December 2026',
        ),
        elements: [
          ScreenplayElement(
            id: '1',
            type: ScreenplayElementType.sceneHeading,
            text: 'EXT. NAIROBI STATION - NIGHT',
          ),
          ScreenplayElement(
            id: '2',
            type: ScreenplayElementType.action,
            text: 'Diesel fumes curl under amber platform lamps.',
          ),
        ],
      );

      final bytes = await WgaPdfExporter.buildPdfBytes(
        doc,
        options: const WgaPdfExportOptions(
          includeTitlePage: true,
          showSceneNumbers: true,
          watermarkText: 'CONFIDENTIAL',
        ),
      );

      expect(bytes.length, greaterThan(1000));
      final header = ascii.decode(bytes.sublist(0, 5));
      expect(header, '%PDF-');
    });
  });

  group('AutosaveService crash recovery', () {
    test('writes atomic snapshot, lists it, restores document, and clears it', () async {
      final tempDir = await Directory.systemTemp.createTemp('eighthpage_rec_');
      try {
        final service = AutosaveService(overrideDirectory: tempDir);
        const doc = ScreenplayDocument(
          id: 'crash_doc_1',
          filePath: '/tmp/recovery_test.fountain',
          titlePage: TitlePageMetadata(title: 'RECOVERY TEST'),
          elements: [
            ScreenplayElement(
              id: '1',
              type: ScreenplayElementType.sceneHeading,
              text: 'INT. STUDIO - DAY',
            ),
            ScreenplayElement(
              id: '2',
              type: ScreenplayElementType.action,
              text: 'Unsaved line written right before power loss.',
            ),
          ],
          isDirty: true,
        );

        await service.writeSnapshot(doc);
        final snapshots = await service.listRecoverableSnapshots();
        expect(snapshots.length, 1);
        expect(snapshots.first.docId, 'crash_doc_1');

        final restored = service.restoreDocument(snapshots.first);
        expect(restored.isDirty, isTrue);
        expect(restored.elements.last.text,
            'Unsaved line written right before power loss.');

        await service.clearSnapshot('crash_doc_1');
        expect(await service.listRecoverableSnapshots(), isEmpty);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });

  test('PdfTextImporter decodes FlateDecode & ToUnicode PDFs without pdftotext', () async {
    final doc = ScreenplayDocument(
      id: 'pdf-roundtrip',
      titlePage: const TitlePageMetadata(
        title: 'SANTA MANIAC',
        author: 'Bravin Evans Kiplagat',
      ),
      elements: const [
        ScreenplayElement(
          id: 's1',
          type: ScreenplayElementType.sceneHeading,
          text: 'EXT. NEW YORK CITY - NIGHT',
        ),
        ScreenplayElement(
          id: 's2',
          type: ScreenplayElementType.action,
          text: 'Snow falls across Fifth Avenue.',
        ),
        ScreenplayElement(
          id: 's3',
          type: ScreenplayElementType.character,
          text: 'THOMAS',
        ),
        ScreenplayElement(
          id: 's4',
          type: ScreenplayElementType.dialogue,
          text: 'We are not stopping.',
        ),
      ],
    );

    final pdfBytes = await WgaPdfExporter.buildPdfBytes(
      doc,
      options: const WgaPdfExportOptions(
        includeTitlePage: false,
        watermarkText: 'BRAVIN EVANS KIPLAGAT',
      ),
    );

    final extracted = PdfTextImporter.extractTextFromBytes(pdfBytes);
    expect(extracted, contains('EXT. NEW YORK CITY - NIGHT'));
    expect(extracted, contains('Snow falls across Fifth Avenue.'));
    expect(extracted, contains('THOMAS'));
    expect(extracted, contains('We are not stopping.'));
    expect(extracted, isNot(contains('BRAVIN EVANS KIPLAGAT')));
    expect(extracted, isNot(contains('FlateDecode')));
  });
}
