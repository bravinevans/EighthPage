import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';

import 'licensing/license_service.dart';
import 'models/recent_project.dart';
import 'models/screenplay_document.dart';
import 'pagination/wga_paginator.dart';
import 'screens/hub_screen.dart';
import 'screens/studio_screen.dart';
import 'services/autosave_service.dart';
import 'services/snapshot_service.dart';
import 'storage/recent_projects_store.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const EighthPageApp());
}

class EighthPageApp extends StatefulWidget {
  const EighthPageApp({super.key});

  @override
  State<EighthPageApp> createState() => _EighthPageAppState();
}

class _EighthPageAppState extends State<EighthPageApp>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final RecentProjectsStore _recentProjectsStore = RecentProjectsStore();
  final LicenseService _licenseService = LicenseService();
  final AutosaveService _autosaveService = AutosaveService();
  final SnapshotService _snapshotService = SnapshotService();
  final List<ScreenplayDocument> _openDocuments = <ScreenplayDocument>[];
  int _activeIndex = 0;
  bool _showingHub = true;
  bool _exitPromptOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    final dirtyDocs = _openDocuments.where((d) => d.isDirty).toList();
    if (dirtyDocs.isEmpty) {
      for (final doc in _openDocuments) {
        await _autosaveService.clearSnapshot(doc.id);
        final fp = doc.filePath;
        if (fp != null && fp.trim().isNotEmpty) {
          await _autosaveService.clearSnapshotsForPath(fp);
        }
      }
      return AppExitResponse.exit;
    }

    final ctx = _navigatorKey.currentContext;
    if (ctx == null || _exitPromptOpen) {
      return AppExitResponse.cancel;
    }
    _exitPromptOpen = true;
    try {
      final count = dirtyDocs.length;
      final label = count == 1
          ? '"${dirtyDocs.first.displayTitle}" has unsaved changes.'
          : '$count open scripts have unsaved changes.';
      final exitWithoutSaving = await showDialog<bool>(
        context: ctx,
        barrierDismissible: false,
        builder: (dialogCtx) => AlertDialog(
          backgroundColor: EighthPageColors.panelSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(4),
            side: const BorderSide(color: EighthPageColors.border, width: 1),
          ),
          title: const Text(
            'Unsaved Changes',
            style: TextStyle(
              color: EighthPageColors.primaryText,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: SizedBox(
            width: 380,
            child: Text(
              '$label Exit and discard unsaved changes, or cancel to return and save?',
              style: const TextStyle(
                color: EighthPageColors.secondaryText,
                fontSize: 12.5,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Exit Without Saving'),
            ),
          ],
        ),
      );
      if (exitWithoutSaving != true) {
        return AppExitResponse.cancel;
      }
      for (final doc in _openDocuments) {
        await _autosaveService.clearSnapshot(doc.id);
        final fp = doc.filePath;
        if (fp != null && fp.trim().isNotEmpty) {
          await _autosaveService.clearSnapshotsForPath(fp);
        }
      }
      return AppExitResponse.exit;
    } finally {
      _exitPromptOpen = false;
    }
  }

  void _handleOpenDocument(ScreenplayDocument doc) {
    final existingIdx = _openDocuments.indexWhere(
      (d) =>
          (d.filePath != null && d.filePath == doc.filePath) ||
          d.id == doc.id,
    );
    setState(() {
      if (existingIdx >= 0) {
        _openDocuments[existingIdx] = doc;
        _activeIndex = existingIdx;
      } else {
        _openDocuments.add(doc);
        _activeIndex = _openDocuments.length - 1;
      }
      _showingHub = false;
    });
  }

  void _handleDocumentCreated(ScreenplayDocument doc) {
    final existingIdx = _openDocuments.indexWhere(
      (d) =>
          (d.filePath != null && d.filePath == doc.filePath) ||
          d.id == doc.id,
    );
    if (existingIdx >= 0) {
      _openDocuments[existingIdx] = doc;
      _activeIndex = existingIdx;
    } else {
      _openDocuments.add(doc);
      _activeIndex = _openDocuments.length - 1;
    }
  }

  void _handleDocumentDeleted(String filePath) {
    final removeIdx = _openDocuments.indexWhere((d) => d.filePath == filePath);
    if (removeIdx < 0) return;
    setState(() {
      _openDocuments.removeAt(removeIdx);
      if (_openDocuments.isEmpty) {
        _activeIndex = 0;
      } else if (_activeIndex >= _openDocuments.length) {
        _activeIndex = _openDocuments.length - 1;
      }
    });
  }

  void _handleTabsChanged(List<ScreenplayDocument> docs, int activeIndex) {
    _openDocuments
      ..clear()
      ..addAll(docs);
    _activeIndex = docs.isEmpty
        ? 0
        : activeIndex.clamp(0, docs.length - 1);
  }

  Future<void> _handleDocumentSaved(ScreenplayDocument doc) async {
    if (doc.filePath == null) return;
    final pages = WgaPaginator.paginate(doc.elements, paperSize: doc.paperSize).totalPages;
    await _recentProjectsStore.upsert(
      RecentProject(
        filePath: doc.filePath!,
        title: doc.displayTitle,
        lastOpenedAt: DateTime.now(),
        pageCount: pages,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'EighthPage',
      debugShowCheckedModeBanner: false,
      theme: EighthPageTheme.darkTheme,
      home: _showingHub || _openDocuments.isEmpty
          ? HubScreen(
              recentProjectsStore: _recentProjectsStore,
              licenseService: _licenseService,
              autosaveService: _autosaveService,
              snapshotService: _snapshotService,
              openDocumentIds: _openDocuments.map((d) => d.id).toSet(),
              onOpenDocument: _handleOpenDocument,
              onDocumentDeleted: _handleDocumentDeleted,
            )
          : StudioScreen(
              initialDocuments: _openDocuments,
              activeIndex: _activeIndex,
              licenseService: _licenseService,
              autosaveService: _autosaveService,
              snapshotService: _snapshotService,
              recentProjectsStore: _recentProjectsStore,
              onReturnToHub: () => setState(() => _showingHub = true),
              onDocumentSaved: _handleDocumentSaved,
              onDocumentCreated: _handleDocumentCreated,
              onTabsChanged: _handleTabsChanged,
            ),
    );
  }
}
