import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../codecs/docx_importer.dart';
import '../codecs/fdx_codec.dart';
import '../codecs/pdf_text_importer.dart';
import '../codecs/smart_text_importer.dart';
import '../licensing/license_service.dart';
import '../models/recent_project.dart';
import '../models/screenplay_document.dart';
import '../pagination/wga_paginator.dart';
import '../parser/fountain_parser.dart';
import '../parser/fountain_serializer.dart';
import '../services/autosave_service.dart';
import '../services/snapshot_service.dart';
import '../storage/recent_projects_store.dart';
import '../theme/app_theme.dart';
import '../widgets/cross_platform_file_dialog.dart';
import '../widgets/eighthpage_logo.dart';
import '../widgets/new_screenplay_dialog.dart';

class HubScreen extends StatefulWidget {
  const HubScreen({
    this.openDocumentIds = const <String>{},
    super.key,
    required this.recentProjectsStore,
    required this.licenseService,
    required this.autosaveService,
    this.snapshotService,
    required this.onOpenDocument,
    this.onDocumentDeleted,
  });

  final RecentProjectsStore recentProjectsStore;
  final LicenseService licenseService;
  final AutosaveService autosaveService;
  final Set<String> openDocumentIds;
  final SnapshotService? snapshotService;
  final ValueChanged<ScreenplayDocument> onOpenDocument;
  final ValueChanged<String>? onDocumentDeleted;

  @override
  State<HubScreen> createState() => _HubScreenState();
}

