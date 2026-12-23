import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';
import '../pagination/wga_paginator.dart';
import '../parser/fountain_parser.dart';
import '../parser/fountain_serializer.dart';

typedef JsonMap = Map<String, dynamic>;

class DraftSnapshot {
  const DraftSnapshot({
    required this.id,
    required this.label,
    required this.createdAt,
    required this.pageCount,
    required this.sceneCount,
    required this.fountainContent,
    this.lockedPageIndices = const <String, String>{},
    this.activeRevisionKey = 'white',
    this.revisionDate = '',
    this.elementRevisions = const <JsonMap>[],
  });

  final String id;
  final String label;
  final DateTime createdAt;
  final int pageCount;
  final int sceneCount;
  final String fountainContent;
  final Map<String, String> lockedPageIndices;
  final String activeRevisionKey;
  final String revisionDate;
  final List<JsonMap> elementRevisions;
}

class SnapshotService {
  SnapshotService({this.overrideDirectory});

  final Directory? overrideDirectory;

  String _bucketKeyForRaw(String rawKey) =>
      rawKey.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');

  String _scriptBucketKey(ScreenplayDocument doc) {
    final rawKey = (doc.filePath != null && doc.filePath!.trim().isNotEmpty)
        ? doc.filePath!.trim()
        : doc.id;
    return _bucketKeyForRaw(rawKey);
  }

  Future<Directory> _baseSnapshotsDir() async {
    final override = overrideDirectory;
    if (override != null) {
      return override;
    }
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'snapshots'));
  }

  Future<Directory> _bucketDir(ScreenplayDocument doc) async {
    final baseDir = await _baseSnapshotsDir();
    final bucket = Directory(p.join(baseDir.path, _scriptBucketKey(doc)));
    if (!await bucket.exists()) {
      await bucket.create(recursive: true);
    }
    return bucket;
  }

  Future<void> deleteSnapshotsForPath(String filePath) async {
    final trimmed = filePath.trim();
    if (trimmed.isEmpty) return;
    final baseDir = await _baseSnapshotsDir();
    final bucket = Directory(p.join(baseDir.path, _bucketKeyForRaw(trimmed)));
    if (await bucket.exists()) {
      await bucket.delete(recursive: true);
    }
  }

  Future<DraftSnapshot> createSnapshot(
    ScreenplayDocument doc, {
    String? label,
  }) async {
    final dir = await _bucketDir(doc);
    final now = DateTime.now();
    final snapId = 'snap_${now.toUtc().microsecondsSinceEpoch}';
    final pageCount = WgaPaginator.paginate(
      doc.elements,
      lockedPageAnchors: doc.lockedPageAnchors,
      paperSize: doc.paperSize,
    ).totalPages;
    final sceneCount = doc.elements
        .where((e) => e.type == ScreenplayElementType.sceneHeading)
        .length;
    final cleanLabel = (label != null && label.trim().isNotEmpty)
        ? label.trim()
        : 'Draft Checkpoint';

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

    final content = FountainSerializer.serialize(doc);
    final payload = <String, dynamic>{
      'id': snapId,
      'label': cleanLabel,
      'createdAtMs': now.toUtc().millisecondsSinceEpoch,
      'pageCount': pageCount,
      'sceneCount': sceneCount,
      'fountainContent': content,
      if (lockedPageIndices.isNotEmpty)
        'lockedPageIndices': lockedPageIndices,
      if (doc.activeRevisionKey != 'white')
        'activeRevisionKey': doc.activeRevisionKey,
      if (doc.revisionDate.isNotEmpty) 'revisionDate': doc.revisionDate,
      if (elementRevisions.isNotEmpty) 'elementRevisions': elementRevisions,
    };

    final targetPath = p.join(dir.path, '$snapId.json');
    final tmpFile = File('$targetPath.tmp');
    await tmpFile.writeAsString(jsonEncode(payload), flush: true);
    await tmpFile.rename(targetPath);

    return DraftSnapshot(
      id: snapId,
      label: cleanLabel,
      createdAt: now,
      pageCount: pageCount,
      sceneCount: sceneCount,
      fountainContent: content,
      lockedPageIndices: lockedPageIndices,
      activeRevisionKey: doc.activeRevisionKey,
      revisionDate: doc.revisionDate,
      elementRevisions: elementRevisions,
    );
  }

  Future<List<DraftSnapshot>> listSnapshots(ScreenplayDocument doc) async {
    final dir = await _bucketDir(doc);
    if (!await dir.exists()) return const [];

    final snapshots = <DraftSnapshot>[];
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final decoded = jsonDecode(await entity.readAsString());
        if (decoded is! JsonMap) continue;
        final id = decoded['id'] as String? ?? '';
        final content = decoded['fountainContent'] as String? ?? '';
        if (id.isEmpty || content.isEmpty) continue;
        final createdMs = (decoded['createdAtMs'] as num?)?.toInt() ?? 0;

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
          DraftSnapshot(
            id: id,
            label: decoded['label'] as String? ?? 'Draft Checkpoint',
            createdAt: DateTime.fromMillisecondsSinceEpoch(createdMs, isUtc: true)
                .toLocal(),
            pageCount: (decoded['pageCount'] as num?)?.toInt() ?? 1,
            sceneCount: (decoded['sceneCount'] as num?)?.toInt() ?? 0,
            fountainContent: content,
            lockedPageIndices: indices,
            activeRevisionKey: decoded['activeRevisionKey'] as String? ?? 'white',
            revisionDate: decoded['revisionDate'] as String? ?? '',
            elementRevisions: revs,
          ),
        );
      } catch (_) {
        // Skip malformed snapshot entries
      }
    }

    snapshots.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return snapshots;
  }

  ScreenplayDocument restoreSnapshot(
    DraftSnapshot snapshot,
    ScreenplayDocument currentDoc,
  ) {
    final parsed = FountainParser.parseDocument(
      id: currentDoc.id,
      rawText: snapshot.fountainContent,
      filePath: currentDoc.filePath,
      lastModified: DateTime.now(),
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

  Future<void> deleteSnapshot(ScreenplayDocument doc, String snapshotId) async {
    final dir = await _bucketDir(doc);
    final file = File(p.join(dir.path, '$snapshotId.json'));
    if (await file.exists()) {
      await file.delete();
    }
  }
}
