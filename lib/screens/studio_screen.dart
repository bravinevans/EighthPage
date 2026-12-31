import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../codecs/fdx_codec.dart';
import '../codecs/smart_text_importer.dart';
import '../export/wga_pdf_exporter.dart';
import '../licensing/license_service.dart';
import '../models/screenplay_document.dart';
import '../models/screenplay_editor_controller.dart';
import '../models/screenplay_element.dart';
import '../models/title_page_metadata.dart';
import '../pagination/wga_paginator.dart';
import '../parser/fountain_serializer.dart';
import '../services/autosave_service.dart';
import '../services/production_tools_service.dart';
import '../services/snapshot_service.dart';
import '../storage/recent_projects_store.dart';
import '../theme/app_theme.dart';
import '../widgets/beat_board_view.dart';
import '../widgets/cross_platform_file_dialog.dart';
import '../widgets/eighthpage_logo.dart';
import '../widgets/find_replace_bar.dart';
import '../widgets/new_screenplay_dialog.dart';
import '../widgets/right_inspector.dart';
import '../widgets/scene_navigator.dart';
import '../widgets/screenplay_canvas.dart';

class StudioScreen extends StatefulWidget {
  const StudioScreen({
    super.key,
    required this.initialDocuments,
    required this.activeIndex,
    required this.licenseService,
    required this.autosaveService,
    required this.snapshotService,
    this.recentProjectsStore,
    required this.onReturnToHub,
    required this.onDocumentSaved,
    this.onDocumentCreated,
    this.onTabsChanged,
  });

  final List<ScreenplayDocument> initialDocuments;
  final int activeIndex;
  final LicenseService licenseService;
  final AutosaveService autosaveService;
  final SnapshotService snapshotService;
  final RecentProjectsStore? recentProjectsStore;
  final VoidCallback onReturnToHub;
  final ValueChanged<ScreenplayDocument> onDocumentSaved;
  final ValueChanged<ScreenplayDocument>? onDocumentCreated;
  final void Function(List<ScreenplayDocument> documents, int activeIndex)?
      onTabsChanged;

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  late List<ScreenplayDocument> _openDocuments;
  late int _activeIndex;
  late ScreenplayEditorController _editorController;
  final GlobalKey<ScreenplayCanvasState> _canvasKey = GlobalKey();
  final GlobalKey<FindReplaceBarState> _findBarKey = GlobalKey();

  Timer? _autosaveTimer;
  Timer? _paginationTimer;
  late PaginationResult _pagination;
  int _lastStructureVersion = -1;
  LicenseStatus _licenseStatus = const LicenseStatus(
    isPro: false,
    daysRemaining: 30,
    isExpired: false,
  );
  List<DraftSnapshot> _snapshots = const [];

  double _zoom = 1.0;
  bool _nightPaperMode = false;
  bool _showSceneNumbers = false;
  bool _includeTitlePageInPdf = true;
  bool _onlyRevisedPagesInPdf = false;
  bool _tintRevisionPagesInPdf = false;
  bool _autoContd = true;
  bool _showSceneNavigator = true;
  bool _showBeatBoard = false;
  bool _typewriterMode = false;
  bool _showInspector = true;
  bool _showFindBar = false;
  bool _findBarShowReplace = false;
  FindSearchState _findSearchState = const FindSearchState();
  WgaRevisionColor _revisionColor = WgaRevisionColor.white;
  String _revisionDate = '';
  String _watermarkText = '';
  String _statusFlash = '';
  int? _openMenuIndex;

  ScreenplayDocument get _activeDoc => _openDocuments[_activeIndex];

  @override
  void initState() {
    super.initState();
    _openDocuments = List<ScreenplayDocument>.from(widget.initialDocuments);
    _activeIndex = widget.activeIndex.clamp(0, _openDocuments.length - 1);
    _syncActiveMetadataState();
    _initControllerForActive();
    _pagination = WgaPaginator.paginate(
      _editorController.elements,
      lockedPageAnchors: _activeDoc.lockedPageAnchors,
      paperSize: _activeDoc.paperSize,
    );
    _lastStructureVersion = _editorController.structureVersion;
    _loadLicense();
    _refreshSnapshots();
  }

  void _syncActiveMetadataState() {
    final rawKey = _activeDoc.activeRevisionKey != 'white'
        ? _activeDoc.activeRevisionKey
        : _activeDoc.titlePage.notes;
    _revisionColor = WgaRevisionColor.fromStorageKey(rawKey);
    _revisionDate = _activeDoc.revisionDate;
    _showSceneNumbers =
        ProductionToolsService.areScenesLocked(_activeDoc.elements);
  }

  Future<void> _loadLicense() async {
    final status = await widget.licenseService.evaluate();
    if (!mounted) return;
    setState(() => _licenseStatus = status);
  }

  Future<void> _refreshSnapshots() async {
    final list = await widget.snapshotService.listSnapshots(_activeDoc);
    if (!mounted) return;
    setState(() => _snapshots = list);
  }

  void _initControllerForActive() {
    _editorController = ScreenplayEditorController(
      elements: _activeDoc.elements,
      autoContdEnabled: _autoContd,
      activeRevisionKey: _revisionColor.name,
    )..addListener(_onEditorMutated);
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    _paginationTimer?.cancel();
    _editorController.removeListener(_onEditorMutated);
    _editorController.dispose();
    super.dispose();
  }

  Future<void> _flushAutosaveNow() async {
    _autosaveTimer?.cancel();
    final snapshotDoc = _activeDoc.copyWith(
      elements: _editorController.elements,
    );
    if (!snapshotDoc.isDirty) {
      await widget.autosaveService.clearSnapshot(snapshotDoc.id);
      return;
    }
    await widget.autosaveService.writeSnapshot(snapshotDoc);
  }

  Future<void> _returnToHub() async {
    _openDocuments[_activeIndex] = _activeDoc.copyWith(
      elements: _editorController.elements,
    );
    await _flushAutosaveNow();
    widget.onTabsChanged?.call(
      List<ScreenplayDocument>.from(_openDocuments),
      _activeIndex,
    );
    if (mounted) widget.onReturnToHub();
  }

