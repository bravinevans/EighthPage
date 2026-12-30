import 'dart:io';
import 'package:eighthpage/codecs/fdx_codec.dart';
import 'package:eighthpage/services/autosave_service.dart';
import 'package:eighthpage/models/screenplay_editor_controller.dart';
import 'package:eighthpage/export/wga_pdf_exporter.dart';
import 'package:eighthpage/models/screenplay_document.dart';
import 'package:eighthpage/models/screenplay_element.dart';
import 'package:eighthpage/models/title_page_metadata.dart';
import 'package:eighthpage/pagination/wga_paginator.dart';
import 'package:eighthpage/services/production_tools_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('WgaRevisionColor covers full 15-color Hollywood cycle', () {
    expect(WgaRevisionColor.values.length, 15);
    expect(WgaRevisionColor.blue.headerTag, 'BLUE REV.');
    expect(
      WgaRevisionColor.fromStorageKey('secondGoldenrod').headerTag,
      '2ND GOLDENROD REV.',
    );
  });

  test('Editing in colored draft marks blocks revised and clears cleanly', () {
    final ctrl = ScreenplayEditorController(
      elements: [
        ScreenplayElement(
          id: 'e1',
          type: ScreenplayElementType.sceneHeading,
          text: 'INT. LAB - NIGHT',
        ),
        ScreenplayElement(
          id: 'e2',
          type: ScreenplayElementType.action,
          text: 'A server rack hums.',
        ),
      ],
      activeRevisionKey: 'blue',
    );

    ctrl.onTextChanged(1, 'A server rack hums in the dark.');
    expect(ctrl.elements[1].hasRevisions, isTrue);
    expect(ctrl.elements[1].revisionColorKey, 'blue');

    ctrl.clearAllRevisions();
    expect(ctrl.elements[1].hasRevisions, isFalse);
  });

  test('Locked pages generate 1A/1B A-pages without shifting page 2', () {
    final initialElements = <ScreenplayElement>[
      ScreenplayElement(
        id: 's1',
        type: ScreenplayElementType.sceneHeading,
        text: 'INT. BUNKER - NIGHT',
      ),
      for (int i = 0; i < 26; i++)
        ScreenplayElement(
          id: 'a_$i',
          type: ScreenplayElementType.action,
          text: 'Guard patrols corridor section $i with a flashlight.',
        ),
      ScreenplayElement(
        id: 's2',
        type: ScreenplayElementType.sceneHeading,
        text: 'EXT. ROOFTOP - DAWN',
      ),
      ScreenplayElement(
        id: 'a_end',
        type: ScreenplayElementType.action,
        text: 'Rain stops over the skyline.',
      ),
    ];

    final basePag = WgaPaginator.paginate(initialElements);
    expect(basePag.totalPages, 2);
    final anchors = ProductionToolsService.buildLockedPageAnchors(basePag);
    expect(anchors['s2'], '2');

    final expandedElements = <ScreenplayElement>[
      ...initialElements.sublist(0, 20),
      for (int j = 0; j < 10; j++)
        ScreenplayElement(
          id: 'rev_$j',
          type: ScreenplayElementType.action,
          text: 'Inserted blue revision beat $j.',
          revisionColorKey: 'blue',
          revisedLines: {0},
        ),
      ...initialElements.sublist(20),
    ];

    final lockedPag = WgaPaginator.paginate(
      expandedElements,
      lockedPageAnchors: anchors,
    );
    expect(lockedPag.pages.map((p) => p.pageLabel).toList(), ['1', '1A', '2']);
  });

  test('Side-by-side dual dialogue & collated revision PDF export', () async {
    final doc = ScreenplayDocument(
      id: 'doc_rev',
      titlePage: const TitlePageMetadata(
        title: 'THE MIDNIGHT COURIER',
        author: 'Bravin Evans',
      ),
      activeRevisionKey: 'pink',
      revisionDate: '12/15/26',
      elements: [
        ScreenplayElement(
          id: '1',
          type: ScreenplayElementType.sceneHeading,
          text: 'INT. DISPATCH - NIGHT',
        ),
        ScreenplayElement(
          id: '2',
          type: ScreenplayElementType.character,
          text: 'MAYA',
        ),
        ScreenplayElement(
          id: '3',
          type: ScreenplayElementType.dialogue,
          text: 'Cut the uplink now.',
          revisionColorKey: 'pink',
          revisedLines: {0},
        ),
        ScreenplayElement(
          id: '4',
          type: ScreenplayElementType.character,
          text: 'COLE',
          isDualDialogue: true,
        ),
        ScreenplayElement(
          id: '5',
          type: ScreenplayElementType.dialogue,
          text: 'Already rerouting.',
        ),
      ],
    );

    final pag = WgaPaginator.paginate(doc.elements);
    final dualLine = pag.pages.first.lines.firstWhere(
      (l) => l.dualRightLine != null,
    );
    expect(dualLine.text, 'MAYA');
    expect(dualLine.dualRightLine!.text, 'COLE');

    final pdfBytes = await WgaPdfExporter.buildPdfBytes(
      doc,
      options: const WgaPdfExportOptions(
        onlyRevisedPages: true,
        tintRevisionPages: true,
      ),
    );
    expect(pdfBytes.length, greaterThan(1000));
  });

  test('FdxCodec round-trips side-by-side dual dialogue cleanly', () {
    final doc = ScreenplayDocument(
      id: 'fdx_dual',
      elements: const [
        ScreenplayElement(
          id: '1',
          type: ScreenplayElementType.sceneHeading,
          text: 'INT. CONTROL ROOM - NIGHT',
        ),
        ScreenplayElement(
          id: '2',
          type: ScreenplayElementType.character,
          text: 'MAYA',
        ),
        ScreenplayElement(
          id: '3',
          type: ScreenplayElementType.dialogue,
          text: 'Hold the line.',
        ),
        ScreenplayElement(
          id: '4',
          type: ScreenplayElementType.character,
          text: 'COLE',
          isDualDialogue: true,
        ),
        ScreenplayElement(
          id: '5',
          type: ScreenplayElementType.dialogue,
          text: 'I am holding!',
        ),
      ],
    );

    final xml = FdxCodec.encode(doc);
    expect(xml.contains('<DualDialogue>'), isTrue);
    final decoded = FdxCodec.decode(id: 'reloaded', rawXml: xml);
    final maya = decoded.elements.firstWhere((e) => e.text == 'MAYA');
    final cole = decoded.elements.firstWhere((e) => e.text == 'COLE');
    expect(maya.isDualDialogue, isFalse);
    expect(cole.isDualDialogue, isTrue);
  });

  test('Smart toggleDualDialogue pairs speakers from first or second character', () {
    final ctrl = ScreenplayEditorController(
      elements: const [
        ScreenplayElement(
          id: '1',
          type: ScreenplayElementType.character,
          text: 'MAYA',
        ),
        ScreenplayElement(
          id: '2',
          type: ScreenplayElementType.dialogue,
          text: 'Go left.',
        ),
        ScreenplayElement(
          id: '3',
          type: ScreenplayElementType.character,
          text: 'COLE',
        ),
        ScreenplayElement(
          id: '4',
          type: ScreenplayElementType.dialogue,
          text: 'Going right.',
        ),
      ],
    );

    ctrl.toggleDualDialogue(0);
    expect(ctrl.elements[0].isDualDialogue, isFalse);
    expect(ctrl.elements[2].isDualDialogue, isTrue);

    ctrl.toggleDualDialogue(2);
    expect(ctrl.elements[2].isDualDialogue, isFalse);
  });

  test('AutosaveService preserves locked A-pages and revision marks across re-parsed IDs', () async {
    final tmpDir = await Directory.systemTemp.createTemp('ep_audit_');
    try {
      final autosave = AutosaveService(overrideDirectory: tmpDir);
      const doc = ScreenplayDocument(
        id: 'audit_doc',
        activeRevisionKey: 'blue',
        revisionDate: '12/15/26',
        lockedPageAnchors: {'custom_shifted_id': '2'},
        elements: [
          ScreenplayElement(
            id: 'el_0',
            type: ScreenplayElementType.sceneHeading,
            text: 'INT. BUNKER - NIGHT',
          ),
          ScreenplayElement(
            id: 'custom_shifted_id',
            type: ScreenplayElementType.action,
            text: 'Revised action line.',
            revisionColorKey: 'blue',
            revisedLines: {0},
          ),
        ],
      );

      await autosave.writeSnapshot(doc);
      final snaps = await autosave.listRecoverableSnapshots();
      expect(snaps.length, 1);
      final restored = autosave.restoreDocument(snaps.first);
      expect(restored.activeRevisionKey, 'blue');
      expect(restored.revisionDate, '12/15/26');
      expect(restored.lockedPageAnchors[restored.elements[1].id], '2');
      expect(restored.elements[1].hasRevisions, isTrue);
    } finally {
      await tmpDir.delete(recursive: true);
    }
  });
}
