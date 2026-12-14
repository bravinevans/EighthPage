import 'package:eighthpage/models/screenplay_editor_controller.dart';
import 'package:eighthpage/models/screenplay_element.dart';
import 'package:eighthpage/pagination/wga_paginator.dart';
import 'package:eighthpage/parser/fountain_parser.dart';
import 'package:eighthpage/parser/fountain_serializer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('FountainParser strips Title Page frontmatter from Page 1 body', () {
    const raw = '''
Title: SOLSTICE PROTOCOL
Credit: Written by
Author: Bravin Evans
Draft date: 2026-12-11

FADE IN:

INT. BUNKER LAB - NIGHT

Rain hammers the reinforced skylight.

WARDEN
(into radio)
Lock down Sector Four.

CUT TO:
''';
    final doc = FountainParser.parseDocument(id: 't1', rawText: raw);
    expect(doc.titlePage.title, 'SOLSTICE PROTOCOL');
    expect(doc.titlePage.author, 'Bravin Evans');
    expect(doc.elements.first.type, ScreenplayElementType.transition);
    expect(doc.elements.first.text, 'FADE IN:');
    expect(
      doc.elements.any((e) => e.text.contains('SOLSTICE PROTOCOL')),
      isFalse,
    );
    expect(doc.elements[1].type, ScreenplayElementType.sceneHeading);
    expect(doc.elements[3].type, ScreenplayElementType.character);
    expect(doc.elements[4].type, ScreenplayElementType.parenthetical);
    expect(doc.elements[5].type, ScreenplayElementType.dialogue);
    expect(doc.elements[6].type, ScreenplayElementType.transition);
  });

  test('FountainSerializer round-trips elements and metadata cleanly', () {
    const raw = '''
Title: NIGHT SIGNAL
Author: Bravin Evans

INT. OBSERVATORY - NIGHT

A lone terminal blinks.

ELENA
We have contact.
''';
    final doc1 = FountainParser.parseDocument(id: 'r1', rawText: raw);
    final serialized = FountainSerializer.serialize(doc1);
    final doc2 = FountainParser.parseDocument(id: 'r2', rawText: serialized);

    expect(doc2.titlePage.title, 'NIGHT SIGNAL');
    expect(doc2.elements.length, doc1.elements.length);
    for (int i = 0; i < doc1.elements.length; i++) {
      expect(doc2.elements[i].type, doc1.elements[i].type);
      expect(doc2.elements[i].text, doc1.elements[i].text);
    }
  });

  test('WgaPaginator inserts (MORE) and CHARACTER (CONT\'D) across page splits', () {
    final elements = <ScreenplayElement>[
      const ScreenplayElement(
        id: 's1',
        type: ScreenplayElementType.sceneHeading,
        text: 'INT. BRIEFING ROOM - NIGHT',
      ),
      for (int i = 0; i < 12; i++)
        ScreenplayElement(
          id: 'a_$i',
          type: ScreenplayElementType.action,
          text: 'Action paragraph line $i describing tactical movement across the room.',
        ),
      const ScreenplayElement(
        id: 'c1',
        type: ScreenplayElementType.character,
        text: 'COMMANDER',
      ),
      ScreenplayElement(
        id: 'd1',
        type: ScreenplayElementType.dialogue,
        text: List.filled(25, 'Every transmission from the outer relay confirms the anomaly is accelerating.').join(' '),
      ),
    ];

    final result = WgaPaginator.paginate(elements);
    expect(result.totalPages, greaterThanOrEqualTo(2));

    final page1HasMore = result.pages[0].lines
        .any((l) => l.text == '(MORE)' && l.isContinuationMarker);
    final page2StartsContd = result.pages[1].lines.isNotEmpty &&
        result.pages[1].lines.first.text == "COMMANDER (CONT'D)" &&
        result.pages[1].lines.first.isContinuationMarker;

    expect(page1HasMore, isTrue);
    expect(page2StartsContd, isTrue);
  });

  test('ScreenplayEditorController Tab/Enter state machine & live auto-detection', () {
    final ctrl = ScreenplayEditorController(elements: const []);
    expect(ctrl.elements.first.text, 'FADE IN:');

    // Enter from FADE IN: -> Action
    ctrl.handleEnter(0);
    expect(ctrl.elements[1].type, ScreenplayElementType.action);

    // Typing int. auto-converts to Scene Heading
    ctrl.onTextChanged(1, 'int. rooftop - night');
    expect(ctrl.elements[1].type, ScreenplayElementType.sceneHeading);
    expect(ctrl.elements[1].text, 'INT. ROOFTOP - NIGHT');

    // Enter from Scene Heading -> Action; Tab on empty Action -> Character
    ctrl.handleEnter(1);
    expect(ctrl.elements[2].type, ScreenplayElementType.action);
    final tabOutcome = ctrl.handleTab(2);
    expect(ctrl.elements[2].type, ScreenplayElementType.character);
    expect(tabOutcome.openAutocomplete, isTrue);

    // Enter from Character -> Dialogue; Tab at start of Dialogue -> Parenthetical
    ctrl.onTextChanged(2, 'KAI');
    ctrl.handleEnter(2);
    expect(ctrl.elements[3].type, ScreenplayElementType.dialogue);
    ctrl.handleTab(3, cursorOffset: 0);
    expect(ctrl.elements[3].type, ScreenplayElementType.parenthetical);
    expect(ctrl.elements[3].text, '()');

    // Enter from Parenthetical -> Dialogue
    ctrl.onTextChanged(3, '(quietly)');
    ctrl.handleEnter(3);
    expect(ctrl.elements[4].type, ScreenplayElementType.dialogue);
  });
}
