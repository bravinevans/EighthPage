import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:eighthpage/parser/fountain_parser.dart';
import 'package:eighthpage/services/autosave_service.dart';

void main() {
  group('AutosaveService serialization, path cleanup & displayTitle', () {
    test('clearSnapshot cancels an unawaited writeSnapshot and deletes .tmp', () async {
      final dir = await Directory.systemTemp.createTemp('eighthpage_auto_race_');
      try {
        final service = AutosaveService(overrideDirectory: dir);
        final doc = FountainParser.parseDocument(
          id: 'race_doc',
          rawText: 'Title: RACE TEST\n\nINT. LAB - DAY\n\nA spark.\n',
          filePath: p.join(dir.path, 'race_test.fountain'),
        );
        final tmp = File(p.join(dir.path, 'race_doc.recovery.json.tmp'));
        await tmp.writeAsString('partial');

        final write = service.writeSnapshot(doc);
        final clear = service.clearSnapshot(doc.id);
        await Future.wait([write, clear]);

        expect(await service.listRecoverableSnapshots(), isEmpty);
        expect(await tmp.exists(), isFalse);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('clearSnapshotsForPath removes older docIds for the same file only', () async {
      final dir = await Directory.systemTemp.createTemp('eighthpage_auto_path_');
      try {
        final service = AutosaveService(overrideDirectory: dir);
        final pathA = p.join(dir.path, 'santa_maniac.fountain');
        final pathB = p.join(dir.path, 'other.fountain');

        await service.writeSnapshot(
          FountainParser.parseDocument(
            id: 'old_open_1',
            rawText: 'Title: SANTA MANIAC\n\nINT. HOUSE - NIGHT\n',
            filePath: pathA,
          ),
        );
        await service.writeSnapshot(
          FountainParser.parseDocument(
            id: 'new_open_2',
            rawText: 'Title: SANTA MANIAC\n\nINT. HOUSE - NIGHT\n\nWind.\n',
            filePath: pathA,
          ),
        );
        await service.writeSnapshot(
          FountainParser.parseDocument(
            id: 'other_doc_3',
            rawText: 'Title: OTHER\n\nEXT. ROAD - DAY\n',
            filePath: pathB,
          ),
        );

        await service.clearSnapshotsForPath(pathA);
        final remaining = await service.listRecoverableSnapshots();
        expect(remaining.map((s) => s.docId).toList(), ['other_doc_3']);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('displayTitle prefers Title metadata, ignores blank Title, then falls back', () {
      final withTitle = RecoverySnapshot(
        docId: 'd1',
        filePath: '/home/user/santa_maniac.fountain',
        savedAt: DateTime.now(),
        fountainContent: 'Title: SANTA MANIAC\n\nFADE IN:\n',
        snapshotFilePath: '/tmp/d1.recovery.json',
      );
      expect(withTitle.displayTitle, 'SANTA MANIAC');

      final blankTitle = RecoverySnapshot(
        docId: 'd2',
        filePath: '/home/user/santa_maniac.fountain',
        savedAt: DateTime.now(),
        fountainContent: 'Title:   \nAuthor: Bravin\n\nFADE IN:\n',
        snapshotFilePath: '/tmp/d2.recovery.json',
      );
      expect(blankTitle.displayTitle, 'santa_maniac');

      final fallback = RecoverySnapshot(
        docId: 'd3',
        filePath: null,
        savedAt: DateTime.now(),
        fountainContent: 'INT. HALL - DAY\n',
        snapshotFilePath: '/tmp/d3.recovery.json',
      );
      expect(fallback.displayTitle, 'Recovered Draft');
    });
  });
}
