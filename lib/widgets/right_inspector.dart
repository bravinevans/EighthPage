import 'package:material_ui/material_ui.dart';

import '../licensing/license_service.dart';
import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';
import '../models/title_page_metadata.dart';
import '../pagination/wga_paginator.dart';
import '../services/production_tools_service.dart';
import '../services/snapshot_service.dart';
import '../theme/app_theme.dart';

class RightInspector extends StatefulWidget {
  const RightInspector({
    super.key,
    required this.document,
    required this.pagination,
    required this.licenseStatus,
    required this.includeTitlePageInPdf,
    required this.showSceneNumbers,
    required this.onlyRevisedPagesInPdf,
    required this.tintRevisionPagesInPdf,
    required this.watermarkText,
    required this.revisionColor,
    required this.revisionDate,
    required this.arePagesLocked,
    required this.snapshots,
    required this.onTitlePageChanged,
    required this.onRevisionColorChanged,
    required this.onRevisionDateChanged,
    required this.onClearAllRevisions,
    required this.onToggleIncludeTitlePage,
    this.onPaperSizeChanged,
    required this.onToggleSceneNumbers,
    required this.onToggleOnlyRevisedPages,
    required this.onToggleTintRevisionPages,
    required this.onWatermarkChanged,
    required this.onLockScenes,
    required this.onUnlockScenes,
    required this.onLockPages,
    required this.onUnlockPages,
    required this.onCreateSnapshot,
    required this.onRestoreSnapshot,
    required this.onDeleteSnapshot,
    this.onDiffSnapshot,
    required this.onExportBreakdownReport,
    this.onExportBreakdownCsv,
    this.onExportCastSummaryCsv,
    this.onExportLocationSummaryCsv,
    required this.onExportPdf,
    required this.onExportFountain,
    required this.onExportFdx,
    required this.onExportTxt,
    required this.onOpenLicenseDialog,
  });

  final ScreenplayDocument document;
  final PaginationResult pagination;
  final LicenseStatus licenseStatus;
  final bool includeTitlePageInPdf;
  final bool showSceneNumbers;
  final bool onlyRevisedPagesInPdf;
  final bool tintRevisionPagesInPdf;
  final String watermarkText;
  final WgaRevisionColor revisionColor;
  final String revisionDate;
  final bool arePagesLocked;
  final List<DraftSnapshot> snapshots;
  final ValueChanged<TitlePageMetadata> onTitlePageChanged;
  final ValueChanged<WgaRevisionColor> onRevisionColorChanged;
  final ValueChanged<String> onRevisionDateChanged;
  final VoidCallback onClearAllRevisions;
  final ValueChanged<bool> onToggleIncludeTitlePage;
  final ValueChanged<ScreenplayPaperSize>? onPaperSizeChanged;
  final ValueChanged<bool> onToggleSceneNumbers;
  final ValueChanged<bool> onToggleOnlyRevisedPages;
  final ValueChanged<bool> onToggleTintRevisionPages;
  final ValueChanged<String> onWatermarkChanged;
  final VoidCallback onLockScenes;
  final VoidCallback onUnlockScenes;
  final VoidCallback onLockPages;
  final VoidCallback onUnlockPages;
  final ValueChanged<String> onCreateSnapshot;
  final ValueChanged<DraftSnapshot> onRestoreSnapshot;
  final ValueChanged<DraftSnapshot> onDeleteSnapshot;
  final ValueChanged<DraftSnapshot>? onDiffSnapshot;
  final VoidCallback onExportBreakdownReport;
  final VoidCallback? onExportBreakdownCsv;
  final VoidCallback? onExportCastSummaryCsv;
  final VoidCallback? onExportLocationSummaryCsv;
  final VoidCallback onExportPdf;
  final VoidCallback onExportFountain;
  final VoidCallback onExportFdx;
  final VoidCallback onExportTxt;
  final VoidCallback onOpenLicenseDialog;

  @override
  State<RightInspector> createState() => _RightInspectorState();
}

