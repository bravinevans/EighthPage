import 'package:eighthpage/models/screenplay_document.dart';
import 'package:eighthpage/codecs/smart_text_importer.dart';
import 'package:eighthpage/models/screenplay_element.dart';
import 'package:eighthpage/pagination/wga_paginator.dart';
import 'package:eighthpage/parser/fountain_parser.dart';
import 'package:eighthpage/services/production_tools_service.dart';
import 'package:eighthpage/services/snapshot_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SnapshotService.diffSnapshot', () {
    final service = SnapshotService();

    test('reports unchanged when snapshot matches current document', () {
      const raw = 'INT. LAB - NIGHT\n\nRain hits the glass.\n';
      final current = FountainParser.parseDocument(
        id: 'd1',
        rawText: raw,
        filePath: null,
        lastModified: DateTime(2026, 12, 28),
      );
      final snap = DraftSnapshot(
        id: 'snap_1',
        label: 'Draft 1',
        createdAt: DateTime(2026, 12, 28),
        pageCount: 1,
        sceneCount: 1,
        fountainContent: raw,
      );

      final diff = service.diffSnapshot(snap, current, currentPageCount: 1);
      expect(diff.hasChanges, isFalse);
      expect(diff.addedCount, 0);
      expect(diff.removedCount, 0);
      expect(diff.modifiedCount, 0);
      expect(diff.pageDelta, 0);
      expect(diff.sceneDelta, 0);
    });

    test('detects modified, added, and removed blocks with deltas', () {
      const baseRaw =
          'INT. LAB - NIGHT\n\nOld line.\n\nKAI\nHello there.\n';
      const curRaw =
          'INT. LAB - NIGHT\n\nNew line.\n\nKAI\nHello there.\n\nEXT. STREET - DAWN\n\nQuiet fog.\n';
      final current = FountainParser.parseDocument(
        id: 'd1',
        rawText: curRaw,
        filePath: null,
        lastModified: DateTime(2026, 12, 28),
      );
      final snap = DraftSnapshot(
        id: 'snap_2',
        label: 'Before Act 1 Pass',
        createdAt: DateTime(2026, 12, 27),
        pageCount: 1,
        sceneCount: 1,
        fountainContent: baseRaw,
      );

      final diff = service.diffSnapshot(snap, current, currentPageCount: 2);
      expect(diff.hasChanges, isTrue);
      expect(diff.pageDelta, 1);
      expect(diff.sceneDelta, 1);
      expect(diff.modifiedCount, 1);
      expect(diff.addedCount, 2);
      expect(diff.removedCount, 0);

      final mod = diff.entries
          .firstWhere((e) => e.kind == SnapshotDiffKind.modified);
      expect(mod.beforeText, 'Old line.');
      expect(mod.afterText, 'New line.');
      expect(mod.typeLabel, 'ACTION');
    });

    test('handles large feature-length scripts quickly with Patience anchors', () {
      final baseBuf = StringBuffer();
      final curBuf = StringBuffer();
      for (var i = 1; i <= 1000; i++) {
        baseBuf.writeln('INT. ROOM $i - DAY');
        baseBuf.writeln();
        baseBuf.writeln('Beat action number $i.');
        baseBuf.writeln();
        baseBuf.writeln('MAYA');
        baseBuf.writeln('Line $i.');
        baseBuf.writeln();

        curBuf.writeln('INT. ROOM $i - DAY');
        curBuf.writeln();
        curBuf.writeln(
          i == 500 ? 'Rewritten beat action 500.' : 'Beat action number $i.',
        );
        curBuf.writeln();
        curBuf.writeln('MAYA');
        curBuf.writeln('Line $i.');
        curBuf.writeln();
      }
      final current = FountainParser.parseDocument(
        id: 'd_big',
        rawText: curBuf.toString(),
        filePath: null,
        lastModified: DateTime(2026, 12, 28),
      );
      final snap = DraftSnapshot(
        id: 'snap_big',
        label: 'Feature Lock',
        createdAt: DateTime(2026, 12, 28),
        pageCount: 100,
        sceneCount: 1000,
        fountainContent: baseBuf.toString(),
      );

      final diff = service.diffSnapshot(snap, current, currentPageCount: 100);
      expect(diff.modifiedCount, 1);
      expect(diff.addedCount, 0);
      expect(diff.removedCount, 0);
    });
  });

  group('ProductionToolsService CSV scene breakdown', () {
    test('formatEighths formats fractions and whole pages cleanly', () {
      expect(ProductionToolsService.formatEighths(0), '0/8');
      expect(ProductionToolsService.formatEighths(1), '1/8');
      expect(ProductionToolsService.formatEighths(3), '3/8');
      expect(ProductionToolsService.formatEighths(8), '1');
      expect(ProductionToolsService.formatEighths(10), '1 2/8');
    });

    test('parses scenes, cast, locked numbers, and escapes CSV cells', () {
      final raw = [
        'INT. "CLOCKWORK", BAY - NIGHT',
        '',
        'Kai drops the wrench.',
        '',
        'KAI (V.O.)',
        'Wait for it.',
        '',
        "MAYA (CONT'D)",
        'Now!',
        '',
        'EXT./INT. CAR - SUB-BASEMENT - DAY',
        '',
        'Silence.',
        '',
      ].join('\n');
      final doc = FountainParser.parseDocument(
        id: 'd_csv',
        rawText: raw,
        filePath: null,
        lastModified: DateTime(2026, 12, 28),
      );
      final numbered = doc.copyWith(
        elements: [
          for (var i = 0; i < doc.elements.length; i++)
            if (doc.elements[i].type == ScreenplayElementType.sceneHeading &&
                i == 0)
              doc.elements[i].copyWith(sceneNumber: '2A')
            else
              doc.elements[i],
        ],
      );
      final pagination = WgaPaginator.paginate(
        numbered.elements,
        lockedPageAnchors: numbered.lockedPageAnchors,
        paperSize: numbered.paperSize,
      );

      final scenes = ProductionToolsService.generateSceneBreakdowns(
        numbered.elements,
        pagination,
      );
      expect(scenes.length, 2);
      expect(scenes[0].sceneNumber, '2A');
      expect(scenes[0].intExt, 'INT.');
      expect(scenes[0].location, '"CLOCKWORK", BAY');
      expect(scenes[0].timeOfDay, 'NIGHT');
      expect(scenes[0].cast, ['KAI', 'MAYA']);
      expect(scenes[0].dialogueCues, 2);
      expect(scenes[0].dialogueWords, 4);
      expect(scenes[0].lengthEighths, greaterThanOrEqualTo(1));

      expect(scenes[1].sceneNumber, '2');
      expect(scenes[1].intExt, 'EXT./INT.');
      expect(scenes[1].location, 'CAR - SUB-BASEMENT');
      expect(scenes[1].timeOfDay, 'DAY');
      expect(scenes[1].cast, isEmpty);

      final csv = ProductionToolsService.formatBreakdownCsv(numbered, pagination);
      expect(csv, contains('\r\n'));
      final lines = csv.trimRight().split('\r\n');
      expect(lines.length, 3);
      expect(lines[0], startsWith('Scene,INT/EXT,Location,Time of Day,Start Page'));
      expect(lines[1], contains('"""CLOCKWORK"", BAY"'));
      expect(lines[1], contains('KAI; MAYA'));
    });

    test('empty script outputs only CSV header row', () {
      final doc = FountainParser.parseDocument(
        id: 'd_empty',
        rawText: 'Just a stray line.\n',
        filePath: null,
        lastModified: DateTime(2026, 12, 28),
      );
      final pagination = WgaPaginator.paginate(doc.elements);
      final csv = ProductionToolsService.formatBreakdownCsv(doc, pagination);
      final lines = csv.trimRight().split('\r\n');
      expect(lines.length, 1);
      expect(lines[0], startsWith('Scene,INT/EXT,'));
    });

    test('handles camera/time transitions and ignores colon action labels as cast', () {
      final raw = [
        'INT. CONTROL ROOM - NIGHT',
        '',
        'CASE STATUS: INACTIVE',
        'A red indicator blinks dead.',
        '',
        'DR. SMITH',
        'Nothing left.',
        '',
        '@RADIO: ONE',
        'Copy that.',
        '',
        '.NEW ANGLE - A CAR',
        '',
        'Snow blankets the hood.',
        '',
        '.A NEW ANGLE.',
        '',
        'The tires crunch.',
        '',
        '.HALF AN HOUR LATER',
        '',
        'Dawn breaks quietly.',
        '',
        '.NEW ANGLE - NIGHT',
        '',
        'Headlights flicker.',
        '',
        'INT. OFFICE - SUB-BASEMENT',
        '',
        'Empty desks.',
        '',
        'EST. SKYLINE - DUSK',
        '',
        'City lights hum.',
        '',
        '.THE HALLWAY',
        '',
        'Footsteps echo.',
        '',
      ].join('\n');

      final doc = FountainParser.parseDocument(
        id: 'd_santa_edges',
        rawText: raw,
        filePath: null,
        lastModified: DateTime(2026, 12, 30),
      );

      final caseStatus = doc.elements
          .firstWhere((e) => e.text.contains('CASE STATUS: INACTIVE'));
      expect(caseStatus.type, ScreenplayElementType.action);
      expect(
        doc.elements.where(
          (e) =>
              e.type == ScreenplayElementType.character &&
              e.text.contains('CASE STATUS'),
        ),
        isEmpty,
      );

      final pagination = WgaPaginator.paginate(doc.elements);
      final scenes = ProductionToolsService.generateSceneBreakdowns(
        doc.elements,
        pagination,
      );
      expect(scenes.length, 8);

      // Scene 1: colon action label excluded, real & @-forced cues kept
      expect(scenes[0].cast, ['DR. SMITH', 'RADIO: ONE']);
      expect(scenes[0].dialogueCues, 2);
      expect(scenes[0].dialogueWords, 4);

      // Non-standard shot headings keep Location/Time clean
      expect(scenes[1].intExt, isEmpty);
      expect(scenes[1].location, isEmpty);
      expect(scenes[1].timeOfDay, isEmpty);
      expect(scenes[1].heading, 'NEW ANGLE - A CAR');

      expect(scenes[2].intExt, isEmpty);
      expect(scenes[2].location, isEmpty);
      expect(scenes[2].timeOfDay, isEmpty);
      expect(scenes[2].heading, 'A NEW ANGLE.');

      // Time transition fills Time of Day, leaves Location empty
      expect(scenes[3].intExt, isEmpty);
      expect(scenes[3].location, isEmpty);
      expect(scenes[3].timeOfDay, 'HALF AN HOUR LATER');

      // Shot heading with valid time suffix populates Time of Day only
      expect(scenes[4].intExt, isEmpty);
      expect(scenes[4].location, isEmpty);
      expect(scenes[4].timeOfDay, 'NIGHT');

      // Dash followed by non-time sub-location stays in Location
      expect(scenes[5].intExt, 'INT.');
      expect(scenes[5].location, 'OFFICE - SUB-BASEMENT');
      expect(scenes[5].timeOfDay, isEmpty);

      // EST. prefix supported
      expect(scenes[6].intExt, 'EST.');
      expect(scenes[6].location, 'SKYLINE');
      expect(scenes[6].timeOfDay, 'DUSK');

      // Forced non-standard real location stays in Location
      expect(scenes[7].intExt, isEmpty);
      expect(scenes[7].location, 'THE HALLWAY');
      expect(scenes[7].timeOfDay, isEmpty);
    });

    test('computes eighths-of-a-page using active paperSize linesPerPage (A4 vs US Letter)', () {
      final raw = [
        'INT. ARCHIVE - DAY',
        for (var i = 1; i <= 26; i++) ...['', 'Beat $i.'],
        '',
      ].join('\n');
      final doc = FountainParser.parseDocument(
        id: 'd_a4_eighths',
        rawText: raw,
        filePath: null,
        lastModified: DateTime(2026, 12, 30),
      );

      final a4Pag = WgaPaginator.paginate(
        doc.elements,
        paperSize: ScreenplayPaperSize.a4,
      );
      final letterPag = WgaPaginator.paginate(
        doc.elements,
        paperSize: ScreenplayPaperSize.usLetter,
      );
      expect(a4Pag.linesPerPage, 58);
      expect(letterPag.linesPerPage, 55);

      final a4Scenes = ProductionToolsService.generateSceneBreakdowns(
        doc.elements,
        a4Pag,
      );
      final letterScenes = ProductionToolsService.generateSceneBreakdowns(
        doc.elements,
        letterPag,
      );

      // 52-54 lines rounds to 7/8 on A4 (58 lpp) vs 1 page (8/8) on US Letter (55 lpp)
      expect(
        a4Scenes[0].lengthEighths,
        ((a4Scenes[0].lineCount * 8) / 58).round(),
        reason: 'a4 lineCount=${a4Scenes[0].lineCount}',
      );
      expect(
        letterScenes[0].lengthEighths,
        ((letterScenes[0].lineCount * 8) / 55).round(),
        reason: 'letter lineCount=${letterScenes[0].lineCount}',
      );
      expect(a4Scenes[0].lengthEighths, 7, reason: 'a4 lineCount=${a4Scenes[0].lineCount}');
      expect(letterScenes[0].lengthEighths, 8, reason: 'letter lineCount=${letterScenes[0].lineCount}');
    });

    test('strips leading dashes after scene prefix and exports cast/location summary CSVs', () {
      final raw = [
        'INT. - 1970 DODGE CHARGER',
        '',
        'THOMAS',
        'Engine turns over.',
        '',
        'INT. STORE, BACK - NIGHT',
        '',
        'THOMAS',
        'Nobody here.',
        '',
        'THOMAS',
        'Check the door.',
        '',
        'KAI',
        'Clear.',
        '',
        'INT. STORE, BACK - NIGHT',
        '',
        'Quiet aisles.',
        '',
      ].join('\n');

      final doc = FountainParser.parseDocument(
        id: 'd_summary_csv',
        rawText: raw,
        filePath: null,
        lastModified: DateTime(2026, 12, 30),
      );
      final pagination = WgaPaginator.paginate(doc.elements);

      final scenes = ProductionToolsService.generateSceneBreakdowns(
        doc.elements,
        pagination,
      );
      expect(scenes[0].intExt, 'INT.');
      expect(scenes[0].location, '1970 DODGE CHARGER');
      expect(scenes[0].timeOfDay, isEmpty);

      final imported = SmartTextImporter.importPlainText(
        id: 'imp_dash_prefix',
        rawText: 'INT. - 1970 DODGE CHARGER\n\nSilence.\n',
      );
      expect(
        imported.elements
            .firstWhere((e) => e.type == ScreenplayElementType.sceneHeading)
            .text,
        'INT. 1970 DODGE CHARGER',
      );

      final castCsv = ProductionToolsService.formatCastSummaryCsv(
        doc,
        pagination,
      );
      final castLines = castCsv.trimRight().split('\r\n');
      expect(
        castLines[0],
        'Character,Scenes,Dialogue Cues,Dialogue Words,First Page',
      );
      expect(castLines[1], 'THOMAS,2,3,8,1');
      expect(castLines[2], 'KAI,1,1,1,1');

      final locCsv = ProductionToolsService.formatLocationSummaryCsv(
        doc,
        pagination,
      );
      final locLines = locCsv.trimRight().split('\r\n');
      expect(
        locLines[0],
        'Heading,INT/EXT,Location,Time of Day,Scene Count,First Page',
      );
      expect(
        locLines,
        contains('"INT. STORE, BACK - NIGHT",INT.,"STORE, BACK",NIGHT,2,1'),
      );
      expect(
        locLines,
        contains('INT. - 1970 DODGE CHARGER,INT.,1970 DODGE CHARGER,,1,1'),
      );
    });

    test('audits heading typos, stray dashes, empty scenes, and cast similarity without false alarms', () {
      final raw = [
        'INT. - 1970 CAR',
        '',
        'OFFICER 1',
        'Hold position.',
        '',
        'OFFICER 2',
        'Copy.',
        '',
        '.NEW ANDLE - INT. CAR',
        '',
        'SANTA MANIA',
        'Turn left.',
        '',
        'INT. STORE - EVENING',
        '',
        'SANTA',
        'Ho.',
        '',
        'TALIA',
        'Dad?',
        '',
        "TALIA'S DAD",
        'Right here.',
        '',
        'THOMAS',
        'Wait.',
        '',
        'THOAMS',
        'Okay.',
        '',
        'INT. OFFICE - DAY',
        '',
      ].join('\n');

      final doc = FountainParser.parseDocument(
        id: 'd_health_audit',
        rawText: raw,
        filePath: null,
        lastModified: DateTime(2026, 12, 30),
      );
      final pagination = WgaPaginator.paginate(doc.elements);
      final issues = ProductionToolsService.auditScriptHealth(
        doc.elements,
        pagination,
      );

      expect(
        issues.any(
          (i) =>
              i.kind == ScriptHealthKind.headingDash &&
              i.detail == 'INT. - 1970 CAR',
        ),
        isTrue,
      );
      expect(
        issues.any(
          (i) =>
              i.kind == ScriptHealthKind.headingTypo &&
              i.message.contains('ANDLE'),
        ),
        isTrue,
      );
      expect(
        issues.any(
          (i) =>
              i.kind == ScriptHealthKind.emptyScene &&
              i.detail == 'INT. OFFICE - DAY',
        ),
        isTrue,
      );
      expect(
        issues.any(
          (i) =>
              i.kind == ScriptHealthKind.castSimilarity &&
              i.message.contains('SANTA') &&
              i.message.contains('SANTA MANIA'),
        ),
        isTrue,
      );
      expect(
        issues.any(
          (i) =>
              i.kind == ScriptHealthKind.castSimilarity &&
              i.message.contains('THOMAS') &&
              i.message.contains('THOAMS'),
        ),
        isTrue,
      );
      // False-positive guards: numbered extras & possessives stay quiet
      expect(
        issues.any((i) => i.message.contains('OFFICER 1')),
        isFalse,
      );
      expect(
        issues.any((i) => i.message.contains("TALIA'S DAD")),
        isFalse,
      );

      final cleanDoc = FountainParser.parseDocument(
        id: 'd_health_clean',
        rawText: 'EXT. ANGEL ALLEY - NIGHT\n\nRain falls.\n',
        filePath: null,
        lastModified: DateTime(2026, 12, 30),
      );
      expect(
        ProductionToolsService.auditScriptHealth(
          cleanDoc.elements,
          WgaPaginator.paginate(cleanDoc.elements),
        ),
        isEmpty,
      );
    });
  });
}
