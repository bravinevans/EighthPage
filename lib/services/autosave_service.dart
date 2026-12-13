import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/screenplay_document.dart';
import '../parser/fountain_parser.dart';
import '../parser/fountain_serializer.dart';

typedef JsonMap = Map<String, dynamic>;

class RecoverySnapshot {
  const RecoverySnapshot({
    required this.docId,
    required this.filePath,
    required this.savedAt,
    required this.fountainContent,
    required this.snapshotFilePath,
  });

  final String docId;
  final String? filePath;
  final DateTime savedAt;
  final String fountainContent;
  final String snapshotFilePath;

  String get displayTitle {
    if (filePath != null && filePath!.trim().isNotEmpty) {
      return p.basenameWithoutExtension(filePath!);
    }
    return 'Recovered Draft';
  }
}

class AutosaveService {
  AutosaveService({this.overrideDirectory});

  final Directory? overrideDirectory;

  Future<Directory> _getRecoveryDir() async {
    final override = overrideDirectory;
    if (override != null) {
      if (!await override.exists()) {
        await override.create(recursive: true);
      }
      return override;
    }
    final supportDir = await getApplicationSupportDirectory();
    final recoveryDir = Directory(p.join(supportDir.path, 'recovery'));
    if (!await recoveryDir.exists()) {
      await recoveryDir.create(recursive: true);
    }
    return recoveryDir;
  }

  String _safeFileName(String docId) {
    final sanitized = docId.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
    return '$sanitized.recovery.json';
  }

  Future<void> writeSnapshot(ScreenplayDocument doc) async {
    final dir = await _getRecoveryDir();
    final targetPath = p.join(dir.path, _safeFileName(doc.id));
    final tmpFile = File('$targetPath.tmp');

    final payload = <String, dynamic>{
      'docId': doc.id,
      'filePath': doc.filePath,
      'savedAtMs': DateTime.now().toUtc().millisecondsSinceEpoch,
      'fountainContent': FountainSerializer.serialize(doc),
    };

    await tmpFile.writeAsString(jsonEncode(payload), flush: true);
    await tmpFile.rename(targetPath);
  }

  Future<void> clearSnapshot(String docId) async {
    final dir = await _getRecoveryDir();
    final targetFile = File(p.join(dir.path, _safeFileName(docId)));
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
  }

  Future<List<RecoverySnapshot>> listRecoverableSnapshots() async {
    final dir = await _getRecoveryDir();
    if (!await dir.exists()) return const [];

    final snapshots = <RecoverySnapshot>[];
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith('.recovery.json')) {
        continue;
      }
      try {
        final decoded = jsonDecode(await entity.readAsString());
        if (decoded is! JsonMap) continue;
        final docId = decoded['docId'] as String? ?? '';
        final content = decoded['fountainContent'] as String? ?? '';
        if (docId.isEmpty || content.isEmpty) continue;
        final savedMs = (decoded['savedAtMs'] as num?)?.toInt() ?? 0;

        snapshots.add(
          RecoverySnapshot(
            docId: docId,
            filePath: decoded['filePath'] as String?,
            savedAt: DateTime.fromMillisecondsSinceEpoch(savedMs, isUtc: true)
                .toLocal(),
            fountainContent: content,
            snapshotFilePath: entity.path,
          ),
        );
      } catch (_) {
        // Ignore corrupt partial files
      }
    }

    snapshots.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return snapshots;
  }

  ScreenplayDocument restoreDocument(RecoverySnapshot snapshot) {
    final parsed = FountainParser.parseDocument(
      id: snapshot.docId,
      rawText: snapshot.fountainContent,
      filePath: snapshot.filePath,
      lastModified: snapshot.savedAt,
    );
    return parsed.copyWith(isDirty: true);
  }
}
