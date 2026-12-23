import 'dart:io';

import 'package:eighthpage/models/recent_project.dart';
import 'package:eighthpage/models/screenplay_document.dart';
import 'package:eighthpage/services/snapshot_service.dart';
import 'package:eighthpage/storage/recent_projects_store.dart';
import 'package:eighthpage/widgets/new_screenplay_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  test('slugifyScreenplayTitle normalizes blank and punctuated titles', () {
    expect(slugifyScreenplayTitle('   '), 'untitled_screenplay');
    expect(slugifyScreenplayTitle('Act. 1 — Pilot!'), 'act_1_pilot');
    expect(slugifyScreenplayTitle('The Midnight Courier'), 'the_midnight_courier');
  });

  test('RecentProjectsStore.pruneMissing drops dead entries and persists', () async {
    final tmp = await Directory.systemTemp.createTemp('eighthpage_recents_');
    addTearDown(() => tmp.delete(recursive: true));

    final existingFile = File(p.join(tmp.path, 'alive.fountain'));
    await existingFile.writeAsString('FADE IN:\n\n', flush: true);
    final missingPath = p.join(tmp.path, 'gone.fountain');

    final store = RecentProjectsStore(overrideDirectory: tmp);
    await store.upsert(
      RecentProject(
        filePath: existingFile.path,
        title: 'Alive',
        lastOpenedAt: DateTime(2026, 12, 21),
        pageCount: 1,
      ),
    );
    await store.upsert(
      RecentProject(
        filePath: missingPath,
        title: 'Gone',
        lastOpenedAt: DateTime(2026, 12, 21, 1),
        pageCount: 1,
      ),
    );

    final pruned = await store.pruneMissing();
    expect(pruned.removedCount, 1);
    expect(pruned.projects.length, 1);
    expect(pruned.projects.single.filePath, existingFile.path);

    final reloaded = await store.load();
    expect(reloaded.length, 1);
    expect(reloaded.single.filePath, existingFile.path);
  });

  test('SnapshotService.deleteSnapshotsForPath removes bucket safely', () async {
    final tmp = await Directory.systemTemp.createTemp('eighthpage_snaps_');
    addTearDown(() => tmp.delete(recursive: true));

    final service = SnapshotService(overrideDirectory: tmp);
    final doc = ScreenplayDocument.blank(
      id: 'snap_doc_1',
      filePath: p.join(tmp.path, 'sample.fountain'),
      title: 'Sample',
    );
    await service.createSnapshot(doc, label: 'Initial');
    expect(await service.listSnapshots(doc), isNotEmpty);

    await service.deleteSnapshotsForPath(doc.filePath!);
    expect(await service.listSnapshots(doc), isEmpty);

    // Calling again on missing path or empty string must not throw.
    await service.deleteSnapshotsForPath(doc.filePath!);
    await service.deleteSnapshotsForPath('   ');
  });

  testWidgets('NewScreenplayDialog handles cancel, create, and custom path cleanly',
      (tester) async {
    NewScreenplayDialogResult? lastResult;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                lastResult = await showDialog<NewScreenplayDialogResult>(
                  context: context,
                  builder: (_) => const NewScreenplayDialog(
                    defaultDirectoryLabel: '~/Documents/EighthPage',
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    // Cancel after typing must dispose cleanly with no framework exception.
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Throwaway');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(lastResult, isNull);
    expect(tester.takeException(), isNull);

    // Create Script submits trimmed title with chooseCustomPath = false.
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  Midnight Run  ');
    await tester.tap(find.text('Create Script'));
    await tester.pumpAndSettle();
    expect(lastResult?.title, 'Midnight Run');
    expect(lastResult?.chooseCustomPath, isFalse);

    // Choose Location... submits with chooseCustomPath = true.
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Custom Place');
    await tester.tap(find.text('Choose Location...'));
    await tester.pumpAndSettle();
    expect(lastResult?.title, 'Custom Place');
    expect(lastResult?.chooseCustomPath, isTrue);
  });
}