  void _scheduleAutosave() {
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(seconds: 2), () async {
      if (!mounted) return;
      await _flushAutosaveNow();
    });
  }

  void _schedulePaginationRefresh() {
    _paginationTimer?.cancel();
    _paginationTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted) return;
      setState(() {
        _pagination = WgaPaginator.paginate(
          _editorController.elements,
          lockedPageAnchors: _activeDoc.lockedPageAnchors,
          paperSize: _activeDoc.paperSize,
        );
      });
    });
  }

  void _onEditorMutated() {
    final wasDirty = _activeDoc.isDirty;
    final updated = _activeDoc.copyWith(
      elements: _editorController.elements,
      isDirty: true,
    );
    _openDocuments[_activeIndex] = updated;
    _scheduleAutosave();

    final structVer = _editorController.structureVersion;
    if (structVer != _lastStructureVersion) {
      _lastStructureVersion = structVer;
      _paginationTimer?.cancel();
      setState(() {
        _pagination = WgaPaginator.paginate(
          _editorController.elements,
          lockedPageAnchors: _activeDoc.lockedPageAnchors,
          paperSize: _activeDoc.paperSize,
        );
      });
    } else {
      if (!wasDirty) {
        setState(() {});
      }
      _schedulePaginationRefresh();
    }
  }

  void _onPaperSizeChanged(ScreenplayPaperSize next) {
    if (_activeDoc.paperSize == next) return;
    final updated = _activeDoc.copyWith(
      paperSize: next,
      elements: _editorController.elements,
      isDirty: true,
    );
    setState(() {
      _openDocuments[_activeIndex] = updated;
      _pagination = WgaPaginator.paginate(
        _editorController.elements,
        lockedPageAnchors: updated.lockedPageAnchors,
        paperSize: next,
      );
    });
    _scheduleAutosave();
    _flashStatus('Paper size: ${next.label} (${next.linesPerPage} lines/page)');
  }

  void _onTitlePageChanged(TitlePageMetadata nextMeta) {
    final updated = _activeDoc.copyWith(
      titlePage: nextMeta,
      elements: _editorController.elements,
      isDirty: true,
    );
    setState(() {
      _openDocuments[_activeIndex] = updated;
    });
    _scheduleAutosave();
  }

  void _onRevisionColorChanged(WgaRevisionColor color) {
    final tp = _activeDoc.titlePage;
    final updatedMeta = TitlePageMetadata(
      title: tp.title,
      credit: tp.credit,
      author: tp.author,
      source: tp.source,
      draftDate: tp.draftDate,
      contact: tp.contact,
      copyright: tp.copyright,
      notes: color.name,
    );
    final nextDate =
        (color != WgaRevisionColor.white && _revisionDate.trim().isEmpty)
            ? ProductionToolsService.formatTodayShortDate()
            : _revisionDate;
    _editorController.activeRevisionKey = color.name;
    setState(() {
      _revisionColor = color;
      _revisionDate = nextDate;
      _openDocuments[_activeIndex] = _activeDoc.copyWith(
        titlePage: updatedMeta,
        elements: _editorController.elements,
        activeRevisionKey: color.name,
        revisionDate: nextDate,
        isDirty: true,
      );
    });
    _scheduleAutosave();
    _flashStatus('Draft: ${color.label}');
  }

  void _onRevisionDateChanged(String nextDate) {
    setState(() {
      _revisionDate = nextDate;
      _openDocuments[_activeIndex] = _activeDoc.copyWith(
        elements: _editorController.elements,
        revisionDate: nextDate,
        isDirty: true,
      );
    });
    _scheduleAutosave();
  }

  void _clearAllRevisions() {
    _editorController.clearAllRevisions();
    _flashStatus('Cleared all revision marks');
  }

  void _lockPages() {
    final basePagination = WgaPaginator.paginate(_editorController.elements, paperSize: _activeDoc.paperSize);
    final anchors = ProductionToolsService.buildLockedPageAnchors(
      basePagination,
    );
    final updated = _activeDoc.copyWith(
      elements: _editorController.elements,
      lockedPageAnchors: anchors,
      isDirty: true,
    );
    setState(() {
      _openDocuments[_activeIndex] = updated;
      _pagination = WgaPaginator.paginate(
        _editorController.elements,
        lockedPageAnchors: anchors,
        paperSize: _activeDoc.paperSize,
      );
    });
    _scheduleAutosave();
    _flashStatus('Page numbers locked (A-pages active)');
  }

  void _unlockPages() {
    final updated = _activeDoc.copyWith(
      elements: _editorController.elements,
      lockedPageAnchors: const <String, String>{},
      isDirty: true,
    );
    setState(() {
      _openDocuments[_activeIndex] = updated;
      _pagination = WgaPaginator.paginate(_editorController.elements, paperSize: _activeDoc.paperSize);
    });
    _scheduleAutosave();
    _flashStatus('Page numbers unlocked');
  }

  Future<void> _createNewScreenplay() async {
    final store = widget.recentProjectsStore ?? RecentProjectsStore();
    final created = await showAndCreateNewScreenplay(
      context,
      recentProjectsStore: store,
    );
    if (created == null || !mounted) return;
    _openDocuments[_activeIndex] = _activeDoc.copyWith(
      elements: _editorController.elements,
    );
    if (_activeDoc.isDirty) {
      await _flushAutosaveNow();
    } else {
      _autosaveTimer?.cancel();
    }
    _paginationTimer?.cancel();
    if (!mounted) return;
    _editorController.removeListener(_onEditorMutated);
    _editorController.dispose();
    setState(() {
      _openDocuments.add(created.doc);
      _activeIndex = _openDocuments.length - 1;
      _syncActiveMetadataState();
      _initControllerForActive();
      _pagination = WgaPaginator.paginate(
        _editorController.elements,
        lockedPageAnchors: _activeDoc.lockedPageAnchors,
        paperSize: _activeDoc.paperSize,
      );
      _lastStructureVersion = _editorController.structureVersion;
    });
    widget.onDocumentCreated?.call(created.doc);
    _refreshSnapshots();
    _flashStatus('Created ${created.doc.displayTitle}');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _canvasKey.currentState?.focusCurrentElement();
      }
    });
  }

  Future<void> _switchTab(int index) async {
    if (index == _activeIndex || index < 0 || index >= _openDocuments.length) {
      return;
    }
    _openDocuments[_activeIndex] = _activeDoc.copyWith(
      elements: _editorController.elements,
    );
    if (_activeDoc.isDirty) {
      await _flushAutosaveNow();
    } else {
      _autosaveTimer?.cancel();
    }
    if (!mounted) return;
    _editorController.removeListener(_onEditorMutated);
    _editorController.dispose();
    setState(() {
      _activeIndex = index;
      _syncActiveMetadataState();
      _initControllerForActive();
      _pagination = WgaPaginator.paginate(
          _editorController.elements,
          lockedPageAnchors: _activeDoc.lockedPageAnchors,
          paperSize: _activeDoc.paperSize,
        );
      _lastStructureVersion = _editorController.structureVersion;
    });
    _refreshSnapshots();
    _canvasKey.currentState?.focusCurrentElement();
  }

  Future<void> _closeTab(int index) async {
    if (index < 0 || index >= _openDocuments.length) return;
    final closing = index == _activeIndex
        ? _activeDoc.copyWith(elements: _editorController.elements)
        : _openDocuments[index];

    if (closing.isDirty) {
      final choice = await showDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (ctx) => AlertDialog(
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
            width: 360,
            child: Text(
              'Save changes to "${closing.displayTitle}" before closing?',
              style: const TextStyle(
                color: EighthPageColors.secondaryText,
                fontSize: 12.5,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text("Don't Save"),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      if (choice) {
        final didSave = await _saveDocumentAtIndex(index);
        if (!didSave || !mounted) return;
      } else {
        if (index == _activeIndex) _autosaveTimer?.cancel();
        await widget.autosaveService.clearSnapshot(closing.id);
        final closePath = closing.filePath;
        if (closePath != null && closePath.trim().isNotEmpty) {
          await widget.autosaveService.clearSnapshotsForPath(closePath);
        }
      }
    } else {
      if (index == _activeIndex) _autosaveTimer?.cancel();
      await widget.autosaveService.clearSnapshot(closing.id);
      final closePath = closing.filePath;
      if (closePath != null && closePath.trim().isNotEmpty) {
        await widget.autosaveService.clearSnapshotsForPath(closePath);
      }
    }

    if (!mounted) return;
    if (_openDocuments.length <= 1) {
      _autosaveTimer?.cancel();
      _paginationTimer?.cancel();
      widget.onTabsChanged?.call(const <ScreenplayDocument>[], 0);
      widget.onReturnToHub();
      return;
    }

    final closingActive = index == _activeIndex;
    if (closingActive) {
      _autosaveTimer?.cancel();
      _paginationTimer?.cancel();
      _editorController.removeListener(_onEditorMutated);
      _editorController.dispose();
    }
    setState(() {
      _openDocuments.removeAt(index);
      if (index < _activeIndex) {
        _activeIndex -= 1;
      } else if (_activeIndex >= _openDocuments.length) {
        _activeIndex = _openDocuments.length - 1;
      }
      if (closingActive) {
        _syncActiveMetadataState();
        _initControllerForActive();
        _pagination = WgaPaginator.paginate(
          _editorController.elements,
          lockedPageAnchors: _activeDoc.lockedPageAnchors,
          paperSize: _activeDoc.paperSize,
        );
        _lastStructureVersion = _editorController.structureVersion;
      }
    });
    widget.onTabsChanged?.call(
      List<ScreenplayDocument>.from(_openDocuments),
      _activeIndex,
    );
    if (closingActive) {
      _refreshSnapshots();
      _canvasKey.currentState?.focusCurrentElement();
    }
  }

  void _flashStatus(String msg) {
    setState(() => _statusFlash = msg);
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (mounted && _statusFlash == msg) {
        setState(() => _statusFlash = '');
      }
    });
  }

  void _openFindBar({bool replace = false}) {
    if (_showFindBar) {
      _findBarKey.currentState?.focusSearch(openReplace: replace);
      return;
    }
    setState(() {
      _showFindBar = true;
      _findBarShowReplace = replace;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _findBarKey.currentState?.focusSearch(openReplace: replace);
      }
    });
  }

  void _lockScenes() {
    final locked = ProductionToolsService.lockSceneNumbers(
      _editorController.elements,
    );
    _editorController.replaceAll(locked);
    setState(() => _showSceneNumbers = true);
    _flashStatus('Scene numbers locked');
  }

  void _unlockScenes() {
    final unlocked = ProductionToolsService.unlockSceneNumbers(
      _editorController.elements,
    );
    _editorController.replaceAll(unlocked);
    setState(() => _showSceneNumbers = false);
    _flashStatus('Scene numbers unlocked');
  }

  Future<void> _createSnapshot(String label) async {
    final current = _activeDoc.copyWith(elements: _editorController.elements);
    await widget.snapshotService.createSnapshot(current, label: label);
    await _refreshSnapshots();
    _flashStatus('Checkpoint saved');
  }

  void _restoreSnapshot(DraftSnapshot snapshot) {
    final restored = widget.snapshotService.restoreSnapshot(
      snapshot,
      _activeDoc,
    );
    _editorController.replaceAll(restored.elements);
    setState(() {
      _openDocuments[_activeIndex] = restored;
      _syncActiveMetadataState();
      _pagination = WgaPaginator.paginate(
          _editorController.elements,
          lockedPageAnchors: _activeDoc.lockedPageAnchors,
          paperSize: _activeDoc.paperSize,
        );
      _lastStructureVersion = _editorController.structureVersion;
    });
    _flashStatus('Restored "${snapshot.label}"');
  }

  Future<void> _deleteSnapshot(DraftSnapshot snapshot) async {
    await widget.snapshotService.deleteSnapshot(_activeDoc, snapshot.id);
    await _refreshSnapshots();
  }

  Future<void> _openSnapshotDiffDialog(DraftSnapshot snapshot) async {
    final current = _activeDoc.copyWith(elements: _editorController.elements);
    final diff = widget.snapshotService.diffSnapshot(
      snapshot,
      current,
      currentPageCount: _pagination.totalPages,
    );
    var changesOnly = true;

    String signedDelta(int n, String unit) {
      if (n == 0) return '0 $unit';
      return '${n > 0 ? '+' : ''}$n $unit';
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final visibleRows = <({SnapshotDiffEntry? entry, int skippedCount})>[];
          if (!changesOnly) {
            for (final e in diff.entries) {
              visibleRows.add((entry: e, skippedCount: 0));
            }
          } else {
            final keep = List<bool>.filled(diff.entries.length, false);
            for (var i = 0; i < diff.entries.length; i++) {
              if (diff.entries[i].kind != SnapshotDiffKind.unchanged) {
                for (var k = i - 2; k <= i + 2; k++) {
                  if (k >= 0 && k < diff.entries.length) keep[k] = true;
                }
              }
            }
            var skipped = 0;
            for (var i = 0; i < diff.entries.length; i++) {
              if (keep[i]) {
                if (skipped > 0) {
                  visibleRows.add((entry: null, skippedCount: skipped));
                  skipped = 0;
                }
                visibleRows.add((entry: diff.entries[i], skippedCount: 0));
              } else {
                skipped++;
              }
            }
            if (skipped > 0) {
              visibleRows.add((entry: null, skippedCount: skipped));
            }
          }

          return Dialog(
            backgroundColor: EighthPageColors.panelSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(6),
              side: const BorderSide(color: EighthPageColors.border, width: 1),
            ),
            child: SizedBox(
              width: 780,
              height: 560,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: EighthPageColors.border,
                          width: 1,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'DIFF: "${snapshot.label}" -> Current Draft',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: EighthPageColors.primaryText,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${signedDelta(diff.pageDelta, 'pg')} • '
                                '${signedDelta(diff.sceneDelta, 'sc')} • '
                                '+${diff.addedCount} added • '
                                '-${diff.removedCount} removed • '
                                '~${diff.modifiedCount} modified',
                                style: const TextStyle(
                                  color: EighthPageColors.mutedText,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              setDialogState(() => changesOnly = !changesOnly),
                          child: Text(
                            changesOnly ? 'Show All Blocks' : 'Changes Only',
                            style: const TextStyle(
                              color: EighthPageColors.primaryText,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Text(
                            '×',
                            style: TextStyle(
                              color: EighthPageColors.secondaryText,
                              fontSize: 18,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: !diff.hasChanges && changesOnly
                        ? const Center(
                            child: Text(
                              'No differences from this checkpoint.',
                              style: TextStyle(
                                color: EighthPageColors.mutedText,
                                fontSize: 12,
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: visibleRows.length,
                            itemBuilder: (context, idx) {
                              final row = visibleRows[idx];
                              final entry = row.entry;
                              if (entry == null) {
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  child: Text(
                                    '··· ${row.skippedCount} unchanged block${row.skippedCount == 1 ? '' : 's'} ···',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: EighthPageColors.mutedText,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                );
                              }

                              final (accent, badge) = switch (entry.kind) {
                                SnapshotDiffKind.added => (
                                    const Color(0xFF4ADE80),
                                    'ADD',
                                  ),
                                SnapshotDiffKind.removed => (
                                    const Color(0xFFFB7185),
                                    'DEL',
                                  ),
                                SnapshotDiffKind.modified => (
                                    const Color(0xFFD97706),
                                    'MOD',
                                  ),
                                SnapshotDiffKind.unchanged => (
                                    EighthPageColors.border,
                                    '=',
                                  ),
                              };

                              return Container(
                                margin: const EdgeInsets.only(bottom: 4),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: entry.kind == SnapshotDiffKind.unchanged
                                      ? EighthPageColors.panelSurface
                                      : EighthPageColors.elevatedSurface,
                                  borderRadius: BorderRadius.circular(3),
                                  border: Border(
                                    left: BorderSide(color: accent, width: 3),
                                    top: const BorderSide(
                                      color: EighthPageColors.border,
                                      width: 0.5,
                                    ),
                                    right: const BorderSide(
                                      color: EighthPageColors.border,
                                      width: 0.5,
                                    ),
                                    bottom: const BorderSide(
                                      color: EighthPageColors.border,
                                      width: 0.5,
                                    ),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          badge,
                                          style: TextStyle(
                                            color: entry.kind ==
                                                    SnapshotDiffKind.unchanged
                                                ? EighthPageColors.mutedText
                                                : accent,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.6,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          entry.typeLabel,
                                          style: const TextStyle(
                                            color: EighthPageColors.mutedText,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (entry.kind == SnapshotDiffKind.modified) ...[
                                      const SizedBox(height: 3),
                                      Text(
                                        '- ${entry.beforeText ?? ''}',
                                        style: const TextStyle(
                                          color: Color(0xFFFB7185),
                                          fontSize: 11.5,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '+ ${entry.afterText ?? ''}',
                                        style: const TextStyle(
                                          color: Color(0xFF4ADE80),
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ] else ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        entry.kind == SnapshotDiffKind.removed
                                            ? entry.beforeText ?? ''
                                            : entry.afterText ?? '',
                                        style: TextStyle(
                                          color: entry.kind ==
                                                  SnapshotDiffKind.unchanged
                                              ? EighthPageColors.secondaryText
                                              : EighthPageColors.primaryText,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _fileStemFor(String title) {
    final raw = title
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return raw.isEmpty ? 'screenplay' : raw;
  }

  String _baseFileStem() => _fileStemFor(_activeDoc.displayTitle);

  Future<void> _saveActiveDocument() async {
    await _saveDocumentAtIndex(_activeIndex);
  }

  Future<bool> _saveDocumentAtIndex(int index) async {
    final isActive = index == _activeIndex;
    if (isActive) {
      _autosaveTimer?.cancel();
    }
    var doc = isActive
        ? _activeDoc.copyWith(elements: _editorController.elements)
        : _openDocuments[index];
    var path = doc.filePath;

    if (path == null ||
        path.isEmpty ||
        !path.toLowerCase().endsWith('.fountain')) {
      final pickedPath = await CrossPlatformFileDialog.saveFile(
        context,
        dialogTitle: (path == null || path.isEmpty)
            ? 'Save Screenplay'
            : 'Save Copy as .fountain',
        fileName: '${_fileStemFor(doc.displayTitle)}.fountain',
        bytes: Uint8List.fromList(
          utf8.encode(FountainSerializer.serialize(doc)),
        ),
      );
      if (pickedPath == null || pickedPath.isEmpty) return false;
      path = pickedPath;
      doc = doc.copyWith(filePath: path);
    } else {
      final serialized = FountainSerializer.serialize(doc);
      final tmp = File('$path.tmp');
      await tmp.writeAsString(serialized, flush: true);
      await tmp.rename(path);
    }

    await widget.autosaveService.clearSnapshot(doc.id);
    final savedPath = path;
    if (savedPath.isNotEmpty) {
      await widget.autosaveService.clearSnapshotsForPath(savedPath);
    }
    final saved = doc.copyWith(
      isDirty: false,
      lastModified: DateTime.now(),
    );
    if (!mounted) return true;
    setState(() {
      _openDocuments[index] = saved;
    });
    widget.onDocumentSaved(saved);
    widget.onTabsChanged?.call(
      List<ScreenplayDocument>.from(_openDocuments),
      _activeIndex,
    );
    _flashStatus('Saved ${p.basename(path)}');
    return true;
  }

  Future<void> _exportPdf() async {
    final doc = _activeDoc.copyWith(elements: _editorController.elements);
    final bytes = await WgaPdfExporter.buildPdfBytes(
      doc,
      options: WgaPdfExportOptions(
        includeTitlePage: _includeTitlePageInPdf,
        showSceneNumbers: _showSceneNumbers,
        watermarkText: _watermarkText,
        onlyRevisedPages: _onlyRevisedPagesInPdf,
        tintRevisionPages: _tintRevisionPagesInPdf,
      ),
    );
    if (!mounted) return;
    final outPath = await CrossPlatformFileDialog.saveFile(
      context,
      dialogTitle: 'Export Hollywood PDF',
      fileName: '${_baseFileStem()}.pdf',
      bytes: bytes,
    );
    if (outPath == null || outPath.isEmpty) return;
    _flashStatus('Exported PDF');
  }

  Future<void> _exportFountain() async {
    final doc = _activeDoc.copyWith(elements: _editorController.elements);
    final bytes = Uint8List.fromList(
      utf8.encode(FountainSerializer.serialize(doc)),
    );
    final outPath = await CrossPlatformFileDialog.saveFile(
      context,
      dialogTitle: 'Export Fountain (.fountain)',
      fileName: '${_baseFileStem()}.fountain',
      bytes: bytes,
    );
    if (outPath == null || outPath.isEmpty) return;
    _flashStatus('Exported .fountain');
  }

  Future<void> _exportFdx() async {
    final doc = _activeDoc.copyWith(elements: _editorController.elements);
    final bytes = Uint8List.fromList(utf8.encode(FdxCodec.encode(doc)));
    final outPath = await CrossPlatformFileDialog.saveFile(
      context,
      dialogTitle: 'Export Final Draft (.fdx)',
      fileName: '${_baseFileStem()}.fdx',
      bytes: bytes,
    );
    if (outPath == null || outPath.isEmpty) return;
    _flashStatus('Exported .fdx');
  }

  Future<void> _exportTxt() async {
    final doc = _activeDoc.copyWith(elements: _editorController.elements);
    final bytes = Uint8List.fromList(
      utf8.encode(SmartTextImporter.exportPlainText(doc)),
    );
    final outPath = await CrossPlatformFileDialog.saveFile(
      context,
      dialogTitle: 'Export Plain Text (.txt)',
      fileName: '${_baseFileStem()}.txt',
      bytes: bytes,
    );
    if (outPath == null || outPath.isEmpty) return;
    _flashStatus('Exported .txt');
  }

  Future<void> _exportBreakdownReport() async {
    final doc = _activeDoc.copyWith(elements: _editorController.elements);
    final pagination = WgaPaginator.paginate(
      doc.elements,
      lockedPageAnchors: doc.lockedPageAnchors,
      paperSize: doc.paperSize,
    );
    final report = ProductionToolsService.formatBreakdownText(doc, pagination);
    final bytes = Uint8List.fromList(utf8.encode(report));
    final outPath = await CrossPlatformFileDialog.saveFile(
      context,
      dialogTitle: 'Export Cast & Location Breakdown',
      fileName: '${_baseFileStem()}_breakdown.txt',
      bytes: bytes,
    );
    if (outPath == null || outPath.isEmpty) return;
    _flashStatus('Exported Breakdown');
  }

  Future<void> _exportBreakdownCsv() async {
    final doc = _activeDoc.copyWith(elements: _editorController.elements);
    final pagination = WgaPaginator.paginate(
      doc.elements,
      lockedPageAnchors: doc.lockedPageAnchors,
      paperSize: doc.paperSize,
    );
    final csv = ProductionToolsService.formatBreakdownCsv(doc, pagination);
    final bytes = Uint8List.fromList(utf8.encode(csv));
    final outPath = await CrossPlatformFileDialog.saveFile(
      context,
      dialogTitle: 'Export Scene Breakdown (.csv)',
      fileName: '${_baseFileStem()}_scene_breakdown.csv',
      bytes: bytes,
    );
    if (outPath == null || outPath.isEmpty) return;
    _flashStatus('Exported CSV Breakdown');
  }

  Future<void> _exportCastSummaryCsv() async {
    final doc = _activeDoc.copyWith(elements: _editorController.elements);
    final pagination = WgaPaginator.paginate(
      doc.elements,
      lockedPageAnchors: doc.lockedPageAnchors,
      paperSize: doc.paperSize,
    );
    final csv = ProductionToolsService.formatCastSummaryCsv(doc, pagination);
    final bytes = Uint8List.fromList(utf8.encode(csv));
    final outPath = await CrossPlatformFileDialog.saveFile(
      context,
      dialogTitle: 'Export Cast Summary (.csv)',
      fileName: '${_baseFileStem()}_cast_summary.csv',
      bytes: bytes,
    );
    if (outPath == null || outPath.isEmpty) return;
    _flashStatus('Exported Cast Summary CSV');
  }

  Future<void> _exportLocationSummaryCsv() async {
    final doc = _activeDoc.copyWith(elements: _editorController.elements);
    final pagination = WgaPaginator.paginate(
      doc.elements,
      lockedPageAnchors: doc.lockedPageAnchors,
      paperSize: doc.paperSize,
    );
    final csv =
        ProductionToolsService.formatLocationSummaryCsv(doc, pagination);
    final bytes = Uint8List.fromList(utf8.encode(csv));
    final outPath = await CrossPlatformFileDialog.saveFile(
      context,
      dialogTitle: 'Export Location Summary (.csv)',
      fileName: '${_baseFileStem()}_location_summary.csv',
      bytes: bytes,
    );
    if (outPath == null || outPath.isEmpty) return;
    _flashStatus('Exported Location Summary CSV');
  }

  Future<void> _openLicenseDialog() async {
    final keyCtrl = TextEditingController();
    String? errorMsg;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: EighthPageColors.panelSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(4),
            side: const BorderSide(color: EighthPageColors.border, width: 1),
          ),
          title: const Text(
            'EighthPage Pro License',
            style: TextStyle(
              color: EighthPageColors.primaryText,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _licenseStatus.badgeLabel,
                  style: const TextStyle(
                    color: EighthPageColors.secondaryText,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: keyCtrl,
                  maxLines: 3,
                  style: const TextStyle(
                    color: EighthPageColors.primaryText,
                    fontSize: 12,
                  ),
                  decoration: const InputDecoration(
                    hintText: 'Paste signed Ed25519 license key...',
                    filled: true,
                    fillColor: EighthPageColors.elevatedSurface,
                  ),
                ),
                if (errorMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    errorMsg!,
                    style: const TextStyle(
                      color: EighthPageColors.primaryText,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () async {
                final res = await widget.licenseService.activateLicenseKey(
                  keyCtrl.text,
                );
                if (!ctx.mounted) return;
                if (res.isPro) {
                  setState(() => _licenseStatus = res);
                  Navigator.of(ctx).pop();
                  _flashStatus('Pro Unlocked');
                } else {
                  setDialogState(() {
                    errorMsg = res.errorMessage ?? 'Invalid license key.';
                  });
                }
              },
              child: const Text('Activate'),
            ),
          ],
        ),
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 400), keyCtrl.dispose);
  }

  void _setFocusedElementType(ScreenplayElementType type) {
    _editorController.setElementType(_editorController.focusedIndex, type);
    _canvasKey.currentState?.focusCurrentElement();
  }

  void _jumpScene(int direction) {
    final els = _editorController.elements;
    if (els.isEmpty) return;
    final start = _editorController.focusedIndex;
    if (direction > 0) {
      for (int i = start + 1; i < els.length; i++) {
        if (els[i].type == ScreenplayElementType.sceneHeading) {
          _canvasKey.currentState?.scrollToElement(els[i].id);
          return;
        }
      }
    } else {
      for (int i = start - 1; i >= 0; i--) {
        if (els[i].type == ScreenplayElementType.sceneHeading) {
          _canvasKey.currentState?.scrollToElement(els[i].id);
          return;
        }
      }
    }
  }

  void _adjustZoom(double delta) {
    setState(() {
      _zoom = (_zoom + delta).clamp(0.75, 1.50);
    });
  }

  Map<ShortcutActivator, VoidCallback> _withMacMeta(
    Map<ShortcutActivator, VoidCallback> bindings,
  ) {
    final expanded = <ShortcutActivator, VoidCallback>{...bindings};
    for (final entry in bindings.entries) {
      final key = entry.key;
      if (key is SingleActivator && key.control && !key.meta) {
        expanded[SingleActivator(
          key.trigger,
          meta: true,
          shift: key.shift,
          alt: key.alt,
        )] = entry.value;
      }
    }
    return expanded;
  }

  @override
  Widget build(BuildContext context) {
    final elements = _editorController.elements;
    final pagination = _pagination;
    final totalPages = pagination.totalPages;
    final focusedId = elements.isNotEmpty
        ? elements[_editorController.focusedIndex].id
        : null;

    return CallbackShortcuts(
      bindings: _withMacMeta(<ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyN, control: true):
            _createNewScreenplay,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true):
            _saveActiveDocument,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            _openFindBar(replace: false),
        const SingleActivator(LogicalKeyboardKey.keyH, control: true): () =>
            _openFindBar(replace: true),
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () =>
            _editorController.undo(),
        const SingleActivator(
          LogicalKeyboardKey.keyZ,
          control: true,
          shift: true,
        ): () => _editorController.redo(),
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): () =>
            _editorController.redo(),
        const SingleActivator(LogicalKeyboardKey.equal, control: true): () =>
            _adjustZoom(0.10),
        const SingleActivator(
          LogicalKeyboardKey.equal,
          control: true,
          shift: true,
        ): () => _adjustZoom(0.10),
        const SingleActivator(LogicalKeyboardKey.add, control: true): () =>
            _adjustZoom(0.10),
        const SingleActivator(LogicalKeyboardKey.numpadAdd, control: true): () =>
            _adjustZoom(0.10),
        const SingleActivator(LogicalKeyboardKey.minus, control: true): () =>
            _adjustZoom(-0.10),
        const SingleActivator(LogicalKeyboardKey.numpadSubtract, control: true):
            () => _adjustZoom(-0.10),
        const SingleActivator(LogicalKeyboardKey.digit0, control: true): () =>
            setState(() => _zoom = 1.0),
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            _setFocusedElementType(ScreenplayElementType.sceneHeading),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            _setFocusedElementType(ScreenplayElementType.action),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            _setFocusedElementType(ScreenplayElementType.character),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
            _setFocusedElementType(ScreenplayElementType.parenthetical),
        const SingleActivator(LogicalKeyboardKey.digit5, control: true): () =>
            _setFocusedElementType(ScreenplayElementType.dialogue),
        const SingleActivator(LogicalKeyboardKey.digit6, control: true): () =>
            _setFocusedElementType(ScreenplayElementType.transition),
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): () {
          final nextBeat = !_showBeatBoard;
          setState(() => _showBeatBoard = nextBeat);
          if (!nextBeat) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _canvasKey.currentState?.focusCurrentElement();
            });
          }
        },
        const SingleActivator(LogicalKeyboardKey.keyT, control: true): () {
          setState(() => _typewriterMode = !_typewriterMode);
          _flashStatus(_typewriterMode ? 'Typewriter Scroll: On' : 'Typewriter Scroll: Off');
          _canvasKey.currentState?.focusCurrentElement();
        },
        const SingleActivator(LogicalKeyboardKey.keyD, control: true): () {
          _editorController.toggleDualDialogue(_editorController.focusedIndex);
          _flashStatus('Toggled Dual Dialogue');
        },
        const SingleActivator(
          LogicalKeyboardKey.keyM,
          control: true,
          shift: true,
        ): () {
          _editorController.toggleElementRevision(
            _editorController.focusedIndex,
          );
          _flashStatus('Toggled Revision Mark (*)');
        },
        const SingleActivator(LogicalKeyboardKey.arrowDown, control: true): () =>
            _jumpScene(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp, control: true): () =>
            _jumpScene(-1),
      }),
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        child: Scaffold(
        backgroundColor: EighthPageColors.deskVoid,
        body: Column(
          children: [
            Container(
              height: 40,
              decoration: const BoxDecoration(
                color: EighthPageColors.panelSurface,
                border: Border(
                  bottom: BorderSide(color: EighthPageColors.border, width: 1),
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  Tooltip(
                    message: 'Project Hub',
                    child: InkWell(
                      onTap: _returnToHub,
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        height: 28,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: EighthPageColors.elevatedSurface,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: EighthPageColors.border,
                            width: 1,
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            EighthPageLogo(size: 20, showTile: false),
                            SizedBox(width: 6),
                            Text(
                              'Hub',
                              style: TextStyle(
                                color: EighthPageColors.primaryText,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _TopMenuButton(
                    menuIndex: 0,
                    activeMenuIndex: _openMenuIndex,
                    onActiveMenuChanged: (idx) => setState(() => _openMenuIndex = idx),
                    onMenuClosed: () {
                      final isCurrentRoute =
                          ModalRoute.of(context)?.isCurrent ?? true;
                      if (isCurrentRoute && !_showFindBar && !_showBeatBoard) {
                        _canvasKey.currentState?.focusCurrentElement();
                      }
                    },
                    label: 'File',
                    items: [
                      _MenuEntry('New Screenplay (Ctrl+N)', _createNewScreenplay),
                      _MenuEntry('Save (Ctrl+S)', _saveActiveDocument),
                      _MenuEntry('Export Hollywood PDF...', _exportPdf),
                      _MenuEntry(
                        'Export Fountain (.fountain)...',
                        _exportFountain,
                      ),
                      _MenuEntry(
                        'Export Final Draft (.fdx)...',
                        _exportFdx,
                      ),
                      _MenuEntry(
                        'Export Plain Text (.txt)...',
                        _exportTxt,
                      ),
                      _MenuEntry(
                        'Export Cast & Location Breakdown...',
                        _exportBreakdownReport,
                      ),
                      _MenuEntry(
                        'Export Scene Breakdown (.csv)...',
                        _exportBreakdownCsv,
                      ),
                      _MenuEntry(
                        'Export Cast Summary (.csv)...',
                        _exportCastSummaryCsv,
                      ),
                      _MenuEntry(
                        'Export Location Summary (.csv)...',
                        _exportLocationSummaryCsv,
                      ),
                      _MenuEntry('Return to Hub', _returnToHub),
                    ],
                  ),
                  _TopMenuButton(
                    menuIndex: 1,
                    activeMenuIndex: _openMenuIndex,
                    onActiveMenuChanged: (idx) => setState(() => _openMenuIndex = idx),
                    onMenuClosed: () {
                      final isCurrentRoute =
                          ModalRoute.of(context)?.isCurrent ?? true;
                      if (isCurrentRoute && !_showFindBar && !_showBeatBoard) {
                        _canvasKey.currentState?.focusCurrentElement();
                      }
                    },
                    label: 'Edit',
                    items: [
                      _MenuEntry('Undo (Ctrl+Z)', () => _editorController.undo()),
                      _MenuEntry(
                        'Redo (Ctrl+Shift+Z)',
                        () => _editorController.redo(),
                      ),
                      _MenuEntry(
                        'Find in Script (Ctrl+F)',
                        () => _openFindBar(replace: false),
                      ),
                      _MenuEntry(
                        'Find & Replace (Ctrl+H)',
                        () => _openFindBar(replace: true),
                      ),
                    ],
                  ),
                  _TopMenuButton(
                    menuIndex: 2,
                    activeMenuIndex: _openMenuIndex,
                    onActiveMenuChanged: (idx) => setState(() => _openMenuIndex = idx),
                    onMenuClosed: () {
                      final isCurrentRoute =
                          ModalRoute.of(context)?.isCurrent ?? true;
                      if (isCurrentRoute && !_showFindBar && !_showBeatBoard) {
                        _canvasKey.currentState?.focusCurrentElement();
                      }
                    },
                    label: 'View',
                    items: [
                      _MenuEntry(
                        _showBeatBoard
                            ? 'Script Canvas View (Ctrl+B)'
                            : 'Beat Board View (Ctrl+B)',
                        () => setState(() => _showBeatBoard = !_showBeatBoard),
                      ),
                      _MenuEntry(
                        _showSceneNavigator
                            ? 'Hide Scene Navigator'
                            : 'Show Scene Navigator',
                        () => setState(
                          () => _showSceneNavigator = !_showSceneNavigator,
                        ),
                      ),
                      _MenuEntry(
                        _showInspector ? 'Hide Inspector' : 'Show Inspector',
                        () => setState(() => _showInspector = !_showInspector),
                      ),
                      _MenuEntry(
                        _typewriterMode
                            ? 'Typewriter Scroll (Ctrl+T): On'
                            : 'Typewriter Scroll (Ctrl+T): Off',
                        () {
                          setState(() => _typewriterMode = !_typewriterMode);
                          _flashStatus(_typewriterMode ? 'Typewriter Scroll: On' : 'Typewriter Scroll: Off');
                        },
                      ),
                      _MenuEntry(
                        _nightPaperMode
                            ? 'Paper: Studio Light'
                            : 'Paper: Night Reading',
                        () => setState(() => _nightPaperMode = !_nightPaperMode),
                      ),
                      _MenuEntry(
                        _showSceneNumbers
                            ? 'Hide Scene Numbers'
                            : 'Show Scene Numbers',
                        () => setState(
                          () => _showSceneNumbers = !_showSceneNumbers,
                        ),
                      ),
                      _MenuEntry('Zoom In (Ctrl+=)', () => _adjustZoom(0.10)),
                      _MenuEntry('Zoom Out (Ctrl+-)', () => _adjustZoom(-0.10)),
                      _MenuEntry(
                        'Reset Zoom 100% (Ctrl+0)',
                        () => setState(() => _zoom = 1.0),
                      ),
                    ],
                  ),
                  _TopMenuButton(
                    menuIndex: 3,
                    activeMenuIndex: _openMenuIndex,
                    onActiveMenuChanged: (idx) => setState(() => _openMenuIndex = idx),
                    onMenuClosed: () {
                      final isCurrentRoute =
                          ModalRoute.of(context)?.isCurrent ?? true;
                      if (isCurrentRoute && !_showFindBar && !_showBeatBoard) {
                        _canvasKey.currentState?.focusCurrentElement();
                      }
                    },
                    label: 'Format',
                    items: [
                      _MenuEntry(
                        'Scene Heading (Ctrl+1)',
                        () => _setFocusedElementType(
                          ScreenplayElementType.sceneHeading,
                        ),
                      ),
                      _MenuEntry(
                        'Action (Ctrl+2)',
                        () => _setFocusedElementType(
                          ScreenplayElementType.action,
                        ),
                      ),
                      _MenuEntry(
                        'Character (Ctrl+3)',
                        () => _setFocusedElementType(
                          ScreenplayElementType.character,
                        ),
                      ),
                      _MenuEntry(
                        'Parenthetical (Ctrl+4)',
                        () => _setFocusedElementType(
                          ScreenplayElementType.parenthetical,
                        ),
                      ),
                      _MenuEntry(
                        'Dialogue (Ctrl+5)',
                        () => _setFocusedElementType(
                          ScreenplayElementType.dialogue,
                        ),
                      ),
                      _MenuEntry(
                        'Transition (Ctrl+6)',
                        () => _setFocusedElementType(
                          ScreenplayElementType.transition,
                        ),
                      ),
                      _MenuEntry(
                        'Toggle Dual Dialogue (Ctrl+D)',
                        () {
                          _editorController.toggleDualDialogue(
                            _editorController.focusedIndex,
                          );
                          _flashStatus('Toggled Dual Dialogue');
                        },
                      ),
                      _MenuEntry(
                        'Toggle Revision Mark (*) (Ctrl+Shift+M)',
                        () {
                          _editorController.toggleElementRevision(
                            _editorController.focusedIndex,
                          );
                          _flashStatus('Toggled Revision Mark (*)');
                        },
                      ),
                      _MenuEntry(
                        _autoContd
                            ? 'Auto (CONT\'D): On'
                            : 'Auto (CONT\'D): Off',
                        () {
                          setState(() {
                            _autoContd = !_autoContd;
                            _editorController.autoContdEnabled = _autoContd;
                          });
                        },
                      ),
                    ],
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _openDocuments.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 4),
                      itemBuilder: (context, idx) {
                        final doc = _openDocuments[idx];
                        final active = idx == _activeIndex;
                        return Center(
                          child: InkWell(
                            onTap: () => _switchTab(idx),
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              height: 28,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: active
                                    ? EighthPageColors.elevatedSurface
                                    : EighthPageColors.panelSurface,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: active
                                      ? EighthPageColors.focusedBorder
                                      : EighthPageColors.border,
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (doc.isDirty)
                                    Container(
                                      width: 5,
                                      height: 5,
                                      margin: const EdgeInsets.only(right: 6),
                                      decoration: const BoxDecoration(
                                        color: EighthPageColors.primaryText,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  Text(
                                    doc.displayTitle,
                                    style: TextStyle(
                                      color: active
                                          ? EighthPageColors.primaryText
                                          : EighthPageColors.secondaryText,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  MouseRegion(
                                    cursor: SystemMouseCursors.click,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => _closeTab(idx),
                                      child: const Padding(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 4,
                                        ),
                                        child: Text(
                                          '×',
                                          style: TextStyle(
                                            color: EighthPageColors.mutedText,
                                            fontSize: 14,
                                            height: 1.0,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Tooltip(
                    message: 'Draft Revision: ${_revisionColor.label}',
                    child: Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        color: Color(_revisionColor.swatchHex),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  Text(
                    _statusFlash.isNotEmpty
                        ? _statusFlash
                        : 'Pg $totalPages • ~$totalPages min • ${(_zoom * 100).round()}% • ${_activeDoc.isDirty ? 'Unsaved' : 'Saved'}',
                    style: const TextStyle(
                      color: EighthPageColors.mutedText,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            if (_showFindBar)
              FindReplaceBar(
                key: _findBarKey,
                elements: elements,
                documentVersion: _editorController.structureVersion,
                initialShowReplace: _findBarShowReplace,
                onSearchStateChanged: (state) {
                  if (_findSearchState == state) return;
                  setState(() => _findSearchState = state);
                },
                onJumpToMatch: (match) {
                  _canvasKey.currentState?.scrollToElement(
                    match.elementId,
                    stealFocus: false,
                  );
                },
                onReplaceElements: (nextElements) {
                  _editorController.replaceAll(nextElements);
                },
                onClose: () {
                  setState(() {
                    _showFindBar = false;
                    _findSearchState = const FindSearchState();
                  });
                  _canvasKey.currentState?.focusCurrentElement();
                },
              ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_showSceneNavigator)
                    SceneNavigator(
                      elements: elements,
                      pagination: pagination,
                      focusedElementId: focusedId,
                      onSelectScene: (elementId) {
                        _canvasKey.currentState?.scrollToElement(elementId);
                      },
                      onReorderScene: (oldIdx, newIdx) {
                        final reordered = SceneNavigator.reorderSceneBlock(
                          elements,
                          oldIdx,
                          newIdx,
                        );
                        _editorController.replaceAll(reordered);
                      },
                    ),
                  Expanded(
                    child: _showBeatBoard
                        ? BeatBoardView(
                            elements: elements,
                            pagination: pagination,
                            focusedElementId: focusedId,
                            onSelectScene: (elementId) {
                              setState(() => _showBeatBoard = false);
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                _canvasKey.currentState
                                    ?.scrollToElement(elementId);
                              });
                            },
                          )
                        : Actions(
                            actions: <Type, Action<Intent>>{
                              UndoTextIntent: CallbackAction<UndoTextIntent>(
                                onInvoke: (_) {
                                  _editorController.undo();
                                  return null;
                                },
                              ),
                              RedoTextIntent: CallbackAction<RedoTextIntent>(
                                onInvoke: (_) {
                                  _editorController.redo();
                                  return null;
                                },
                              ),
                            },
                            child: ScreenplayCanvas(
                              key: _canvasKey,
                              controller: _editorController,
                              pagination: pagination,
                              zoom: _zoom,
                              nightPaperMode: _nightPaperMode,
                              paperSize: _activeDoc.paperSize,
                              showSceneNumbers: _showSceneNumbers,
                              revisionDate: _revisionDate,
                              typewriterMode: _typewriterMode,
                              suppressAutofocus: _showFindBar,
                              searchQuery:
                                  _showFindBar ? _findSearchState.query : '',
                              searchMatchCase: _findSearchState.matchCase,
                              activeMatch: _showFindBar
                                  ? _findSearchState.activeMatch
                                  : null,
                            ),
                          ),
                  ),
                  if (_showInspector)
                    RightInspector(
                      document: _activeDoc.copyWith(elements: elements),
                      pagination: pagination,
                      licenseStatus: _licenseStatus,
                      includeTitlePageInPdf: _includeTitlePageInPdf,
                      showSceneNumbers: _showSceneNumbers,
                      onlyRevisedPagesInPdf: _onlyRevisedPagesInPdf,
                      tintRevisionPagesInPdf: _tintRevisionPagesInPdf,
                      watermarkText: _watermarkText,
                      revisionColor: _revisionColor,
                      revisionDate: _revisionDate,
                      arePagesLocked: _activeDoc.hasLockedPages,
                      snapshots: _snapshots,
                      onTitlePageChanged: _onTitlePageChanged,
                      onRevisionColorChanged: _onRevisionColorChanged,
                      onRevisionDateChanged: _onRevisionDateChanged,
                      onClearAllRevisions: _clearAllRevisions,
                      onPaperSizeChanged: _onPaperSizeChanged,
                      onToggleIncludeTitlePage: (v) =>
                          setState(() => _includeTitlePageInPdf = v),
                      onToggleSceneNumbers: (v) =>
                          setState(() => _showSceneNumbers = v),
                      onToggleOnlyRevisedPages: (v) =>
                          setState(() => _onlyRevisedPagesInPdf = v),
                      onToggleTintRevisionPages: (v) =>
                          setState(() => _tintRevisionPagesInPdf = v),
                      onWatermarkChanged: (v) => _watermarkText = v,
                      onLockScenes: _lockScenes,
                      onUnlockScenes: _unlockScenes,
                      onLockPages: _lockPages,
                      onUnlockPages: _unlockPages,
                      onCreateSnapshot: _createSnapshot,
                      onRestoreSnapshot: _restoreSnapshot,
                      onDeleteSnapshot: _deleteSnapshot,
                      onDiffSnapshot: _openSnapshotDiffDialog,
                      onExportBreakdownReport: _exportBreakdownReport,
                      onExportBreakdownCsv: _exportBreakdownCsv,
                      onExportCastSummaryCsv: _exportCastSummaryCsv,
                      onExportLocationSummaryCsv: _exportLocationSummaryCsv,
                      onExportPdf: _exportPdf,
                      onExportFountain: _exportFountain,
                      onExportFdx: _exportFdx,
                      onExportTxt: _exportTxt,
                      onOpenLicenseDialog: _openLicenseDialog,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _MenuEntry {
  const _MenuEntry(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;
}

class _TopMenuButton extends StatefulWidget {
  const _TopMenuButton({
    required this.menuIndex,
    required this.activeMenuIndex,
    required this.onActiveMenuChanged,
    required this.label,
    required this.items,
    this.onMenuClosed,
  });

  final int menuIndex;
  final int? activeMenuIndex;
  final ValueChanged<int?> onActiveMenuChanged;
  final String label;
  final List<_MenuEntry> items;
  final VoidCallback? onMenuClosed;

  @override
  State<_TopMenuButton> createState() => _TopMenuButtonState();
}

class _TopMenuButtonState extends State<_TopMenuButton> {
  final LayerLink _layerLink = LayerLink();
  final FocusNode _menuFocusNode = FocusNode();
  OverlayEntry? _overlayEntry;

  bool get _isOpen => widget.activeMenuIndex == widget.menuIndex;

  @override
  void didUpdateWidget(covariant _TopMenuButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isOpen && _overlayEntry == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isOpen) _showOverlay();
      });
    } else if (!_isOpen && _overlayEntry != null) {
      _removeOverlay();
    }
  }

  @override
  void dispose() {
    _removeOverlay();
    _menuFocusNode.dispose();
    super.dispose();
  }

  void _showOverlay() {
    if (_overlayEntry != null) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    _overlayEntry = OverlayEntry(
      builder: (ctx) => CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              _closeMenu(restoreFocus: true),
        },
        child: Focus(
          focusNode: _menuFocusNode,
          autofocus: true,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTapDown: (_) => _closeMenu(restoreFocus: true),
                ),
              ),
          Positioned(
            left: 0,
            top: 0,
            child: CompositedTransformFollower(
            link: _layerLink,
            showWhenUnlinked: false,
            offset: const Offset(0, 30),
            child: Material(
              color: EighthPageColors.elevatedSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
                side: const BorderSide(color: EighthPageColors.border, width: 1),
              ),
              child: IntrinsicWidth(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 210),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final item in widget.items)
                          InkWell(
                            onTap: () {
                              _closeMenu(restoreFocus: false);
                              item.onTap();
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                widget.onMenuClosed?.call();
                              });
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              child: Text(
                                item.label,
                                style: const TextStyle(
                                  color: EighthPageColors.primaryText,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          ),
            ],
          ),
        ),
      ),
    );
    overlay.insert(_overlayEntry!);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isOpen) {
        _menuFocusNode.requestFocus();
      }
    });
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _closeMenu({required bool restoreFocus}) {
    _removeOverlay();
    if (widget.activeMenuIndex == widget.menuIndex) {
      widget.onActiveMenuChanged(null);
    }
    if (restoreFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        widget.onMenuClosed?.call();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final open = _isOpen;
    return CompositedTransformTarget(
      link: _layerLink,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          if (widget.activeMenuIndex != null &&
              widget.activeMenuIndex != widget.menuIndex) {
            widget.onActiveMenuChanged(widget.menuIndex);
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (open) {
              _closeMenu(restoreFocus: true);
            } else {
              widget.onActiveMenuChanged(widget.menuIndex);
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: open
                  ? EighthPageColors.elevatedSurface
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                color: open
                    ? EighthPageColors.primaryText
                    : EighthPageColors.secondaryText,
                fontSize: 12,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