class _RightInspectorState extends State<RightInspector> {
  int _tabIndex = 0;

  late final TextEditingController _titleCtrl;
  late final TextEditingController _creditCtrl;
  late final TextEditingController _authorCtrl;
  late final TextEditingController _sourceCtrl;
  late final TextEditingController _dateCtrl;
  late final TextEditingController _contactCtrl;
  late final TextEditingController _copyrightCtrl;
  late final TextEditingController _revDateCtrl;
  late final TextEditingController _watermarkCtrl;
  final TextEditingController _snapshotLabelCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final tp = widget.document.titlePage;
    _titleCtrl = TextEditingController(text: tp.title);
    _creditCtrl = TextEditingController(text: tp.credit);
    _authorCtrl = TextEditingController(text: tp.author);
    _sourceCtrl = TextEditingController(text: tp.source);
    _dateCtrl = TextEditingController(text: tp.draftDate);
    _contactCtrl = TextEditingController(text: tp.contact);
    _copyrightCtrl = TextEditingController(text: tp.copyright);
    _revDateCtrl = TextEditingController(text: widget.revisionDate);
    _watermarkCtrl = TextEditingController(text: widget.watermarkText);
  }

  @override
  void didUpdateWidget(covariant RightInspector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document.id != widget.document.id) {
      final tp = widget.document.titlePage;
      _titleCtrl.text = tp.title;
      _creditCtrl.text = tp.credit;
      _authorCtrl.text = tp.author;
      _sourceCtrl.text = tp.source;
      _dateCtrl.text = tp.draftDate;
      _contactCtrl.text = tp.contact;
      _copyrightCtrl.text = tp.copyright;
      _revDateCtrl.text = widget.revisionDate;
    } else if (oldWidget.revisionDate != widget.revisionDate &&
        _revDateCtrl.text != widget.revisionDate) {
      _revDateCtrl.text = widget.revisionDate;
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _creditCtrl.dispose();
    _authorCtrl.dispose();
    _sourceCtrl.dispose();
    _dateCtrl.dispose();
    _contactCtrl.dispose();
    _copyrightCtrl.dispose();
    _revDateCtrl.dispose();
    _watermarkCtrl.dispose();
    _snapshotLabelCtrl.dispose();
    super.dispose();
  }

  void _emitTitlePage() {
    widget.onTitlePageChanged(
      TitlePageMetadata(
        title: _titleCtrl.text,
        credit: _creditCtrl.text,
        author: _authorCtrl.text,
        source: _sourceCtrl.text,
        draftDate: _dateCtrl.text,
        contact: _contactCtrl.text,
        copyright: _copyrightCtrl.text,
        notes: widget.document.titlePage.notes,
      ),
    );
  }

  int _wordCount() {
    int words = 0;
    for (final el in widget.document.elements) {
      final trimmed = el.text.trim();
      if (trimmed.isEmpty) continue;
      words += trimmed.split(RegExp(r'\s+')).length;
    }
    return words;
  }

  int _sceneCount() {
    return widget.document.elements
        .where((e) => e.type == ScreenplayElementType.sceneHeading)
        .length;
  }

  int _revisedBlockCount() {
    return widget.document.elements.where((e) => e.hasRevisions).length;
  }

  String _shortColorLabel(WgaRevisionColor color) {
    return switch (color) {
      WgaRevisionColor.secondBlue => '2ND BLUE',
      WgaRevisionColor.secondPink => '2ND PINK',
      WgaRevisionColor.secondYellow => '2ND YELLOW',
      WgaRevisionColor.secondGreen => '2ND GREEN',
      WgaRevisionColor.secondGoldenrod => '2ND GOLD',
      _ => color.name.toUpperCase(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final canUsePro = widget.licenseStatus.daysRemaining >= 0;

    return Container(
      width: 288,
      decoration: const BoxDecoration(
        color: EighthPageColors.panelSurface,
        border: Border(
          left: BorderSide(color: EighthPageColors.border, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 36,
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: EighthPageColors.border, width: 1),
              ),
            ),
            child: Row(
              children: [
                _InspectorTab(
                  label: 'Title Page',
                  active: _tabIndex == 0,
                  onTap: () => setState(() => _tabIndex = 0),
                ),
                _InspectorTab(
                  label: 'Production',
                  active: _tabIndex == 1,
                  onTap: () => setState(() => _tabIndex = 1),
                ),
                _InspectorTab(
                  label: 'Export',
                  active: _tabIndex == 2,
                  onTap: () => setState(() => _tabIndex = 2),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: switch (_tabIndex) {
                0 => _buildTitlePageTab(),
                1 => _buildProductionTab(canUsePro),
                _ => _buildExportTab(canUsePro),
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTitlePageTab() {
    final revCount = _revisedBlockCount();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text(
              'WGA REVISION DRAFT COLOR',
              style: TextStyle(
                color: EighthPageColors.secondaryText,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
              ),
            ),
            const Spacer(),
            if (revCount > 0)
              Text(
                '$revCount *',
                style: const TextStyle(
                  color: EighthPageColors.primaryText,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final color in WgaRevisionColor.values)
              InkWell(
                onTap: () => widget.onRevisionColorChanged(color),
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: widget.revisionColor == color
                        ? EighthPageColors.elevatedSurface
                        : EighthPageColors.panelSurface,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: widget.revisionColor == color
                          ? EighthPageColors.focusedBorder
                          : EighthPageColors.border,
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: Color(color.swatchHex),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _shortColorLabel(color),
                        style: TextStyle(
                          color: widget.revisionColor == color
                              ? EighthPageColors.primaryText
                              : EighthPageColors.secondaryText,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        _MetaField(
          label: 'Revision Issue Date (Header)',
          controller: _revDateCtrl,
          onChanged: widget.onRevisionDateChanged,
        ),
        if (revCount > 0) ...[
          _ActionButton(
            label: 'Clear Revision Marks ($revCount blocks)',
            onTap: widget.onClearAllRevisions,
          ),
          const SizedBox(height: 12),
        ] else
          const SizedBox(height: 6),
        const Text(
          'WGA TITLE PAGE METADATA',
          style: TextStyle(
            color: EighthPageColors.secondaryText,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 10),
        _MetaField(
          label: 'Title',
          controller: _titleCtrl,
          onChanged: (_) => _emitTitlePage(),
        ),
        _MetaField(
          label: 'Credit',
          controller: _creditCtrl,
          onChanged: (_) => _emitTitlePage(),
        ),
        _MetaField(
          label: 'Author',
          controller: _authorCtrl,
          onChanged: (_) => _emitTitlePage(),
        ),
        _MetaField(
          label: 'Source',
          controller: _sourceCtrl,
          onChanged: (_) => _emitTitlePage(),
        ),
        _MetaField(
          label: 'Draft Date',
          controller: _dateCtrl,
          onChanged: (_) => _emitTitlePage(),
        ),
        _MetaField(
          label: 'Contact / WGA Reg',
          controller: _contactCtrl,
          maxLines: 3,
          onChanged: (_) => _emitTitlePage(),
        ),
        _MetaField(
          label: 'Copyright',
          controller: _copyrightCtrl,
          onChanged: (_) => _emitTitlePage(),
        ),
      ],
    );
  }

  Widget _buildProductionTab(bool canUsePro) {
    final locked =
        ProductionToolsService.areScenesLocked(widget.document.elements);
    final pagesLocked = widget.arePagesLocked;
    final breakdown = ProductionToolsService.generateBreakdown(
      widget.document.elements,
      widget.pagination,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text(
              'SHOOTING SCRIPT LOCKING',
              style: TextStyle(
                color: EighthPageColors.secondaryText,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
              ),
            ),
            const Spacer(),
            Text(
              locked ? 'LOCKED' : 'UNLOCKED',
              style: TextStyle(
                color: locked
                    ? EighthPageColors.primaryText
                    : EighthPageColors.mutedText,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'Freezes existing scene numbers so inserted scenes receive 4A/4B suffixes without shifting call sheets.',
          style: TextStyle(
            color: EighthPageColors.mutedText,
            fontSize: 11,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _ActionButton(
                label: locked
                    ? 'Number New Scenes (A/B)'
                    : 'Lock Scene Numbers',
                onTap: canUsePro
                    ? widget.onLockScenes
                    : widget.onOpenLicenseDialog,
              ),
            ),
            if (locked) ...[
              const SizedBox(width: 6),
              _ActionButton(
                label: 'Unlock',
                onTap: canUsePro
                    ? widget.onUnlockScenes
                    : widget.onOpenLicenseDialog,
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const Text(
              'LOCKED A-PAGES',
              style: TextStyle(
                color: EighthPageColors.secondaryText,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
              ),
            ),
            const Spacer(),
            Text(
              pagesLocked ? 'LOCKED' : 'UNLOCKED',
              style: TextStyle(
                color: pagesLocked
                    ? EighthPageColors.primaryText
                    : EighthPageColors.mutedText,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'Freezes page breaks so expanded pages become 14A/14B without renumbering later sides.',
          style: TextStyle(
            color: EighthPageColors.mutedText,
            fontSize: 11,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _ActionButton(
                label: pagesLocked ? 'Re-Lock Current Pages' : 'Lock Page Numbers',
                onTap: canUsePro
                    ? widget.onLockPages
                    : widget.onOpenLicenseDialog,
              ),
            ),
            if (pagesLocked) ...[
              const SizedBox(width: 6),
              _ActionButton(
                label: 'Unlock',
                onTap: canUsePro
                    ? widget.onUnlockPages
                    : widget.onOpenLicenseDialog,
              ),
            ],
          ],
        ),
        const SizedBox(height: 18),
        const Text(
          'DRAFT SNAPSHOTS',
          style: TextStyle(
            color: EighthPageColors.secondaryText,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 30,
                child: TextField(
                  controller: _snapshotLabelCtrl,
                  style: const TextStyle(
                    color: EighthPageColors.primaryText,
                    fontSize: 11.5,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Checkpoint label...',
                    hintStyle: const TextStyle(
                      color: EighthPageColors.mutedText,
                      fontSize: 11,
                    ),
                    isDense: true,
                    filled: true,
                    fillColor: EighthPageColors.elevatedSurface,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(4),
                      borderSide: const BorderSide(
                        color: EighthPageColors.border,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(4),
                      borderSide: const BorderSide(
                        color: EighthPageColors.border,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            _ActionButton(
              label: 'Save',
              onTap: () {
                if (!canUsePro) {
                  widget.onOpenLicenseDialog();
                  return;
                }
                widget.onCreateSnapshot(_snapshotLabelCtrl.text);
                _snapshotLabelCtrl.clear();
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (widget.snapshots.isEmpty)
          const Text(
            'No checkpoints saved yet.',
            style: TextStyle(
              color: EighthPageColors.mutedText,
              fontSize: 11,
            ),
          )
        else
          for (final snap in widget.snapshots.take(5))
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              decoration: BoxDecoration(
                color: EighthPageColors.elevatedSurface,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: EighthPageColors.border, width: 1),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          snap.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: EighthPageColors.primaryText,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${snap.pageCount} pg • ${snap.sceneCount} sc • ${snap.createdAt.toString().substring(0, 16)}',
                          style: const TextStyle(
                            color: EighthPageColors.mutedText,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onDiffSnapshot != null)
                    InkWell(
                      onTap: () => widget.onDiffSnapshot!(snap),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        child: Text(
                          'Diff',
                          style: TextStyle(
                            color: EighthPageColors.secondaryText,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  InkWell(
                    onTap: () => widget.onRestoreSnapshot(snap),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: Text(
                        'Restore',
                        style: TextStyle(
                          color: EighthPageColors.primaryText,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => widget.onDeleteSnapshot(snap),
                    child: const Padding(
                      padding: EdgeInsets.only(left: 4),
                      child: Text(
                        '×',
                        style: TextStyle(
                          color: EighthPageColors.mutedText,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        const SizedBox(height: 16),
        Row(
          children: [
            const Text(
              'CAST & LOCATIONS',
              style: TextStyle(
                color: EighthPageColors.secondaryText,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
              ),
            ),
            const Spacer(),
            Text(
              '${breakdown.characters.length} cast • ${breakdown.locations.length} loc',
              style: const TextStyle(
                color: EighthPageColors.mutedText,
                fontSize: 10,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: EighthPageColors.elevatedSurface,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: EighthPageColors.border, width: 1),
          ),
          child: breakdown.characters.isEmpty
              ? const Text(
                  'No speaking characters detected.',
                  style: TextStyle(
                    color: EighthPageColors.mutedText,
                    fontSize: 11,
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final c in breakdown.characters.take(6))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                c.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: EighthPageColors.primaryText,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            Text(
                              '${c.cueCount} lines • ${c.wordCount}w',
                              style: const TextStyle(
                                color: EighthPageColors.mutedText,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 8),
        _ActionButton(
          label: 'Export Breakdown Report (.txt)',
          onTap: widget.onExportBreakdownReport,
        ),
        if (widget.onExportBreakdownCsv != null) ...[
          const SizedBox(height: 6),
          _ActionButton(
            label: 'Export Scene Breakdown (.csv)',
            onTap: widget.onExportBreakdownCsv!,
          ),
        ],
        if (widget.onExportCastSummaryCsv != null) ...[
          const SizedBox(height: 6),
          _ActionButton(
            label: 'Export Cast Summary (.csv)',
            onTap: widget.onExportCastSummaryCsv!,
          ),
        ],
        if (widget.onExportLocationSummaryCsv != null) ...[
          const SizedBox(height: 6),
          _ActionButton(
            label: 'Export Location Summary (.csv)',
            onTap: widget.onExportLocationSummaryCsv!,
          ),
        ],
        const SizedBox(height: 16),
        ..._buildScriptHealthSection(breakdown),
      ],
    );
  }

  List<Widget> _buildScriptHealthSection(ScriptBreakdownReport breakdown) {
    final issues = ProductionToolsService.auditScriptHealth(
      widget.document.elements,
      widget.pagination,
      breakdown: breakdown,
    );
    return [
      Row(
        children: [
          const Text(
            'SCRIPT HEALTH',
            style: TextStyle(
              color: EighthPageColors.secondaryText,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.8,
            ),
          ),
          const Spacer(),
          Text(
            issues.isEmpty
                ? 'CLEAN'
                : '${issues.length} ${issues.length == 1 ? 'note' : 'notes'}',
            style: TextStyle(
              color: issues.isEmpty
                  ? EighthPageColors.mutedText
                  : EighthPageColors.primaryText,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: EighthPageColors.elevatedSurface,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: EighthPageColors.border, width: 1),
        ),
        child: issues.isEmpty
            ? const Text(
                'No heading or cast issues found.',
                style: TextStyle(
                  color: EighthPageColors.mutedText,
                  fontSize: 11,
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final issue in issues.take(8))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  issue.message,
                                  style: const TextStyle(
                                    color: EighthPageColors.primaryText,
                                    fontSize: 10.5,
                                    height: 1.25,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'p. ${widget.pagination.labelForPageNumber(issue.page)}',
                                style: const TextStyle(
                                  color: EighthPageColors.mutedText,
                                  fontSize: 9.5,
                                ),
                              ),
                            ],
                          ),
                          if (issue.detail != null) ...[
                            const SizedBox(height: 1),
                            Text(
                              issue.detail!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: EighthPageColors.mutedText,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  if (issues.length > 8)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        '+${issues.length - 8} more notes',
                        style: const TextStyle(
                          color: EighthPageColors.mutedText,
                          fontSize: 10,
                        ),
                      ),
                    ),
                ],
              ),
      ),
    ];
  }

  Widget _buildExportTab(bool canUsePro) {
    final pages = widget.pagination.totalPages;
    final eighth = widget.pagination.eighthPagesLabel;
    final revisedPageCount =
        widget.pagination.pages.where((p) => p.hasRevisions).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'SCRIPT METRICS',
          style: TextStyle(
            color: EighthPageColors.secondaryText,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: EighthPageColors.elevatedSurface,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: EighthPageColors.border, width: 1),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _StatChip(label: 'PAGES', value: '$eighth pg'),
              _StatChip(label: 'SCENES', value: '${_sceneCount()}'),
              _StatChip(label: 'WORDS', value: '${_wordCount()}'),
              _StatChip(label: 'RUNTIME', value: '~$pages m'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'PDF OPTIONS',
          style: TextStyle(
            color: EighthPageColors.secondaryText,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Paper Size',
                style: TextStyle(
                  color: EighthPageColors.primaryText,
                  fontSize: 12,
                ),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: EighthPageColors.deskVoid,
                border: Border.all(color: EighthPageColors.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final size in ScreenplayPaperSize.values)
                    InkWell(
                      onTap: widget.onPaperSizeChanged == null
                          ? null
                          : () => widget.onPaperSizeChanged!(size),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: widget.document.paperSize == size
                              ? EighthPageColors.elevatedSurface
                              : Colors.transparent,
                          border: Border(
                            right: size == ScreenplayPaperSize.usLetter
                                ? const BorderSide(color: EighthPageColors.border)
                                : BorderSide.none,
                          ),
                        ),
                        child: Text(
                          size.label,
                          style: TextStyle(
                            color: widget.document.paperSize == size
                                ? EighthPageColors.primaryText
                                : EighthPageColors.secondaryText,
                            fontSize: 11,
                            fontWeight: widget.document.paperSize == size
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _ToggleRow(
          label: 'Include WGA Title Page',
          value: widget.includeTitlePageInPdf,
          onChanged: widget.onToggleIncludeTitlePage,
        ),
        const SizedBox(height: 6),
        _ToggleRow(
          label: 'Print Scene Numbers',
          value: widget.showSceneNumbers,
          onChanged: widget.onToggleSceneNumbers,
        ),
        const SizedBox(height: 6),
        _ToggleRow(
          label: revisedPageCount > 0
              ? 'Revised Pages Only ($revisedPageCount pg)'
              : 'Revised Pages Only (*)',
          value: widget.onlyRevisedPagesInPdf,
          onChanged: widget.onToggleOnlyRevisedPages,
        ),
        const SizedBox(height: 6),
        _ToggleRow(
          label: 'Tint Revised PDF Pages',
          value: widget.tintRevisionPagesInPdf,
          onChanged: widget.onToggleTintRevisionPages,
        ),
        const SizedBox(height: 10),
        _MetaField(
          label: canUsePro ? 'PDF Watermark (Optional)' : 'PDF Watermark (Pro)',
          controller: _watermarkCtrl,
          enabled: canUsePro,
          onChanged: widget.onWatermarkChanged,
        ),
        const SizedBox(height: 14),
        const Text(
          'EXPORT DELIVERABLES',
          style: TextStyle(
            color: EighthPageColors.secondaryText,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 8),
        _ExportActionTile(
          title: 'Hollywood PDF (.pdf)',
          subtitle: widget.document.paperSize.pdfSubtitle,
          badge: 'PDF',
          onTap: widget.onExportPdf,
        ),
        const SizedBox(height: 8),
        _ExportActionTile(
          title: 'Fountain Markup (.fountain)',
          subtitle: 'Canonical UTF-8 open screenplay',
          badge: 'FOUNTAIN',
          onTap: widget.onExportFountain,
        ),
        const SizedBox(height: 8),
        _ExportActionTile(
          title: 'Final Draft XML (.fdx)',
          subtitle: canUsePro
              ? 'Industry production exchange'
              : 'Requires Pro license key',
          badge: canUsePro ? 'FDX' : 'PRO',
          locked: !canUsePro,
          onTap: canUsePro ? widget.onExportFdx : widget.onOpenLicenseDialog,
        ),
        const SizedBox(height: 8),
        _ExportActionTile(
          title: 'Plain Text (.txt)',
          subtitle: 'Clean reading script dump',
          badge: 'TXT',
          onTap: widget.onExportTxt,
        ),
        if (widget.onExportBreakdownCsv != null) ...[
          const SizedBox(height: 8),
          _ExportActionTile(
            title: 'Scene Breakdown (.csv)',
            subtitle: 'Spreadsheet report with eighths & cast',
            badge: 'CSV',
            onTap: widget.onExportBreakdownCsv!,
          ),
        ],
        if (widget.onExportCastSummaryCsv != null) ...[
          const SizedBox(height: 8),
          _ExportActionTile(
            title: 'Cast Summary (.csv)',
            subtitle: 'Distinct scenes, cues & words per role',
            badge: 'CSV',
            onTap: widget.onExportCastSummaryCsv!,
          ),
        ],
        if (widget.onExportLocationSummaryCsv != null) ...[
          const SizedBox(height: 8),
          _ExportActionTile(
            title: 'Location Summary (.csv)',
            subtitle: 'INT/EXT, locations & scene counts',
            badge: 'CSV',
            onTap: widget.onExportLocationSummaryCsv!,
          ),
        ],
      ],
    );
  }
}

class _InspectorTab extends StatelessWidget {
  const _InspectorTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? EighthPageColors.elevatedSurface
                : EighthPageColors.panelSurface,
            border: Border(
              bottom: BorderSide(
                color: active
                    ? EighthPageColors.primaryText
                    : Colors.transparent,
                width: 1.5,
              ),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active
                  ? EighthPageColors.primaryText
                  : EighthPageColors.secondaryText,
              fontSize: 11,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: EighthPageColors.elevatedSurface,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: EighthPageColors.border, width: 1),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: EighthPageColors.primaryText,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _MetaField extends StatelessWidget {
  const _MetaField({
    required this.label,
    required this.controller,
    required this.onChanged,
    this.maxLines = 1,
    this.enabled = true,
  });

  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final int maxLines;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: EighthPageColors.secondaryText,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 4),
          TextField(
            controller: controller,
            enabled: enabled,
            maxLines: maxLines,
            onChanged: onChanged,
            style: const TextStyle(
              color: EighthPageColors.primaryText,
              fontSize: 12,
            ),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: EighthPageColors.elevatedSurface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 7,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
                borderSide: const BorderSide(color: EighthPageColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
                borderSide: const BorderSide(color: EighthPageColors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
                borderSide: const BorderSide(
                  color: EighthPageColors.focusedBorder,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: EighthPageColors.mutedText,
            fontSize: 9.5,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            color: EighthPageColors.primaryText,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: EighthPageColors.elevatedSurface,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: EighthPageColors.border, width: 1),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: EighthPageColors.primaryText,
                  fontSize: 11.5,
                ),
              ),
            ),
            Text(
              value ? 'ON' : 'OFF',
              style: TextStyle(
                color: value
                    ? EighthPageColors.primaryText
                    : EighthPageColors.mutedText,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExportActionTile extends StatelessWidget {
  const _ExportActionTile({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.onTap,
    this.locked = false,
  });

  final String title;
  final String subtitle;
  final String badge;
  final VoidCallback onTap;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: EighthPageColors.elevatedSurface,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: EighthPageColors.border, width: 1),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: locked
                          ? EighthPageColors.secondaryText
                          : EighthPageColors.primaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: EighthPageColors.mutedText,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: EighthPageColors.panelSurface,
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: EighthPageColors.border, width: 1),
              ),
              child: Text(
                badge,
                style: const TextStyle(
                  color: EighthPageColors.secondaryText,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
