import 'dart:async';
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
    final titleMatch = RegExp(
      r'^title[ \t]*:[ \t]*(.+)$',
      caseSensitive: false,
      multiLine: true,
    ).firstMatch(fountainContent);
    final parsedTitle = titleMatch?.group(1)?.trim() ?? '';
    if (parsedTitle.isNotEmpty) {
      return parsedTitle;
    }
    if (filePath != null && filePath!.trim().isNotEmpty) {
      return p.basenameWithoutExtension(filePath!);
    }
    return 'Recovered Draft';
  }
}

class AutosaveService {
  AutosaveService({this.overrideDirectory});

  final Directory? overrideDirectory;
  final Map<String, int> _docGeneration = <String, int>{};
  final Map<String, int> _pathGeneration = <String, int>{};
  Future<void> _opQueue = Future<void>.value();

  Future<void> _enqueue(Future<void> Function() task) {
    final completer = Completer<void>();
    _opQueue = _opQueue.then((_) async {
      try {
        await task();
        completer.complete();
      } catch (err, st) {
        completer.completeError(err, st);
      }
    });
    return completer.future;
  }

  String? _normalizePath(String? path) {
    if (path == null) return null;
    final trimmed = path.trim();
    if (trimmed.isEmpty) return null;
    return p.normalize(trimmed);
  }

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

  Future<void> writeSnapshot(ScreenplayDocument doc) {
    final docGen = _docGeneration[doc.id] ?? 0;
    final normPath = _normalizePath(doc.filePath);
    final pathGen = normPath == null ? 0 : (_pathGeneration[normPath] ?? 0);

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
    final encoded = jsonEncode(payload);

    return _enqueue(() async {
      if ((_docGeneration[doc.id] ?? 0) != docGen) return;
      if (normPath != null && (_pathGeneration[normPath] ?? 0) != pathGen) {
        return;
      }
      final dir = await _getRecoveryDir();
      final targetPath = p.join(dir.path, _safeFileName(doc.id));
      final tmpFile = File('$targetPath.tmp');
      await tmpFile.writeAsString(encoded, flush: true);
      if ((_docGeneration[doc.id] ?? 0) != docGen ||
          (normPath != null && (_pathGeneration[normPath] ?? 0) != pathGen)) {
        if (await tmpFile.exists()) {
          await tmpFile.delete();
        }
        return;
      }
      await tmpFile.rename(targetPath);
    });
  }

  Future<void> clearSnapshot(String docId) {
    _docGeneration[docId] = (_docGeneration[docId] ?? 0) + 1;
    return _enqueue(() async {
      final dir = await _getRecoveryDir();
      final targetPath = p.join(dir.path, _safeFileName(docId));
      final targetFile = File(targetPath);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      final tmpFile = File('$targetPath.tmp');
      if (await tmpFile.exists()) {
        await tmpFile.delete();
      }
    });
  }

  Future<void> clearSnapshotsForPath(String filePath) {
    final normTarget = _normalizePath(filePath);
    if (normTarget == null) return Future<void>.value();
    _pathGeneration[normTarget] = (_pathGeneration[normTarget] ?? 0) + 1;
    return _enqueue(() async {
      final dir = await _getRecoveryDir();
      if (!await dir.exists()) return;
      await for (final entity in dir.list()) {
        if (entity is! File || !entity.path.endsWith('.recovery.json')) {
          continue;
        }
        try {
          final decoded = jsonDecode(await entity.readAsString());
          if (decoded is! JsonMap) continue;
          final snapPath = _normalizePath(decoded['filePath'] as String?);
          if (snapPath == normTarget) {
            final docId = decoded['docId'] as String?;
            if (docId != null && docId.isNotEmpty) {
              _docGeneration[docId] = (_docGeneration[docId] ?? 0) + 1;
            }
            await entity.delete();
            final tmpFile = File('${entity.path}.tmp');
            if (await tmpFile.exists()) {
              await tmpFile.delete();
            }
          }
        } catch (_) {
          // Ignore corrupt partial files
        }
      }
    });
  }

  Future<List<RecoverySnapshot>> listRecoverableSnapshots() async {
    await _opQueue;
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
