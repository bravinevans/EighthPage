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

enum SnapshotDiffKind { added, removed, modified, unchanged }

class SnapshotDiffEntry {
  const SnapshotDiffEntry({
    required this.kind,
    this.beforeText,
    this.afterText,
    this.beforeType,
    this.afterType,
    this.beforeIndex,
    this.afterIndex,
  });

  final SnapshotDiffKind kind;
  final String? beforeText;
  final String? afterText;
  final ScreenplayElementType? beforeType;
  final ScreenplayElementType? afterType;
  final int? beforeIndex;
  final int? afterIndex;

  String get typeLabel {
    final before = beforeType != null ? _labelForType(beforeType!) : null;
    final after = afterType != null ? _labelForType(afterType!) : null;
    if (before != null && after != null && before != after) {
      return '$before -> $after';
    }
    return after ?? before ?? 'BLOCK';
  }

  static String _labelForType(ScreenplayElementType type) {
    return switch (type) {
      ScreenplayElementType.sceneHeading => 'SCENE',
      ScreenplayElementType.action => 'ACTION',
      ScreenplayElementType.character => 'CHARACTER',
      ScreenplayElementType.parenthetical => 'PAREN',
      ScreenplayElementType.dialogue => 'DIALOGUE',
      ScreenplayElementType.transition => 'TRANSITION',
      ScreenplayElementType.centered => 'CENTERED',
      _ => type.name.toUpperCase(),
    };
  }
}

class SnapshotDiffResult {
  const SnapshotDiffResult({
    required this.baseLabel,
    required this.basePageCount,
    required this.currentPageCount,
    required this.baseSceneCount,
    required this.currentSceneCount,
    required this.addedCount,
    required this.removedCount,
    required this.modifiedCount,
    required this.entries,
  });

  final String baseLabel;
  final int basePageCount;
  final int currentPageCount;
  final int baseSceneCount;
  final int currentSceneCount;
  final int addedCount;
  final int removedCount;
  final int modifiedCount;
  final List<SnapshotDiffEntry> entries;

