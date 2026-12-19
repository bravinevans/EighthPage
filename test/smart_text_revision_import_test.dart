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

    test('bounds title page at form feed when page 2 opens without INT/EXT', () {
      const raw = '''                                       Rev. 12/17/20 (B lue)

                                    THE BATMAN

                                       by

                         Matt Reeves & Peter Craig
\f
1   BLACK SCREEN                                                       1

    The quiet hum of CITY TRAFFIC and DISTANT SIRENS.

2   AN OUT OF FOCUS BINOCULAR POV - DUSK                               2

    We focus on the facade.
       02/09/20 (White February Shooting Script)            2.
    Wind rattles the glass.
''';

      final doc = SmartTextImporter.importPlainText(
        id: 'imp_batman_style',
        rawText: raw,
        fallbackTitle: 'the-batman-2022',
      );

      expect(doc.titlePage.title, 'THE BATMAN');
      expect(doc.titlePage.author, 'Matt Reeves & Peter Craig');
      expect(doc.activeRevisionKey, 'blue');
      expect(doc.revisionDate, '12/17/20');
      expect(
        doc.elements.any((e) => e.text.contains('THE BATMAN')),
        isFalse,
      );
      expect(
        doc.elements.any((e) => e.text.contains('Matt Reeves')),
        isFalse,
      );
      expect(
        doc.elements.any((e) => e.text.contains('Shooting Script')),
        isFalse,
      );
      expect(doc.elements.first.text, contains('BLACK SCREEN'));
    });

    test('strips mid-block headers with trailing page numbers inside action and dialogue', () {
      const raw = '''INT. OFFICE - NIGHT

    Rain taps against the tall corner window
       12/17/20 (Blue Shooting Script)            2.
    while a phone rings down the hall.   *

                            ALICE
              Hold on a second,
       PINK REV. (12/18/26)            3.
              let me grab the file.   *

              Still there?
''';

      final doc = SmartTextImporter.importPlainText(
        id: 'imp_midblock',
        rawText: raw,
      );

      expect(doc.activeRevisionKey, 'pink');
      expect(doc.revisionDate, '12/18/26');
      expect(
        doc.elements.any((e) => e.text.contains('Shooting Script')),
        isFalse,
      );
      expect(
        doc.elements.any((e) => e.text.contains('PINK REV.')),
        isFalse,
      );
      final action = doc.elements.firstWhere(
        (e) => e.type == ScreenplayElementType.action,
      );
      expect(action.revisionColorKey, 'blue');
      final dialogue = doc.elements.firstWhere(
        (e) => e.type == ScreenplayElementType.dialogue,
      );
      expect(dialogue.text, contains('Hold on a second'));
      expect(dialogue.text, contains('let me grab the file.'));
      expect(dialogue.revisionColorKey, 'pink');
    });

    test('peek skips running headers with trailing page numbers after blank dialogue line', () {
      const raw = '''INT. LAB - DAY

    Equipment hums quietly.

                            KIP
              First line of thought.

       BLUE REV. (12/17/26)            2.
              Second line continues cleanly.   *
''';

      final doc = SmartTextImporter.importPlainText(
        id: 'imp_peek_header',
        rawText: raw,
      );

      expect(
        doc.elements.any((e) => e.text.contains('BLUE REV.')),
        isFalse,
      );
      final dialogues = doc.elements
          .where((e) => e.type == ScreenplayElementType.dialogue)
          .toList();
      expect(dialogues.length, 2);
      expect(dialogues[1].text, 'Second line continues cleanly.');
      expect(dialogues[1].revisionColorKey, 'blue');
    });
  });
}
