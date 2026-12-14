import 'package:eighthpage/codecs/smart_text_importer.dart';
import 'package:eighthpage/models/screenplay_element.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('imports shooting-script title page, numbered scenes, and dialogue cleanly', () {
    const rawShootingScript = '''
                              THE BATMAN


                              Written by

                       Matt Reeves & Peter Craig


                              Rev. 10/18/21


          FADE IN:

    1     INT. OPULENT TOWNHOUSE - STUDY - NIGHT                     1

          Rain hammers the tall gothic windows.

                                    BATMAN (V.O.)
                              (quietly)
                      Thursday, October 31st. The city
                      streets are crowded for the holiday.
                                    (MORE)

    10/25/19 (October Shooting Draft)                            113. 156

                                    BATMAN (CONT'D)
                      They think I'm hiding in the shadows.
                      But I am the shadows.                       158. *

    16    EXT. ELEVATED TRAIN PLATFORM - NIGHT                      16

          A GANG OF THUGS surrounds a lone commuter.

                                                              CUT TO:

          THE END

    (MORE)
    & VOICE (O.S.) (CONT'D)
''';

    final doc = SmartTextImporter.importPlainText(
      id: 'batman_test',
      rawText: rawShootingScript,
      fallbackTitle: 'the-batman-2022',
    );

    expect(doc.titlePage.title, 'THE BATMAN');
    expect(doc.titlePage.credit, 'Written by');
    expect(doc.titlePage.author, 'Matt Reeves & Peter Craig');

    final scenes = doc.elements
        .where((e) => e.type == ScreenplayElementType.sceneHeading)
        .toList();
    expect(scenes.length, 2);
    expect(scenes[0].sceneNumber, '1');
    expect(scenes[0].text, 'INT. OPULENT TOWNHOUSE - STUDY - NIGHT');
    expect(scenes[1].sceneNumber, '16');
    expect(scenes[1].text, 'EXT. ELEVATED TRAIN PLATFORM - NIGHT');

    final characters = doc.elements
        .where((e) => e.type == ScreenplayElementType.character)
        .toList();
    expect(characters.map((c) => c.text), ['BATMAN (V.O.)', 'BATMAN']);

    final dialogues = doc.elements
        .where((e) => e.type == ScreenplayElementType.dialogue)
        .toList();
    expect(dialogues[0].text, 'Thursday, October 31st. The city streets are crowded for the holiday.');
    expect(dialogues[1].text, "They think I'm hiding in the shadows. But I am the shadows.");

    // Ensure running headers, (MORE), and OCR tail fragments after THE END were stripped
    expect(
      doc.elements.any((e) => e.text.contains('Rev. 10/18/21') || e.text.contains('(MORE)') || e.text.contains('& VOICE')),
      isFalse,
    );
  });
}