  bool get hasChanges =>
      addedCount > 0 || removedCount > 0 || modifiedCount > 0;
  int get pageDelta => currentPageCount - basePageCount;
  int get sceneDelta => currentSceneCount - baseSceneCount;
}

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

  SnapshotDiffResult diffSnapshot(
    DraftSnapshot snapshot,
    ScreenplayDocument currentDoc, {
    int? currentPageCount,
  }) {
    final baseDoc = FountainParser.parseDocument(
      id: '__diff_base__',
      rawText: snapshot.fountainContent,
      filePath: currentDoc.filePath,
      lastModified: snapshot.createdAt,
    );
    final oldEls = baseDoc.elements;
    final newEls = currentDoc.elements;

    final resolvedCurrentPages = currentPageCount ??
        WgaPaginator.paginate(
          newEls,
          lockedPageAnchors: currentDoc.lockedPageAnchors,
          paperSize: currentDoc.paperSize,
        ).totalPages;
    final currentScenes = newEls
        .where((e) => e.type == ScreenplayElementType.sceneHeading)
        .length;

    final rawOps = _alignElements(oldEls, newEls, 0, oldEls.length, 0, newEls.length);
    final entries = <SnapshotDiffEntry>[];
    final removedBuf = <int>[];
    final addedBuf = <int>[];
    int addedCount = 0;
    int removedCount = 0;
    int modifiedCount = 0;

    void flushBuffers() {
      final paired = removedBuf.length < addedBuf.length
          ? removedBuf.length
          : addedBuf.length;
      for (var k = 0; k < paired; k++) {
        final oi = removedBuf[k];
        final ni = addedBuf[k];
        final before = oldEls[oi];
        final after = newEls[ni];
        entries.add(
          SnapshotDiffEntry(
            kind: SnapshotDiffKind.modified,
            beforeText: before.text,
            afterText: after.text,
            beforeType: before.type,
            afterType: after.type,
            beforeIndex: oi,
            afterIndex: ni,
          ),
        );
        modifiedCount++;
      }
      for (var k = paired; k < removedBuf.length; k++) {
        final oi = removedBuf[k];
        final before = oldEls[oi];
        entries.add(
          SnapshotDiffEntry(
            kind: SnapshotDiffKind.removed,
            beforeText: before.text,
            beforeType: before.type,
            beforeIndex: oi,
          ),
        );
        removedCount++;
      }
      for (var k = paired; k < addedBuf.length; k++) {
        final ni = addedBuf[k];
        final after = newEls[ni];
        entries.add(
          SnapshotDiffEntry(
            kind: SnapshotDiffKind.added,
            afterText: after.text,
            afterType: after.type,
            afterIndex: ni,
          ),
        );
        addedCount++;
      }
      removedBuf.clear();
      addedBuf.clear();
    }

    for (final op in rawOps) {
      if (op.oldIdx != null && op.newIdx != null) {
        flushBuffers();
        final el = newEls[op.newIdx!];
        entries.add(
          SnapshotDiffEntry(
            kind: SnapshotDiffKind.unchanged,
            beforeText: el.text,
            afterText: el.text,
            beforeType: el.type,
            afterType: el.type,
            beforeIndex: op.oldIdx,
            afterIndex: op.newIdx,
          ),
        );
      } else if (op.oldIdx != null) {
        removedBuf.add(op.oldIdx!);
      } else if (op.newIdx != null) {
        addedBuf.add(op.newIdx!);
      }
    }
    flushBuffers();

    return SnapshotDiffResult(
      baseLabel: snapshot.label,
      basePageCount: snapshot.pageCount,
      currentPageCount: resolvedCurrentPages,
      baseSceneCount: snapshot.sceneCount,
      currentSceneCount: currentScenes,
      addedCount: addedCount,
      removedCount: removedCount,
      modifiedCount: modifiedCount,
      entries: entries,
    );
  }

  static bool _sameElement(ScreenplayElement a, ScreenplayElement b) =>
      a.type == b.type && a.text == b.text;

  static String _elementKey(ScreenplayElement el) => '${el.type.name}\x00${el.text}';

  static List<({int? oldIdx, int? newIdx})> _alignElements(
    List<ScreenplayElement> oldEls,
    List<ScreenplayElement> newEls,
    int oldStart,
    int oldEnd,
    int newStart,
    int newEnd,
  ) {
    final ops = <({int? oldIdx, int? newIdx})>[];

    var os = oldStart;
    var ns = newStart;
    while (os < oldEnd && ns < newEnd && _sameElement(oldEls[os], newEls[ns])) {
      ops.add((oldIdx: os, newIdx: ns));
      os++;
      ns++;
    }

    var oe = oldEnd;
    var ne = newEnd;
    final suffix = <({int? oldIdx, int? newIdx})>[];
    while (oe > os && ne > ns && _sameElement(oldEls[oe - 1], newEls[ne - 1])) {
      oe--;
      ne--;
      suffix.add((oldIdx: oe, newIdx: ne));
    }

    if (os == oe) {
      for (var j = ns; j < ne; j++) {
        ops.add((oldIdx: null, newIdx: j));
      }
    } else if (ns == ne) {
      for (var i = os; i < oe; i++) {
        ops.add((oldIdx: i, newIdx: null));
      }
    } else {
      final anchors = _patienceAnchors(oldEls, newEls, os, oe, ns, ne);
      if (anchors.isNotEmpty) {
        var prevO = os;
        var prevN = ns;
        for (final a in anchors) {
          ops.addAll(_alignElements(oldEls, newEls, prevO, a.oldIdx, prevN, a.newIdx));
          ops.add((oldIdx: a.oldIdx, newIdx: a.newIdx));
          prevO = a.oldIdx + 1;
          prevN = a.newIdx + 1;
        }
        ops.addAll(_alignElements(oldEls, newEls, prevO, oe, prevN, ne));
      } else {
        final m = oe - os;
        final n = ne - ns;
        if (m * n <= 250000) {
          ops.addAll(_lcsAlign(oldEls, newEls, os, oe, ns, ne));
        } else {
          for (var i = os; i < oe; i++) {
            ops.add((oldIdx: i, newIdx: null));
          }
          for (var j = ns; j < ne; j++) {
            ops.add((oldIdx: null, newIdx: j));
          }
        }
      }
    }

    for (var k = suffix.length - 1; k >= 0; k--) {
      ops.add(suffix[k]);
    }
    return ops;
  }

  static List<({int oldIdx, int newIdx})> _patienceAnchors(
    List<ScreenplayElement> oldEls,
    List<ScreenplayElement> newEls,
    int os,
    int oe,
    int ns,
    int ne,
  ) {
    final oldPos = <String, int>{};
    for (var i = os; i < oe; i++) {
      final k = _elementKey(oldEls[i]);
      oldPos[k] = oldPos.containsKey(k) ? -1 : i;
    }

    final newPos = <String, int>{};
    for (var j = ns; j < ne; j++) {
      final k = _elementKey(newEls[j]);
      newPos[k] = newPos.containsKey(k) ? -1 : j;
    }

    final pairs = <({int oldIdx, int newIdx})>[];
    for (final entry in oldPos.entries) {
      if (entry.value < 0) continue;
      final nj = newPos[entry.key];
      if (nj != null && nj >= 0) {
        pairs.add((oldIdx: entry.value, newIdx: nj));
      }
    }
    if (pairs.isEmpty) return const [];
    pairs.sort((a, b) => a.oldIdx.compareTo(b.oldIdx));

    final tails = <int>[];
    final prev = List<int>.filled(pairs.length, -1);
    for (var idx = 0; idx < pairs.length; idx++) {
      final val = pairs[idx].newIdx;
      var lo = 0;
      var hi = tails.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (pairs[tails[mid]].newIdx < val) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      if (lo > 0) prev[idx] = tails[lo - 1];
      if (lo == tails.length) {
        tails.add(idx);
      } else {
        tails[lo] = idx;
      }
    }

    final lis = <({int oldIdx, int newIdx})>[];
    var cur = tails.last;
    while (cur >= 0) {
      lis.add(pairs[cur]);
      cur = prev[cur];
    }
    return lis.reversed.toList();
  }

  static List<({int? oldIdx, int? newIdx})> _lcsAlign(
    List<ScreenplayElement> oldEls,
    List<ScreenplayElement> newEls,
    int os,
    int oe,
    int ns,
    int ne,
  ) {
    final m = oe - os;
    final n = ne - ns;
    final dp = List.generate(m + 1, (_) => List<int>.filled(n + 1, 0));

    for (var i = m - 1; i >= 0; i--) {
      for (var j = n - 1; j >= 0; j--) {
        if (_sameElement(oldEls[os + i], newEls[ns + j])) {
          dp[i][j] = dp[i + 1][j + 1] + 1;
        } else {
          final down = dp[i + 1][j];
          final right = dp[i][j + 1];
          dp[i][j] = down >= right ? down : right;
        }
      }
    }

    final ops = <({int? oldIdx, int? newIdx})>[];
    var i = 0;
    var j = 0;
    while (i < m && j < n) {
      if (_sameElement(oldEls[os + i], newEls[ns + j])) {
        ops.add((oldIdx: os + i, newIdx: ns + j));
        i++;
        j++;
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        ops.add((oldIdx: os + i, newIdx: null));
        i++;
      } else {
        ops.add((oldIdx: null, newIdx: ns + j));
        j++;
      }
    }
    while (i < m) {
      ops.add((oldIdx: os + i, newIdx: null));
      i++;
    }
    while (j < n) {
      ops.add((oldIdx: null, newIdx: ns + j));
      j++;
    }
    return ops;
  }
}
