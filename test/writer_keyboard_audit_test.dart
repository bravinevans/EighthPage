import 'package:eighthpage/models/screenplay_editor_controller.dart';
import 'package:eighthpage/models/screenplay_element.dart';
import 'package:eighthpage/pagination/wga_paginator.dart';
import 'package:eighthpage/services/autosave_service.dart';
import 'package:flutter/gestures.dart';
import 'package:eighthpage/theme/app_theme.dart';
import 'package:eighthpage/widgets/screenplay_canvas.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapCanvas(ScreenplayEditorController ctrl) {
  return MaterialApp(
    theme: EighthPageTheme.darkTheme,
    home: Scaffold(
      body: ScreenplayCanvas(
        controller: ctrl,
        pagination: WgaPaginator.paginate(ctrl.elements),
        zoom: 1.0,
        nightPaperMode: false,
        showSceneNumbers: false,
      ),
    ),
  );
}

TextField _focusedField(WidgetTester tester) {
  final matches = tester.widgetList<TextField>(find.byType(TextField));
  return matches.firstWhere(
    (f) => f.focusNode?.hasFocus == true,
    orElse: () =>
        throw StateError('No focused TextField among ${matches.length}'),
  );
}

void main() {
  group('Writer Cursor, Lines, Delete/Backspace & Keyboard Audit', () {
    testWidgets('1. Enter creates next block and transfers cursor focus',
        (tester) async {
      final ctrl = ScreenplayEditorController(
        elements: const [
          ScreenplayElement(
            id: 'e1',
            type: ScreenplayElementType.sceneHeading,
            text: 'INT. LAB - NIGHT',
          ),
        ],
      );

      await tester.pumpWidget(_wrapCanvas(ctrl));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(ctrl.elements.length, 2);
      expect(ctrl.elements[1].type, ScreenplayElementType.action);
      expect(ctrl.focusedIndex, 1);

      final secondField = _focusedField(tester);
      expect(secondField.focusNode?.hasFocus, isTrue);
      expect(secondField.controller?.selection.baseOffset, 0);
    });

    testWidgets('2. Backspace on empty line deletes block and moves cursor to end of previous line',
        (tester) async {
      final ctrl = ScreenplayEditorController(
        elements: const [
          ScreenplayElement(
            id: 'e1',
            type: ScreenplayElementType.sceneHeading,
            text: 'EXT. ROOFTOP - DAWN',
          ),
          ScreenplayElement(
            id: 'e2',
            type: ScreenplayElementType.action,
            text: '',
          ),
        ],
      );

      await tester.pumpWidget(_wrapCanvas(ctrl));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();

      expect(ctrl.elements.length, 1);
      expect(ctrl.focusedIndex, 0);

      final field = _focusedField(tester);
      expect(field.focusNode?.hasFocus, isTrue);
      expect(field.controller?.selection.baseOffset, 'EXT. ROOFTOP - DAWN'.length);
    });

    testWidgets('3. Tab promotes non-empty Action to Character and retains cursor focus',
        (tester) async {
      final ctrl = ScreenplayEditorController(
        elements: const [
          ScreenplayElement(
            id: 'e1',
            type: ScreenplayElementType.action,
            text: 'maya',
          ),
        ],
      );

      await tester.pumpWidget(_wrapCanvas(ctrl));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();

      expect(ctrl.elements[0].type, ScreenplayElementType.character);
      expect(ctrl.elements[0].text, 'MAYA');
      final field = _focusedField(tester);
      expect(field.focusNode?.hasFocus, isTrue);
      expect(field.controller?.selection.baseOffset, 4);
    });

    testWidgets('4. Backspace at offset 0 of non-empty line merges cleanly into previous line',
        (tester) async {
      final ctrl = ScreenplayEditorController(
        elements: const [
          ScreenplayElement(
            id: 'e1',
            type: ScreenplayElementType.action,
            text: 'First line.',
          ),
          ScreenplayElement(
            id: 'e2',
            type: ScreenplayElementType.action,
            text: 'Second line.',
          ),
        ],
      );

      await tester.pumpWidget(_wrapCanvas(ctrl));
      await tester.pumpAndSettle();

      final field = _focusedField(tester);
      field.controller!.selection = const TextSelection.collapsed(offset: 0);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();

      expect(ctrl.elements.length, 1);
      expect(ctrl.elements[0].text, 'First line. Second line.');
      expect(ctrl.focusedIndex, 0);
      final activeField = _focusedField(tester);
      expect(activeField.focusNode?.hasFocus, isTrue);
      expect(activeField.controller?.selection.baseOffset, 'First line.'.length);
    });

    testWidgets('5. Delete at end of line pulls next line up and preserves caret position',
        (tester) async {
      final ctrl = ScreenplayEditorController(
        elements: const [
          ScreenplayElement(
            id: 'e1',
            type: ScreenplayElementType.action,
            text: 'Hello',
          ),
          ScreenplayElement(
            id: 'e2',
            type: ScreenplayElementType.action,
            text: 'world.',
          ),
        ],
      );

      await tester.pumpWidget(_wrapCanvas(ctrl));
      await tester.pumpAndSettle();

      // Click first block to focus it at end ('Hello'.length == 5)
      ctrl.setFocusedIndex(0);
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();

      expect(ctrl.elements.length, 1);
      expect(ctrl.elements[0].text, 'Hello world.');
      final activeField = _focusedField(tester);
      expect(activeField.focusNode?.hasFocus, isTrue);
      expect(activeField.controller?.selection.baseOffset, 5);
    });

    testWidgets('6. ArrowUp and ArrowDown navigate between screenplay lines smoothly',
        (tester) async {
      final ctrl = ScreenplayEditorController(
        elements: const [
          ScreenplayElement(
            id: 'e1',
            type: ScreenplayElementType.sceneHeading,
            text: 'INT. OFFICE - DAY',
          ),
          ScreenplayElement(
            id: 'e2',
            type: ScreenplayElementType.action,
            text: 'Rain hits the glass.',
          ),
        ],
      );

      await tester.pumpWidget(_wrapCanvas(ctrl));
      await tester.pumpAndSettle();

      // Starts focused on last element (index 1)
      expect(ctrl.focusedIndex, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(ctrl.focusedIndex, 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(ctrl.focusedIndex, 1);
    });

    testWidgets('7. Mid-line Enter splits text and keeps dialogue type',
        (tester) async {
      final ctrl = ScreenplayEditorController(
        elements: const [
          ScreenplayElement(
            id: 'c1',
            type: ScreenplayElementType.character,
            text: 'KAI',
          ),
          ScreenplayElement(
            id: 'd1',
            type: ScreenplayElementType.dialogue,
            text: 'First sentence. Second sentence.',
          ),
        ],
      );

      await tester.pumpWidget(_wrapCanvas(ctrl));
      await tester.pumpAndSettle();

      final field = _focusedField(tester);
      field.controller!.selection =
          const TextSelection.collapsed(offset: 'First sentence.'.length);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(ctrl.elements.length, 3);
      expect(ctrl.elements[1].text, 'First sentence.');
      expect(ctrl.elements[2].type, ScreenplayElementType.dialogue);
      expect(ctrl.elements[2].text, 'Second sentence.');
      expect(ctrl.focusedIndex, 2);
      expect(_focusedField(tester).controller?.selection.baseOffset, 0);
    });

    testWidgets('8. Enter at offset 0 inserts empty action above and pushes text down',
        (tester) async {
      final ctrl = ScreenplayEditorController(
        elements: const [
          ScreenplayElement(
            id: 'e1',
            type: ScreenplayElementType.sceneHeading,
            text: 'INT. LAB - NIGHT',
          ),
        ],
      );

      await tester.pumpWidget(_wrapCanvas(ctrl));
      await tester.pumpAndSettle();

      _focusedField(tester).controller!.selection =
          const TextSelection.collapsed(offset: 0);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(ctrl.elements.length, 2);
      expect(ctrl.elements[0].type, ScreenplayElementType.action);
      expect(ctrl.elements[0].text, '');
      expect(ctrl.elements[1].type, ScreenplayElementType.sceneHeading);
      expect(ctrl.elements[1].text, 'INT. LAB - NIGHT');
      expect(ctrl.focusedIndex, 1);
      expect(_focusedField(tester).controller?.selection.baseOffset, 0);
    });

    testWidgets('9. First click & drag on unfocused row preserves click offset and selection',
        (tester) async {
      final ctrl = ScreenplayEditorController(
        elements: const [
          ScreenplayElement(
            id: 'a1',
            type: ScreenplayElementType.action,
            text: 'The rain pours down steadily across the street.',
          ),
          ScreenplayElement(
            id: 'a2',
            type: ScreenplayElementType.action,
            text: 'Second block.',
          ),
        ],
      );

      await tester.pumpWidget(_wrapCanvas(ctrl));
      await tester.pumpAndSettle();
      expect(ctrl.focusedIndex, 1);

      final firstRect = tester.getRect(
        find.text(
          'The rain pours down steadily across the street.',
          findRichText: true,
        ),
      );
      await tester.tapAt(Offset(firstRect.left + 48, firstRect.center.dy));
      await tester.pumpAndSettle();

      expect(ctrl.focusedIndex, 0);
      final clickedOffset = _focusedField(tester).controller!.selection.baseOffset;
      expect(clickedOffset, greaterThan(0));
      expect(clickedOffset, lessThan(ctrl.elements[0].text.length));

      // Refocus block 1, then drag directly on unfocused block 0 in one gesture.
      ctrl.setFocusedIndex(1);
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(
        Offset(firstRect.left + 24, firstRect.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveTo(Offset(firstRect.left + 120, firstRect.center.dy));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(ctrl.focusedIndex, 0);
      final sel = _focusedField(tester).controller!.selection;
      expect(sel.isCollapsed, isFalse);
    });

    test('10. Prefix strip keeps cursor offset aligned', () {
      final ctrl = ScreenplayEditorController(
        elements: const [
          ScreenplayElement(
            id: 'e1',
            type: ScreenplayElementType.action,
            text: '.',
          ),
        ],
      );
      final outcome = ctrl.onTextChanged(0, '.lab', cursorOffset: 4);
      expect(ctrl.elements[0].type, ScreenplayElementType.sceneHeading);
      expect(ctrl.elements[0].text, 'LAB');
      expect(outcome.cursorOffset, 3);
    });

    testWidgets('11. ArrowUp inside soft-wrapped paragraph stays in block',
        (tester) async {
      final ctrl = ScreenplayEditorController(
        elements: const [
          ScreenplayElement(
            id: 'e1',
            type: ScreenplayElementType.sceneHeading,
            text: 'INT. HALLWAY - NIGHT',
          ),
          ScreenplayElement(
            id: 'e2',
            type: ScreenplayElementType.action,
            text:
                'Cold wind rattles the metal doors along the empty corridor while flickering bulbs buzz overhead.',
          ),
        ],
      );

      await tester.pumpWidget(_wrapCanvas(ctrl));
      await tester.pumpAndSettle();
      expect(ctrl.focusedIndex, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(ctrl.focusedIndex, 1);
    });

    test('12. Undo/redo restores focus index & RecoverySnapshot reads Title header', () {
      final ctrl = ScreenplayEditorController(
        elements: const [
          ScreenplayElement(
            id: 'e1',
            type: ScreenplayElementType.action,
            text: 'First.',
          ),
          ScreenplayElement(
            id: 'e2',
            type: ScreenplayElementType.action,
            text: 'Second.',
          ),
        ],
      );
      ctrl.setFocusedIndex(0);
      ctrl.handleEnter(0);
      expect(ctrl.focusedIndex, 1);
      expect(ctrl.undo(), isTrue);
      expect(ctrl.focusedIndex, 0);
      expect(ctrl.redo(), isTrue);
      expect(ctrl.focusedIndex, 1);

      final snap = RecoverySnapshot(
        docId: 'doc_1',
        filePath: null,
        savedAt: DateTime(2026, 12, 26),
        fountainContent: 'Title: THE MIDNIGHT COURIER\n\nINT. LAB - NIGHT\n',
        snapshotFilePath: '/tmp/doc_1.recovery.json',
      );
      expect(snap.displayTitle, 'THE MIDNIGHT COURIER');
    });
  });
}