class _HubScreenState extends State<HubScreen> {
  bool _isImporting = false;
  List<RecentProject> _recentProjects = const [];
  LicenseStatus _licenseStatus = const LicenseStatus(
    isPro: false,
    daysRemaining: 30,
    isExpired: false,
  );
  String _defaultFolderPath = '';
  String _searchQuery = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final dir = await widget.recentProjectsStore.defaultProjectsDirectory();
    final pruned = await widget.recentProjectsStore.pruneMissing();
    final license = await widget.licenseService.evaluate();
    if (!mounted) return;
    setState(() {
      _defaultFolderPath = dir.path;
      _recentProjects = pruned.projects;
      _licenseStatus = license;
      _loading = false;
    });
    if (pruned.removedCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Removed ${pruned.removedCount} missing recent '
            '${pruned.removedCount == 1 ? 'project' : 'projects'}.',
          ),
        ),
      );
    }
    await _checkCrashRecovery();
    if (!mounted) return;
    if (!license.isPro && license.shouldPromptOnStartup) {
      await _showLicenseDialog(autoPrompt: true);
    }
  }

  Future<void> _checkCrashRecovery() async {
    final snapshots = await widget.autosaveService.listRecoverableSnapshots();
    final orphaned = snapshots.where((_) => false).toList();
    for (final snap in snapshots) {
      if (widget.openDocumentIds.contains(snap.docId)) continue;
      final fp = snap.filePath;
      final isCleanMeta = snap.elementRevisions.isEmpty &&
          snap.lockedPageIndices.isEmpty &&
          snap.activeRevisionKey == 'white' &&
          snap.revisionDate.isEmpty;
      final snapContent = snap.fountainContent;
      if (snapContent.trim().isEmpty) {
        await widget.autosaveService.clearSnapshot(snap.docId);
        continue;
      }
      if (isCleanMeta && fp != null && fp.trim().isNotEmpty) {
        try {
          final diskFile = File(fp);
          if (await diskFile.exists() &&
              p.extension(fp).toLowerCase() == '.fountain') {
            final diskRaw = await diskFile.readAsString();
            final matchesDisk = await Isolate.run(() {
              final diskNorm = diskRaw.replaceAll('\r\n', '\n').trimRight();
              final snapNorm = snapContent.replaceAll('\r\n', '\n').trimRight();
              if (diskNorm == snapNorm) return true;
              final epoch = DateTime.fromMillisecondsSinceEpoch(0);
              final diskParsed = FountainParser.parseDocument(
                id: '__cmp_disk__',
                rawText: diskRaw,
                filePath: fp,
                lastModified: epoch,
              );
              final snapParsed = FountainParser.parseDocument(
                id: '__cmp_snap__',
                rawText: snapContent,
                filePath: fp,
                lastModified: epoch,
              );
              final diskCanon = FountainSerializer.serialize(diskParsed)
                  .replaceAll('\r\n', '\n')
                  .trimRight();
              final snapCanon = FountainSerializer.serialize(snapParsed)
                  .replaceAll('\r\n', '\n')
                  .trimRight();
              return diskCanon == snapCanon;
            });
            if (matchesDisk) {
              await widget.autosaveService.clearSnapshot(snap.docId);
              continue;
            }
          }
        } catch (_) {
          // Fall through to recovery dialog if disk file cannot be read.
        }
      }
      orphaned.add(snap);
    }
    if (orphaned.isEmpty || !mounted) return;
    final latest = orphaned.first;

    final restore = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: EighthPageColors.panelSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: const BorderSide(color: EighthPageColors.border, width: 1),
        ),
        title: const Text(
          'Recover Unsaved Draft?',
          style: TextStyle(
            color: EighthPageColors.primaryText,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: SizedBox(
          width: 380,
          child: Text(
            'Found an unsaved recovery snapshot for "${latest.displayTitle}" from ${latest.savedAt.toLocal().toString().substring(0, 16)}.',
            style: const TextStyle(
              color: EighthPageColors.secondaryText,
              fontSize: 12.5,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Later'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Discard'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Restore Draft'),
          ),
        ],
      ),
    );

    if (restore == true) {
      final restored = widget.autosaveService.restoreDocument(latest);
      if (mounted) widget.onOpenDocument(restored);
    } else if (restore == false) {
      await widget.autosaveService.clearSnapshot(latest.docId);
      final fp = latest.filePath;
      if (fp != null && fp.trim().isNotEmpty) {
        await widget.autosaveService.clearSnapshotsForPath(fp);
      }
    }
  }

  Future<void> _promptNewScreenplay() async {
    final created = await showAndCreateNewScreenplay(
      context,
      recentProjectsStore: widget.recentProjectsStore,
      defaultDirectory: _defaultFolderPath,
    );
    if (created == null || !mounted) return;
    setState(() => _recentProjects = created.recents);
    widget.onOpenDocument(created.doc);
  }

  Future<void> _openExistingFile() async {
    final path = await CrossPlatformFileDialog.pickScreenplayFile(
      context,
      initialDirectory: _defaultFolderPath,
    );
    if (path == null || path.isEmpty) return;
    await _openFileAtPath(path);
  }

  void _showImportError(String message) {
    if (!mounted) return;
    final singleLine = message.replaceAll(RegExp(r'\s+'), ' ').trim();
    final safeMessage = singleLine.length > 180
        ? '${singleLine.substring(0, 177)}...'
        : singleLine;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: EighthPageColors.elevatedSurface,
        content: Text(
          safeMessage,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: EighthPageColors.primaryText),
        ),
      ),
    );
  }

  static Future<({ScreenplayDocument doc, int pageCount})>
      _parseAndPaginateInBackground({
    required String path,
    required String ext,
    required String docId,
    required int modifiedMillis,
    required String fallbackTitle,
  }) {
    return Isolate.run(() async {
      final modified = DateTime.fromMillisecondsSinceEpoch(modifiedMillis);
      final ScreenplayDocument parsed;
      if (ext == '.pdf') {
        parsed = await PdfTextImporter.importPdfFile(
          id: docId,
          filePath: path,
          fallbackTitle: fallbackTitle,
          lastModified: modified,
        );
      } else if (ext == '.fdx') {
        final bytes = await File(path).readAsBytes();
        final rawXml = utf8.decode(bytes, allowMalformed: true);
        parsed = FdxCodec.decode(
          id: docId,
          rawXml: rawXml,
          filePath: path,
          lastModified: modified,
        );
      } else if (ext == '.docx') {
        parsed = await DocxImporter.importDocxFile(
          id: docId,
          filePath: path,
          fallbackTitle: fallbackTitle,
          lastModified: modified,
        );
      } else if (ext == '.txt') {
        final bytes = await File(path).readAsBytes();
        final content = utf8.decode(bytes, allowMalformed: true);
        parsed = SmartTextImporter.importPlainText(
          id: docId,
          rawText: content,
          filePath: path,
          fallbackTitle: fallbackTitle,
          lastModified: modified,
        );
      } else {
        final bytes = await File(path).readAsBytes();
        final content = utf8.decode(bytes, allowMalformed: true);
        parsed = FountainParser.parseDocument(
          id: docId,
          rawText: content,
          filePath: path,
          lastModified: modified,
        );
      }

      final doc = parsed.elements.isEmpty
          ? ScreenplayDocument.blank(
              id: parsed.id,
              filePath: ext == '.docx' ? null : path,
              title: parsed.titlePage.title,
            ).copyWith(titlePage: parsed.titlePage)
          : parsed;

      final pages = WgaPaginator.paginate(doc.elements, paperSize: doc.paperSize).totalPages;
      return (doc: doc, pageCount: pages);
    });
  }

  static String _safeImportBaseName(String rawTitle) {
    final slug = rawTitle
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return slug.isEmpty ? 'imported_script' : slug;
  }

  static Future<String> _allocateFountainCopyPath(
    Directory dir,
    String rawTitle,
  ) async {
    final base = _safeImportBaseName(rawTitle);
    var candidate = p.join(dir.path, '$base.fountain');
    if (!await File(candidate).exists()) return candidate;
    for (int n = 2; n < 10000; n++) {
      candidate = p.join(dir.path, '${base}_$n.fountain');
      if (!await File(candidate).exists()) return candidate;
    }
    return p.join(
      dir.path,
      '${base}_${DateTime.now().microsecondsSinceEpoch}.fountain',
    );
  }

  Future<void> _openFileAtPath(String path) async {
    if (_isImporting) return;
    final file = File(path);
    if (!await file.exists()) {
      final updated = await widget.recentProjectsStore.remove(path);
      if (mounted) {
        setState(() => _recentProjects = updated);
      }
      _showImportError('File not found (removed from Recent): $path');
      return;
    }

    setState(() => _isImporting = true);
    final ext = p.extension(path).toLowerCase();
    final docId = DateTime.now().microsecondsSinceEpoch.toString();
    final modified = await file.lastModified();
    final fallbackTitle = p.basenameWithoutExtension(path);

    try {
      final result = await _parseAndPaginateInBackground(
        path: path,
        ext: ext,
        docId: docId,
        modifiedMillis: modified.millisecondsSinceEpoch,
        fallbackTitle: fallbackTitle,
      );

      ScreenplayDocument openedDoc = result.doc;
      String targetPath = path;
      var convertedToFountain = false;
      if (ext != '.fountain') {
        final projectsDir =
            await widget.recentProjectsStore.defaultProjectsDirectory();
        final rawTitle = openedDoc.displayTitle.trim();
        final preferredName = (rawTitle.isEmpty ||
                rawTitle.toLowerCase() == 'untitled' ||
                rawTitle.toLowerCase() == 'untitled screenplay')
            ? fallbackTitle
            : rawTitle;
        targetPath = await _allocateFountainCopyPath(projectsDir, preferredName);
        final fountainText = FountainSerializer.serialize(openedDoc);
        final tmpFile = File('$targetPath.tmp');
        await tmpFile.writeAsString(fountainText, flush: true);
        await tmpFile.rename(targetPath);
        openedDoc = openedDoc.copyWith(
          filePath: targetPath,
          isDirty: false,
          lastModified: DateTime.now(),
        );
        convertedToFountain = true;
      }

      final updatedRecents = await widget.recentProjectsStore.upsert(
        RecentProject(
          filePath: targetPath,
          title: openedDoc.displayTitle,
          lastOpenedAt: DateTime.now(),
          pageCount: result.pageCount,
        ),
      );
      if (!mounted) return;
      setState(() => _recentProjects = updatedRecents);
      if (convertedToFountain) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: EighthPageColors.elevatedSurface,
            content: Text(
              'Imported copy saved as ${p.basename(targetPath)} in Documents/EighthPage.',
              style: const TextStyle(color: EighthPageColors.primaryText),
            ),
          ),
        );
      }
      widget.onOpenDocument(openedDoc);
    } catch (e) {
      _showImportError('Could not import ${p.basename(path)}: $e');
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  Future<void> _revealInFileManager(String filePath) async {
    final parentDir = p.dirname(filePath);
    if (Platform.isLinux) {
      await Process.start('xdg-open', [parentDir]);
    } else if (Platform.isMacOS) {
      await Process.start('open', ['-R', filePath]);
    } else if (Platform.isWindows) {
      await Process.start('explorer', ['/select,$filePath']);
    }
  }

  Future<void> _removeRecent(String filePath) async {
    final updated = await widget.recentProjectsStore.remove(filePath);
    if (!mounted) return;
    setState(() => _recentProjects = updated);
  }

  Future<void> _confirmAndDeleteRecent(RecentProject item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Delete Screenplay File?',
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
                'Permanently delete "${item.title}" and its saved snapshots from disk?',
                style: const TextStyle(
                  color: EighthPageColors.secondaryText,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 8),
              SelectableText(
                item.filePath,
                style: const TextStyle(
                  color: EighthPageColors.mutedText,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: EighthPageColors.secondaryText),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete File'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final file = File(item.filePath);
      if (await file.exists()) {
        await file.delete();
      }
      await (widget.snapshotService ?? SnapshotService())
          .deleteSnapshotsForPath(item.filePath);
      final updated = await widget.recentProjectsStore.remove(item.filePath);
      widget.onDocumentDeleted?.call(item.filePath);
      if (!mounted) return;
      setState(() => _recentProjects = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted ${p.basename(item.filePath)}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete file: $e')),
      );
    }
  }

  Future<void> _showLicenseDialog({bool autoPrompt = false}) async {
    final keyController = TextEditingController();
    String? feedbackError;
    bool showKeyInput = false;
    Offset dragOffset = Offset.zero;

    final String windowTitle = _licenseStatus.isPro
        ? 'EighthPage — Licensed Copy'
        : _licenseStatus.isExpired
            ? 'EighthPage — Evaluation Period Expired'
            : 'EighthPage — 30-Day Evaluation Copy';

    final String statusHeadline = _licenseStatus.isPro
        ? 'Licensed to ${_licenseStatus.licensee}'
        : _licenseStatus.isExpired
            ? 'Your 30-day evaluation period has expired'
            : _licenseStatus.isFirstLaunch
                ? 'Welcome — Your 30-day evaluation has started'
                : 'Evaluation copy — ${_licenseStatus.daysRemaining} of ${LicenseService.evaluationDurationDays} days left';

    final String bodyCopy = _licenseStatus.isPro
        ? 'Registered and verified locally via Ed25519—zero telemetry, zero cloud checks. Thank you for funding independent screenwriting tools.'
        : _licenseStatus.isExpired
            ? 'Your 30-day evaluation ended, and we still refuse to lock your script or hold your .fdx files hostage.\n\nIf EighthPage helped you finish a draft, grab a one-time perpetual license to fund the next release. If your Oscar script is still in development, close this box and keep writing.'
            : 'EighthPage is commercial software—no subscriptions, no cloud accounts, and every studio feature (.fdx, Dual Dialogue, Scene Cards, Revision Mode, WGA PDF) is unlocked from day one.\n\nWhen the 30 days are up, buy a one-time perpetual key if you can—or close the popup and finish your script first.';

    final String dismissLabel = _licenseStatus.isPro
        ? 'Back to Script'
        : _licenseStatus.isExpired
            ? 'Keep Writing'
            : 'Close & Keep Writing';

    final double trialProgress = _licenseStatus.isPro
        ? 1.0
        : (_licenseStatus.daysRemaining /
                LicenseService.evaluationDurationDays)
            .clamp(0.0, 1.0);

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: !autoPrompt,
      barrierLabel: 'EighthPage License',
      barrierColor: const Color(0x99000000),
      transitionDuration: const Duration(milliseconds: 190),
      transitionBuilder: (ctx, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
      pageBuilder: (ctx, animation, secondaryAnimation) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Center(
              child: Transform.translate(
                offset: dragOffset,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 320,
                      maxWidth: 440,
                    ),
                    child: Material(
                      color: EighthPageColors.panelSurface,
                      elevation: 18,
                      shadowColor: const Color(0xCC000000),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                        side: const BorderSide(
                          color: EighthPageColors.focusedBorder,
                          width: 1,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onPanUpdate: (details) {
                                setModalState(() {
                                  dragOffset += details.delta;
                                });
                              },
                              child: Container(
                                height: 34,
                                padding: const EdgeInsets.only(
                                  left: 12,
                                  right: 6,
                                ),
                                decoration: const BoxDecoration(
                                  color: EighthPageColors.elevatedSurface,
                                  border: Border(
                                    bottom: BorderSide(
                                      color: EighthPageColors.border,
                                      width: 1,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const EighthPageLogo(
                                      size: 16,
                                      showTile: false,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        windowTitle,
                                        style: const TextStyle(
                                          color: EighthPageColors.secondaryText,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: () => Navigator.of(ctx).pop(),
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 26,
                                        minHeight: 26,
                                      ),
                                      iconSize: 14,
                                      tooltip: dismissLabel,
                                      icon: const Icon(
                                        Icons.close,
                                        color: EighthPageColors.mutedText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                18,
                                16,
                                18,
                                16,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    statusHeadline,
                                    style: const TextStyle(
                                      color: EighthPageColors.primaryText,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (!_licenseStatus.isPro) ...[
                                    const SizedBox(height: 8),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(2),
                                      child: Container(
                                        height: 4,
                                        width: double.infinity,
                                        color: EighthPageColors.elevatedSurface,
                                        alignment: Alignment.centerLeft,
                                        child: AnimatedFractionallySizedBox(
                                          duration: const Duration(
                                            milliseconds: 240,
                                          ),
                                          curve: Curves.easeOutCubic,
                                          widthFactor: trialProgress,
                                          child: Container(
                                            color: _licenseStatus.isExpired
                                                ? EighthPageColors.mutedText
                                                : EighthPageColors.primaryText,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  Text(
                                    bodyCopy,
                                    style: const TextStyle(
                                      color: EighthPageColors.secondaryText,
                                      fontSize: 12.2,
                                      height: 1.45,
                                    ),
                                  ),
                                  if (!_licenseStatus.isPro && showKeyInput) ...[
                                    const SizedBox(height: 14),
                                    TextField(
                                      controller: keyController,
                                      autofocus: true,
                                      maxLines: 2,
                                      style: const TextStyle(
                                        fontFamily:
                                            EighthPageTheme.screenplayFontFamily,
                                        color: EighthPageColors.primaryText,
                                        fontSize: 11.5,
                                      ),
                                      decoration: const InputDecoration(
                                        hintText:
                                            '<base64_payload>.<base64_ed25519_signature>',
                                      ),
                                    ),
                                    if (feedbackError != null) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        feedbackError!,
                                        style: const TextStyle(
                                          color: EighthPageColors.secondaryText,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ],
                                  const SizedBox(height: 16),
                                  Wrap(
                                    alignment: WrapAlignment.end,
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      if (!_licenseStatus.isPro)
                                        OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            side: const BorderSide(
                                              color: EighthPageColors.border,
                                            ),
                                            foregroundColor:
                                                EighthPageColors.primaryText,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 10,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                          ),
                                          onPressed: () {
                                            const url = 'https://eighthpage.app/license';
                                            if (Platform.isLinux) {
                                              Process.start('xdg-open', [url]);
                                            } else if (Platform.isMacOS) {
                                              Process.start('open', [url]);
                                            } else if (Platform.isWindows) {
                                              Process.start(
                                                'rundll32',
                                                ['url.dll,FileProtocolHandler', url],
                                              );
                                            }
                                          },
                                          child: const Text('Buy License'),
                                        ),
                                      if (!_licenseStatus.isPro &&
                                          !showKeyInput)
                                        OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            side: const BorderSide(
                                              color: EighthPageColors.border,
                                            ),
                                            foregroundColor:
                                                EighthPageColors.secondaryText,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 10,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                          ),
                                          onPressed: () {
                                            setModalState(() {
                                              showKeyInput = true;
                                            });
                                          },
                                          child: const Text('Enter License Key'),
                                        ),
                                      if (!_licenseStatus.isPro && showKeyInput)
                                        FilledButton(
                                          style: FilledButton.styleFrom(
                                            backgroundColor:
                                                EighthPageColors.primaryText,
                                            foregroundColor:
                                                EighthPageColors.deskVoid,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 10,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                          ),
                                          onPressed: () async {
                                            final res = await widget
                                                .licenseService
                                                .activateLicenseKey(
                                                  keyController.text,
                                                );
                                            if (!ctx.mounted) return;
                                            if (res.isPro) {
                                              setState(
                                                () => _licenseStatus = res,
                                              );
                                              Navigator.of(ctx).pop();
                                            } else {
                                              setModalState(() {
                                                feedbackError =
                                                    res.errorMessage ??
                                                        'Invalid license key.';
                                              });
                                            }
                                          },
                                          child: const Text('Activate Key'),
                                        ),
                                      TextButton(
                                        style: TextButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 10,
                                          ),
                                        ),
                                        onPressed: () =>
                                            Navigator.of(ctx).pop(),
                                        child: Text(
                                          dismissLabel,
                                          style: const TextStyle(
                                            color:
                                                EighthPageColors.secondaryText,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
    Future<void>.delayed(
      const Duration(milliseconds: 400),
      keyController.dispose,
    );
  }

  String _abbreviatePath(String fullPath) {
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty && fullPath.startsWith(home)) {
      return '~${fullPath.substring(home.length)}';
    }
    return fullPath;
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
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
    final filtered = _recentProjects.where((item) {
      if (p.extension(item.filePath).toLowerCase() != '.fountain') return false;
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      return item.title.toLowerCase().contains(q) ||
          item.filePath.toLowerCase().contains(q);
    }).toList();

    return CallbackShortcuts(
      bindings: _withMacMeta(<ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyN, control: true):
            _promptNewScreenplay,
        const SingleActivator(LogicalKeyboardKey.keyO, control: true):
            _openExistingFile,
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
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: const BoxDecoration(
                color: EighthPageColors.panelSurface,
                border: Border(
                  bottom: BorderSide(color: EighthPageColors.border, width: 1),
                ),
              ),
              child: Row(
                children: [
                  const EighthPageLogo(size: 20),
                  const SizedBox(width: 10),
                  const Text(
                    'EighthPage',
                    style: TextStyle(
                      color: EighthPageColors.primaryText,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0'),
                    style: TextStyle(
                      color: EighthPageColors.mutedText,
                      fontSize: 11.5,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: _showLicenseDialog,
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      height: 26,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: EighthPageColors.elevatedSurface,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: EighthPageColors.border,
                          width: 1,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        _licenseStatus.badgeLabel,
                        style: const TextStyle(
                          color: EighthPageColors.secondaryText,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 960),
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 240,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: EighthPageColors.primaryText,
                                  foregroundColor: EighthPageColors.deskVoid,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 13,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                onPressed: _promptNewScreenplay,
                                child: const Row(
                                  children: [
                                    Text(
                                      'New Screenplay',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Spacer(),
                                    Text(
                                      'Ctrl+N',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: EighthPageColors.mutedText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  backgroundColor:
                                      EighthPageColors.panelSurface,
                                  foregroundColor: EighthPageColors.primaryText,
                                  side: const BorderSide(
                                    color: EighthPageColors.border,
                                    width: 1,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 13,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                onPressed:
                                    _isImporting ? null : _openExistingFile,
                                child: Row(
                                  children: [
                                    if (_isImporting) ...[
                                      const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: EighthPageColors.primaryText,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      const Text(
                                        'Importing script...',
                                        style: TextStyle(fontSize: 13),
                                      ),
                                    ] else ...[
                                      const Text(
                                        'Open File...',
                                        style: TextStyle(fontSize: 13),
                                      ),
                                      const Spacer(),
                                      const Text(
                                        'Ctrl+O',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: EighthPageColors.mutedText,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 24),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: EighthPageColors.panelSurface,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: EighthPageColors.border,
                                    width: 1,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Workspace Directory',
                                      style: TextStyle(
                                        color: EighthPageColors.secondaryText,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _abbreviatePath(_defaultFolderPath),
                                      style: const TextStyle(
                                        color: EighthPageColors.mutedText,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    const Text(
                                      'Supported Formats',
                                      style: TextStyle(
                                        color: EighthPageColors.secondaryText,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    const Text(
                                      'Fountain (.fountain), Final Draft (.fdx), Word (.docx), Plain Text (.txt), WGA PDF',
                                      style: TextStyle(
                                        color: EighthPageColors.mutedText,
                                        fontSize: 11.5,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 28),
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: EighthPageColors.panelSurface,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: EighthPageColors.border,
                                width: 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    12,
                                    16,
                                    12,
                                  ),
                                  child: Row(
                                    children: [
                                      const Text(
                                        'Recent Projects',
                                        style: TextStyle(
                                          color: EighthPageColors.primaryText,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const Spacer(),
                                      SizedBox(
                                        width: 220,
                                        child: TextField(
                                          style: const TextStyle(
                                            color: EighthPageColors.primaryText,
                                            fontSize: 12,
                                          ),
                                          decoration: const InputDecoration(
                                            hintText: 'Filter recent scripts...',
                                          ),
                                          onChanged: (v) => setState(
                                            () => _searchQuery = v.trim(),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Divider(height: 1),
                                Expanded(
                                  child: _loading
                                      ? const Center(
                                          child: Text(
                                            'Loading workspace...',
                                            style: TextStyle(
                                              color: EighthPageColors.mutedText,
                                              fontSize: 12,
                                            ),
                                          ),
                                        )
                                      : filtered.isEmpty
                                          ? const Center(
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    'No recent screenplays.',
                                                    style: TextStyle(
                                                      color: EighthPageColors
                                                          .secondaryText,
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                  SizedBox(height: 6),
                                                  Text(
                                                    'Create a new .fountain script or open an existing file to begin.',
                                                    style: TextStyle(
                                                      color: EighthPageColors
                                                          .mutedText,
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            )
                                          : ListView.separated(
                                              itemCount: filtered.length,
                                              separatorBuilder: (_, _) =>
                                                  const Divider(height: 1),
                                              itemBuilder: (context, idx) {
                                                final item = filtered[idx];
                                                return InkWell(
                                                  onTap: () => _openFileAtPath(
                                                    item.filePath,
                                                  ),
                                                  child: Padding(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 16,
                                                      vertical: 11,
                                                    ),
                                                    child: Row(
                                                      children: [
                                                        Expanded(
                                                          child: Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            children: [
                                                              Text(
                                                                item.title,
                                                                style:
                                                                    const TextStyle(
                                                                  color: EighthPageColors
                                                                      .primaryText,
                                                                  fontSize: 13,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w500,
                                                                ),
                                                              ),
                                                              const SizedBox(
                                                                height: 3,
                                                              ),
                                                              Text(
                                                                _abbreviatePath(
                                                                  item.filePath,
                                                                ),
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style:
                                                                    const TextStyle(
                                                                  color: EighthPageColors
                                                                      .mutedText,
                                                                  fontSize:
                                                                      11.5,
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 16,
                                                        ),
                                                        Text(
                                                          'Pg ${item.pageCount}',
                                                          style:
                                                              const TextStyle(
                                                            color:
                                                                EighthPageColors
                                                                    .secondaryText,
                                                            fontSize: 12,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 16,
                                                        ),
                                                        Text(
                                                          _formatDate(
                                                            item.lastOpenedAt,
                                                          ),
                                                          style:
                                                              const TextStyle(
                                                            color:
                                                                EighthPageColors
                                                                    .mutedText,
                                                            fontSize: 11.5,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 8,
                                                        ),
                                                        PopupMenuButton<String>(
                                                          tooltip: 'Actions',
                                                          color: EighthPageColors
                                                              .elevatedSurface,
                                                          elevation: 0,
                                                          shape:
                                                              RoundedRectangleBorder(
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(4),
                                                            side:
                                                                const BorderSide(
                                                              color:
                                                                  EighthPageColors
                                                                      .border,
                                                            ),
                                                          ),
                                                          onSelected: (action) {
                                                            if (action ==
                                                                'reveal') {
                                                              _revealInFileManager(
                                                                item.filePath,
                                                              );
                                                            } else if (action ==
                                                                'remove') {
                                                              _removeRecent(
                                                                item.filePath,
                                                              );
                                                            } else if (action ==
                                                                'delete') {
                                                              _confirmAndDeleteRecent(
                                                                item,
                                                              );
                                                            }
                                                          },
                                                          itemBuilder: (_) =>
                                                              const [
                                                            PopupMenuItem(
                                                              value: 'reveal',
                                                              height: 30,
                                                              child: Text(
                                                                'Reveal in File Manager',
                                                                style:
                                                                    TextStyle(
                                                                  color: EighthPageColors
                                                                      .primaryText,
                                                                  fontSize: 12,
                                                                ),
                                                              ),
                                                            ),
                                                            PopupMenuItem(
                                                              value: 'remove',
                                                              height: 30,
                                                              child: Text(
                                                                'Remove from Recent',
                                                                style:
                                                                    TextStyle(
                                                                  color: EighthPageColors
                                                                      .secondaryText,
                                                                  fontSize: 12,
                                                                ),
                                                              ),
                                                            ),
                                                            PopupMenuItem(
                                                              value: 'delete',
                                                              height: 30,
                                                              child: Text(
                                                                'Delete File...',
                                                                style:
                                                                    TextStyle(
                                                                  color: Color(
                                                                    0xFFF87171,
                                                                  ),
                                                                  fontSize: 12,
                                                                ),
                                                              ),
                                                            ),
                                                          ],
                                                          child: const Padding(
                                                            padding:
                                                                EdgeInsets.all(
                                                              6,
                                                            ),
                                                            child: Text(
                                                              '•••',
                                                              style: TextStyle(
                                                                color: EighthPageColors
                                                                    .mutedText,
                                                                fontSize: 12,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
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
  }
}

