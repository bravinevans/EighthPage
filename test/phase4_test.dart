import 'dart:io';

import 'package:eighthpage/models/screenplay_document.dart';
import 'package:eighthpage/models/screenplay_element.dart';
import 'package:eighthpage/models/title_page_metadata.dart';
import 'package:eighthpage/pagination/wga_paginator.dart';
import 'package:eighthpage/services/production_tools_service.dart';
import 'package:eighthpage/services/snapshot_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ProductionToolsService Find & Replace', () {
    const sample = [
      ScreenplayElement(
        id: '1',
        type: ScreenplayElementType.sceneHeading,
        text: 'INT. BUNKER - NIGHT',
      ),
      ScreenplayElement(
        id: '2',
        type: ScreenplayElementType.action,
        text: 'Kai checks the radar. kai spots a signal.',
      ),
      ScreenplayElement(
        id: '3',
        type: ScreenplayElementType.character,
        text: 'KAI',
      ),
    ];

    test('finds case-insensitive and case-sensitive matches accurately', () {
      final insensitive = ProductionToolsService.findMatches(sample, 'kai');
      expect(insensitive.length, 3);
      expect(insensitive[0].elementId, '2');
      expect(insensitive[0].startOffset, 0);
      expect(insensitive[1].startOffset, 22);
      expect(insensitive[2].elementId, '3');

      final sensitive = ProductionToolsService.findMatches(
        sample,
        'Kai',
        matchCase: true,
      );
      expect(sensitive.length, 1);
      expect(sensitive.first.startOffset, 0);
    });

    test('replaces single match and replaces all across elements', () {
      final matches = ProductionToolsService.findMatches(
        sample,
        'Kai',
        matchCase: true,
      );
      final singleReplaced = ProductionToolsService.replaceSingle(
        sample,
        matches.first,
        'Sora',
      );
      expect(
        singleReplaced[1].text,
        'Sora checks the radar. kai spots a signal.',
      );

      final allReplaced = ProductionToolsService.replaceAll(
        sample,
        'kai',
        'SORA',
        matchCase: false,
      );
      expect(allReplaced[1].text, 'SORA checks the radar. SORA spots a signal.');
      expect(allReplaced[2].text, 'SORA');
    });
  });

  group('ProductionToolsService WGA Shooting Script Scene Locking', () {
    test('locks initial scenes 1, 2 and assigns 1A, 1B to inserted scenes without shifting 2', () {
      const initial = [
        ScreenplayElement(
          id: 's1',
          type: ScreenplayElementType.sceneHeading,
          text: 'INT. HANGAR - DAY',
        ),
        ScreenplayElement(
          id: 'a1',
          type: ScreenplayElementType.action,
          text: 'Engines spool up.',
        ),
        ScreenplayElement(
          id: 's2',
          type: ScreenplayElementType.sceneHeading,
          text: 'EXT. RUNWAY - DAY',
        ),
      ];

      expect(ProductionToolsService.areScenesLocked(initial), isFalse);
      final locked = ProductionToolsService.lockSceneNumbers(initial);
      expect(ProductionToolsService.areScenesLocked(locked), isTrue);
      expect(locked[0].sceneNumber, '1');
      expect(locked[2].sceneNumber, '2');

      // Insert two new scenes between Scene 1 and Scene 2
      final withInserts = [
        locked[0],
        locked[1],
        const ScreenplayElement(
          id: 's1a',
          type: ScreenplayElementType.sceneHeading,
          text: 'INT. COCKPIT - DAY',
        ),
        const ScreenplayElement(
          id: 's1b',
          type: ScreenplayElementType.sceneHeading,
          text: 'INT. CONTROL TOWER - DAY',
        ),
        locked[2],
      ];

      final relocked = ProductionToolsService.lockSceneNumbers(withInserts);
      expect(relocked[0].sceneNumber, '1');
      expect(relocked[2].sceneNumber, '1A');
      expect(relocked[3].sceneNumber, '1B');
      expect(relocked[4].sceneNumber, '2');

      final unlocked = ProductionToolsService.unlockSceneNumbers(relocked);
      expect(ProductionToolsService.areScenesLocked(unlocked), isFalse);
      expect(unlocked.every((e) => e.sceneNumber == null), isTrue);
    });
  });

  group('ProductionToolsService Cast & Location Breakdown', () {
    test('counts speaking cues, dialogue words, and unique locations', () {
      const doc = ScreenplayDocument(
        id: 'bd_1',
        titlePage: TitlePageMetadata(title: 'ORBITAL'),
        elements: [
          ScreenplayElement(
            id: '1',
            type: ScreenplayElementType.sceneHeading,
            text: 'INT. AIRLOCK - NIGHT',
          ),
          ScreenplayElement(
            id: '2',
            type: ScreenplayElementType.character,
            text: 'MAYA (V.O.)',
          ),
          ScreenplayElement(
            id: '3',
            type: ScreenplayElementType.dialogue,
            text: 'Pressure holding steady.',
          ),
          ScreenplayElement(
            id: '4',
            type: ScreenplayElementType.sceneHeading,
            text: 'INT. AIRLOCK - NIGHT',
          ),
          ScreenplayElement(
            id: '5',
            type: ScreenplayElementType.character,
            text: 'MAYA',
          ),
          ScreenplayElement(
            id: '6',
            type: ScreenplayElementType.parenthetical,
            text: '(into mic)',
          ),
          ScreenplayElement(
            id: '7',
            type: ScreenplayElementType.dialogue,
            text: 'Open outer hatch.',
          ),
        ],
      );

      final pagination = WgaPaginator.paginate(doc.elements);
      final report = ProductionToolsService.generateBreakdown(
        doc.elements,
        pagination,
      );

      expect(report.characters.length, 1);
      expect(report.characters.first.name, 'MAYA');
      expect(report.characters.first.cueCount, 2);
      expect(report.characters.first.wordCount, 6);

      expect(report.locations.length, 1);
      expect(report.locations.first.location, 'INT. AIRLOCK - NIGHT');
      expect(report.locations.first.sceneCount, 2);

      final textReport = ProductionToolsService.formatBreakdownText(
        doc,
        pagination,
      );
      expect(textReport, contains('ORBITAL — PRODUCTION BREAKDOWN'));
      expect(textReport, contains('MAYA'));
      expect(textReport, contains('INT. AIRLOCK - NIGHT'));
    });
  });

  group('SnapshotService manual draft checkpoints', () {
    test('creates, lists, restores, and deletes checkpoints', () async {
      final tempDir = await Directory.systemTemp.createTemp('eighthpage_snap_');
      try {
        final service = SnapshotService(overrideDirectory: tempDir);
        const doc = ScreenplayDocument(
          id: 'snap_doc_1',
          filePath: '/tmp/orbital.fountain',
          titlePage: TitlePageMetadata(title: 'ORBITAL'),
          elements: [
            ScreenplayElement(
              id: '1',
              type: ScreenplayElementType.sceneHeading,
              text: 'INT. AIRLOCK - NIGHT',
            ),
            ScreenplayElement(
              id: '2',
              type: ScreenplayElementType.action,
              text: 'Original draft line.',
            ),
          ],
        );

        final created = await service.createSnapshot(
          doc,
          label: 'Before Act 2 Rewrite',
        );
        expect(created.label, 'Before Act 2 Rewrite');
        expect(created.sceneCount, 1);

        final listed = await service.listSnapshots(doc);
        expect(listed.length, 1);
        expect(listed.first.id, created.id);

        final modifiedDoc = doc.copyWith(
          elements: const [
            ScreenplayElement(
              id: '1',
              type: ScreenplayElementType.sceneHeading,
              text: 'INT. AIRLOCK - NIGHT',
            ),
            ScreenplayElement(
              id: '2',
              type: ScreenplayElementType.action,
              text: 'Rewritten line.',
            ),
          ],
        );

        final restored = service.restoreSnapshot(listed.first, modifiedDoc);
        expect(restored.isDirty, isTrue);
        expect(restored.elements.last.text, 'Original draft line.');

        await service.deleteSnapshot(doc, created.id);
        expect(await service.listSnapshots(doc), isEmpty);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
