import 'package:flutter_test/flutter_test.dart';
import 'package:eighthpage/codecs/smart_text_importer.dart';
import 'package:eighthpage/models/screenplay_element.dart';

void main() {
  group('SmartTextImporter revision recovery', () {
    test('recovers 2nd Pink header, date, scene number asterisk, and partial line mark', () {
      const raw = '''THE MIDNIGHT COURIER
Written by
Bravin Evans
2nd Pink Rev. (12/17/26)
\f
2ND PINK REV. (12/17/26)   2.

12A INT. BUNKER - NIGHT        12A *

Rain hammers the corrugated steel roof outside the station.
Headlights sweep across the cracked tarmac near the gate.   *
''';

      final doc = SmartTextImporter.importPlainText(
        id: 'imp_1',
        rawText: raw,
        fallbackTitle: 'Fallback',
      );

      expect(doc.activeRevisionKey, 'secondPink');
      expect(doc.revisionDate, '12/17/26');
      expect(doc.titlePage.title, 'THE MIDNIGHT COURIER');
      expect(
        doc.elements.any((e) => e.text.toUpperCase().contains('PINK REV')),
        isFalse,
      );

      final heading = doc.elements.firstWhere(
        (e) => e.type == ScreenplayElementType.sceneHeading,
      );
      expect(heading.sceneNumber, '12A');
      expect(heading.text, 'INT. BUNKER - NIGHT');
      expect(heading.revisionColorKey, 'secondPink');
      expect(heading.revisedLines, {0});

      final action = doc.elements.firstWhere(
        (e) => e.type == ScreenplayElementType.action,
      );
      expect(action.text, isNot(contains('*')));
      expect(action.revisionColorKey, 'secondPink');
      expect(action.revisedLines.contains(0), isFalse);
      expect(action.revisedLines.contains(1), isTrue);
    });

    test('backfills page-1 asterisk elements from first running header', () {
      const raw = '''INT. ALLEY - NIGHT

A shutter slams overhead.   *

YELLOW REV. (12/18/26)   2.

Footsteps fade down the stairs.
''';

      final doc = SmartTextImporter.importPlainText(
        id: 'imp_2',
        rawText: raw,
      );

      expect(doc.activeRevisionKey, 'yellow');
      expect(doc.revisionDate, '12/18/26');
      expect(doc.elements[1].revisionColorKey, 'yellow');
      expect(doc.elements[1].revisedLines, {0});
      expect(doc.elements[2].hasRevisions, isFalse);
    });

    test('tracks per-page revision color changes across running headers', () {
      const raw = '''INT. GARAGE - NIGHT

BLUE REV. (12/10/26)   2.

KIP: Keep the engine running.   *

PINK REV. (12/17/26)   3.

AMINA: Watch the exit.   *
''';

      final doc = SmartTextImporter.importPlainText(
        id: 'imp_3',
        rawText: raw,
      );

      expect(doc.activeRevisionKey, 'pink');
      expect(doc.revisionDate, '12/17/26');
      final dialogues = doc.elements
          .where((e) => e.type == ScreenplayElementType.dialogue)
          .toList();
      expect(dialogues.length, 2);
      expect(dialogues[0].revisionColorKey, 'blue');
      expect(dialogues[1].revisionColorKey, 'pink');
    });

    test('leaves plain unrevised scripts white with no revision marks', () {
      const raw = '''fade in
int lobby night
Guards stand by the turnstiles.
''';

      final doc = SmartTextImporter.importPlainText(
        id: 'imp_4',
        rawText: raw,
      );

      expect(doc.activeRevisionKey, 'white');
      expect(doc.revisionDate, '');
      expect(doc.elements.any((e) => e.hasRevisions), isFalse);
    });
  });
}
