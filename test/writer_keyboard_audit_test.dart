import 'package:eighthpage/models/screenplay_editor_controller.dart';
import 'package:eighthpage/models/screenplay_element.dart';
import 'package:eighthpage/pagination/wga_paginator.dart';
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

      final secondField = tester.widget<TextField>(find.byType(TextField));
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

      final field = tester.widget<TextField>(find.byType(TextField));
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
      final field = tester.widget<TextField>(find.byType(TextField));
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

      final field = tester.widget<TextField>(find.byType(TextField));
      field.controller!.selection = const TextSelection.collapsed(offset: 0);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();

      expect(ctrl.elements.length, 1);
      expect(ctrl.elements[0].text, 'First line. Second line.');
      expect(ctrl.focusedIndex, 0);
      final activeField = tester.widget<TextField>(find.byType(TextField));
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
      final activeField = tester.widget<TextField>(find.byType(TextField));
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
  });
}
