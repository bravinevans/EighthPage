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
    this.lockedPageIndices = const <String, String>{},
    this.activeRevisionKey = 'white',
    this.revisionDate = '',
    this.elementRevisions = const <JsonMap>[],
  });

  final String docId;
  final String? filePath;
  final DateTime savedAt;
  final String fountainContent;
  final String snapshotFilePath;
  final Map<String, String> lockedPageIndices;
  final String activeRevisionKey;
  final String revisionDate;
  final List<JsonMap> elementRevisions;

  String get displayTitle {
    if (filePath != null && filePath!.trim().isNotEmpty) {
      return p.basenameWithoutExtension(filePath!);
    }
    final titleMatch = RegExp(
      r'^title\s*:\s*(.+)$',
      caseSensitive: false,
      multiLine: true,
    ).firstMatch(fountainContent);
    final parsedTitle = titleMatch?.group(1)?.trim() ?? '';
    if (parsedTitle.isNotEmpty) {
      return parsedTitle;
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

    final lockedPageIndices = <String, String>{};
    final elementRevisions = <JsonMap>[];
    for (int i = 0; i < doc.elements.length; i++) {
      final el = doc.elements[i];
      final lockedLabel = doc.lockedPageAnchors[el.id];
      if (lockedLabel != null && lockedLabel.isNotEmpty) {
        lockedPageIndices['$i'] = lockedLabel;
      }
      if (el.hasRevisions) {
        final sorted = el.revisedLines.toList()..sort();
        elementRevisions.add({
          'index': i,
          'color': el.revisionColorKey,
          'lines': sorted,
        });
      }
    }

    final payload = <String, dynamic>{
      'docId': doc.id,
      'filePath': doc.filePath,
      'savedAtMs': DateTime.now().toUtc().millisecondsSinceEpoch,
      'fountainContent': FountainSerializer.serialize(doc),
      if (lockedPageIndices.isNotEmpty)
        'lockedPageIndices': lockedPageIndices,
      if (doc.activeRevisionKey != 'white')
        'activeRevisionKey': doc.activeRevisionKey,
      if (doc.revisionDate.isNotEmpty) 'revisionDate': doc.revisionDate,
      if (elementRevisions.isNotEmpty) 'elementRevisions': elementRevisions,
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

        final rawIndices = decoded['lockedPageIndices'];
        final indices = rawIndices is Map
            ? rawIndices.map((k, v) => MapEntry(k.toString(), v.toString()))
            : const <String, String>{};
        final rawRevs = decoded['elementRevisions'];
        final revs = rawRevs is List
            ? rawRevs
                .whereType()
                .map((m) => Map<String, dynamic>.from(m))
                .toList()
            : const <JsonMap>[];

        snapshots.add(
          RecoverySnapshot(
            docId: docId,
            filePath: decoded['filePath'] as String?,
            savedAt: DateTime.fromMillisecondsSinceEpoch(savedMs, isUtc: true)
                .toLocal(),
            fountainContent: content,
            snapshotFilePath: entity.path,
            lockedPageIndices: indices,
            activeRevisionKey: decoded['activeRevisionKey'] as String? ?? 'white',
            revisionDate: decoded['revisionDate'] as String? ?? '',
            elementRevisions: revs,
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
    final elements = parsed.elements.toList();
    final restoredAnchors = <String, String>{};
    for (final entry in snapshot.lockedPageIndices.entries) {
      final idx = int.tryParse(entry.key);
      if (idx != null && idx >= 0 && idx < elements.length) {
        restoredAnchors[elements[idx].id] = entry.value;
      }
    }
    for (final rev in snapshot.elementRevisions) {
      final idx = (rev['index'] as num?)?.toInt() ?? -1;
      final color = rev['color'] as String?;
      final lines = (rev['lines'] as List?)
              ?.whereType<num>()
              .map((n) => n.toInt())
              .toSet() ??
          const <int>{};
      if (idx >= 0 && idx < elements.length && color != null && lines.isNotEmpty) {
        elements[idx] = elements[idx].copyWith(
          revisionColorKey: color,
          revisedLines: lines,
        );
      }
    }
    return parsed.copyWith(
      elements: elements,
      lockedPageAnchors: restoredAnchors,
      activeRevisionKey: snapshot.activeRevisionKey,
      revisionDate: snapshot.revisionDate,
      isDirty: true,
    );
  }
}
