import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/recent_project.dart';

class RecentProjectsStore {
  RecentProjectsStore({this.overrideDirectory});

  final Directory? overrideDirectory;
  static const String _storeFileName = 'recent_projects.json';
  static const int _maxEntries = 30;

  Future<File> _getStoreFile() async {
    final override = overrideDirectory;
    final supportDir = override ?? await getApplicationSupportDirectory();
    if (!await supportDir.exists()) {
      await supportDir.create(recursive: true);
    }
    final target = File(p.join(supportDir.path, _storeFileName));
    if (override == null && !await target.exists()) {
      final legacy = File(
        p.join(
          supportDir.parent.path,
          'io.github.bravinevans.draftline',
          _storeFileName,
        ),
      );
      if (await legacy.exists()) {
        await legacy.copy(target.path);
      }
    }
    return target;
  }

  Future<Directory> defaultProjectsDirectory() async {
    Directory baseDocs;
    try {
      baseDocs = await getApplicationDocumentsDirectory();
    } catch (_) {
      final home = Platform.environment['HOME'] ??
          Platform.environment['USERPROFILE'] ??
          Directory.current.path;
      baseDocs = Directory(p.join(home, 'Documents'));
    }
    final draftLineDir = Directory(p.join(baseDocs.path, 'EighthPage'));
    if (!await draftLineDir.exists()) {
      await draftLineDir.create(recursive: true);
    }
    return draftLineDir;
  }

  Future<List<RecentProject>> load() async {
    try {
      final file = await _getStoreFile();
      if (!await file.exists()) return const [];
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final items = <RecentProject>[];
      for (final entry in decoded) {
        if (entry is Map<String, dynamic>) {
          final parsed = RecentProject.fromJson(entry);
          if (parsed.filePath.trim().isNotEmpty) {
            items.add(parsed);
          }
        }
      }
      items.sort((a, b) => b.lastOpenedAt.compareTo(a.lastOpenedAt));
      return items;
    } catch (_) {
      return const [];
    }
  }

  Future<List<RecentProject>> upsert(RecentProject entry) async {
    final current = await load();
    final updated = <RecentProject>[
      entry,
      ...current.where((e) => e.filePath != entry.filePath),
    ];
    if (updated.length > _maxEntries) {
      updated.removeRange(_maxEntries, updated.length);
    }
    await _save(updated);
    return updated;
  }

  Future<List<RecentProject>> remove(String filePath) async {
    final current = await load();
    final updated = current.where((e) => e.filePath != filePath).toList();
    await _save(updated);
    return updated;
  }

  Future<({List<RecentProject> projects, int removedCount})>
      pruneMissing() async {
    final current = await load();
    final existing = <RecentProject>[];
    for (final entry in current) {
      if (await File(entry.filePath).exists()) {
        existing.add(entry);
      }
    }
    final removedCount = current.length - existing.length;
    if (removedCount > 0) {
      await _save(existing);
    }
    return (projects: existing, removedCount: removedCount);
  }

  Future<void> _save(List<RecentProject> projects) async {
    final file = await _getStoreFile();
    final tmpFile = File('${file.path}.tmp');
    final payload = const JsonEncoder.withIndent('  ')
        .convert(projects.map((e) => e.toJson()).toList());
    await tmpFile.writeAsString(payload, flush: true);
    await tmpFile.rename(file.path);
  }
}
