import 'dart:io';

import 'package:eighthpage/widgets/cross_platform_file_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  testWidgets(
      'InAppOpenFileDialog filters extensions, browses folders, and returns selection',
      (tester) async {
    final tmp = Directory.systemTemp.createTempSync('eighthpage_open_dlg_');
    addTearDown(() { if (tmp.existsSync()) tmp.deleteSync(recursive: true); });

    final sub = Directory(p.join(tmp.path, 'Scripts'))..createSync();
    File(p.join(tmp.path, 'ignore.md')).writeAsStringSync('notes');
    final targetScript = File(p.join(sub.path, 'pilot.fountain'))
      ..writeAsStringSync('FADE IN:\n\n');

    InAppDialogSelection? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showDialog<InAppDialogSelection>(
                  context: context,
                  builder: (_) => InAppOpenFileDialog(
                    initialDirectory: tmp.path,
                    allowedExtensions: const ['.fountain', '.fdx', '.pdf', '.txt'],
                    showSystemPickerButton: true,
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('ignore.md'), findsNothing);
    expect(find.text('Scripts'), findsOneWidget);
    expect(find.text('System Picker...'), findsOneWidget);

    await tester.tap(find.text('Scripts'));
    await tester.pumpAndSettle();
    expect(find.text('pilot.fountain'), findsOneWidget);

    await tester.tap(find.text('pilot.fountain'));
    await tester.pumpAndSettle();

    expect(result?.useSystemPicker, isFalse);
    expect(result?.path, targetScript.path);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'InAppSaveFileDialog appends extension, guards overwrite, and supports System Picker',
      (tester) async {
    final tmp = Directory.systemTemp.createTempSync('eighthpage_save_dlg_');
    addTearDown(() { if (tmp.existsSync()) tmp.deleteSync(recursive: true); });

    final existing = File(p.join(tmp.path, 'act.1.fountain'))
      ..writeAsStringSync('FADE IN:\n\n');

    InAppDialogSelection? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showDialog<InAppDialogSelection>(
                  context: context,
                  builder: (_) => InAppSaveFileDialog(
                    dialogTitle: 'Create New Screenplay',
                    initialDirectory: tmp.path,
                    defaultFileName: 'draft.fountain',
                    expectedExt: '.fountain',
                    showSystemPickerButton: true,
                  ),
                );
              },
              child: const Text('Save'),
            ),
          ),
        ),
      ),
    );

    // Dotted name appends .fountain and triggers Replace Existing File? guard.
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final nameField = find.byType(TextField).last;
    await tester.enterText(nameField, 'act.1');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Replace Existing File?'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Cancel'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Create New Screenplay'), findsOneWidget);

    // Confirming overwrite pops resolved .fountain path.
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Replace'));
    await tester.pumpAndSettle();
    expect(result?.path, existing.path);
    expect(result?.useSystemPicker, isFalse);

    // System Picker... returns sentinel cleanly.
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('System Picker...'));
    await tester.pumpAndSettle();
    expect(result?.useSystemPicker, isTrue);
    expect(result?.path, isNull);
    expect(tester.takeException(), isNull);
  });
}
