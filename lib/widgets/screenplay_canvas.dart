import 'package:material_ui/material_ui.dart';

import '../models/screenplay_document.dart';
import '../models/screenplay_editor_controller.dart';
import '../models/screenplay_element.dart';
import '../pagination/wga_paginator.dart';
import '../services/production_tools_service.dart';
import '../theme/app_theme.dart';
import 'element_autocomplete.dart';
import 'page_break_marker.dart';
import 'screenplay_block_row.dart';

class _HighlightTextController extends TextEditingController {
  _HighlightTextController({super.text});

  static final RegExp _fountainTokenRegex = RegExp(
    r'(\\\*|\\_|\\\||\[\[.*?\]\]|\*\*\*(.+?)\*\*\*|\*\*(.+?)\*\*|\*(.+?)\*|_(.+?)_)',
  );

  String searchQuery = '';
  bool searchMatchCase = false;
  int? activeStartOffset;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (text.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final tags = <({int start, int end, int flags})>[];
    // Bit flags: 1=bold, 2=italic, 4=underline, 8=muted, 16=match, 32=active, 64=composing
    for (final m in _fountainTokenRegex.allMatches(text)) {
      final full = m.group(0)!;
      if (full == r'\*' || full == r'\_' || full == r'\|') {
        tags.add((start: m.start, end: m.start + 1, flags: 8));
      } else if (full.startsWith('[[') && full.endsWith(']]')) {
        tags.add((start: m.start, end: m.end, flags: 2 | 8));
      } else if (m.group(2) != null) {
        tags.add((start: m.start, end: m.start + 3, flags: 8));
        tags.add((start: m.start + 3, end: m.end - 3, flags: 1 | 2));
        tags.add((start: m.end - 3, end: m.end, flags: 8));
      } else if (m.group(3) != null) {
        tags.add((start: m.start, end: m.start + 2, flags: 8));
        tags.add((start: m.start + 2, end: m.end - 2, flags: 1));
        tags.add((start: m.end - 2, end: m.end, flags: 8));
      } else if (m.group(4) != null) {
        tags.add((start: m.start, end: m.start + 1, flags: 8));
        tags.add((start: m.start + 1, end: m.end - 1, flags: 2));
        tags.add((start: m.end - 1, end: m.end, flags: 8));
      } else if (m.group(5) != null) {
        tags.add((start: m.start, end: m.start + 1, flags: 8));
        tags.add((start: m.start + 1, end: m.end - 1, flags: 4));
        tags.add((start: m.end - 1, end: m.end, flags: 8));
      }
    }

    if (searchQuery.isNotEmpty) {
      final haystack = searchMatchCase ? text : text.toLowerCase();
      final needle = searchMatchCase ? searchQuery : searchQuery.toLowerCase();
      if (needle.isNotEmpty) {
        if (!searchMatchCase &&
            (haystack.length != text.length ||
                needle.length != searchQuery.length)) {
          final rx = RegExp(RegExp.escape(searchQuery), caseSensitive: false);
          for (final m in rx.allMatches(text)) {
            if (m.end <= m.start) continue;
            final isCurrent = activeStartOffset == m.start;
            tags.add((start: m.start, end: m.end, flags: isCurrent ? 32 : 16));
          }
        } else {
          int cursor = 0;
          while (cursor <= haystack.length - needle.length) {
            final idx = haystack.indexOf(needle, cursor);
            if (idx < 0) break;
            final end = idx + searchQuery.length;
            final isCurrent = activeStartOffset == idx;
            tags.add((start: idx, end: end, flags: isCurrent ? 32 : 16));
            cursor = idx + needle.length;
          }
        }
      }
    }

    if (tags.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final composing = value.composing;
    if (withComposing && composing.isValid && !composing.isCollapsed) {
      final cs = composing.start.clamp(0, text.length);
      final ce = composing.end.clamp(cs, text.length);
      if (ce > cs) {
        tags.add((start: cs, end: ce, flags: 64));
      }
    }

    final boundsSet = <int>{0, text.length};
    for (final t in tags) {
      if (t.start >= 0 && t.start <= text.length) boundsSet.add(t.start);
      if (t.end >= 0 && t.end <= text.length) boundsSet.add(t.end);
    }
    final bounds = boundsSet.toList()..sort();
    final baseStyle = style ?? const TextStyle();
    final spans = <InlineSpan>[];

    for (int i = 0; i < bounds.length - 1; i++) {
      final a = bounds[i];
      final b = bounds[i + 1];
      if (b <= a) continue;
      int mask = 0;
      for (final t in tags) {
        if (t.start <= a && t.end >= b) {
          mask |= t.flags;
        }
      }
      if (mask == 0) {
        spans.add(TextSpan(text: text.substring(a, b), style: baseStyle));
        continue;
      }
      var s = baseStyle;
      if ((mask & 1) != 0) s = s.copyWith(fontWeight: FontWeight.w700);
      if ((mask & 2) != 0) s = s.copyWith(fontStyle: FontStyle.italic);
      if ((mask & 4) != 0 || (mask & 64) != 0) {
        s = s.copyWith(decoration: TextDecoration.underline);
      }
      if ((mask & 8) != 0) {
        s = s.copyWith(color: baseStyle.color?.withValues(alpha: 0.35));
      }
      if ((mask & 32) != 0) {
        s = s.copyWith(
          color: const Color(0xFF09090B),
          backgroundColor: const Color(0xFFFB923C),
          fontWeight: FontWeight.bold,
        );
      } else if ((mask & 16) != 0) {
        s = s.copyWith(
          color: const Color(0xFF09090B),
          backgroundColor: const Color(0xFFFDE047),
        );
      }
      spans.add(TextSpan(text: text.substring(a, b), style: s));
    }

    return TextSpan(children: spans, style: baseStyle);
  }
}

typedef ControllerMap = Map<String, _HighlightTextController>;
typedef FocusNodeMap = Map<String, FocusNode>;
typedef GlobalKeyMap = Map<String, GlobalKey>;

sealed class _CanvasEntry {
  const _CanvasEntry();
}

class _PageBreakEntry extends _CanvasEntry {
  const _PageBreakEntry({
    required this.nextPageNumber,
    this.nextPageLabel,
    this.revisionBanner,
    this.continuedCharacter,
  });

  final int nextPageNumber;
  final String? nextPageLabel;
  final String? revisionBanner;
  final String? continuedCharacter;
}

class _SingleElementEntry extends _CanvasEntry {
  const _SingleElementEntry({
    required this.elementIndex,
    this.sceneLabel,
  });

  final int elementIndex;
  final String? sceneLabel;
}

class _DualDialogueEntry extends _CanvasEntry {
  const _DualDialogueEntry({
    required this.leftStart,
    required this.leftEnd,
    required this.rightStart,
    required this.rightEnd,
  });

  final int leftStart;
  final int leftEnd;
  final int rightStart;
  final int rightEnd;
}

class ScreenplayCanvas extends StatefulWidget {
  const ScreenplayCanvas({
    super.key,
    required this.controller,
    required this.pagination,
    required this.zoom,
    required this.nightPaperMode,
    required this.showSceneNumbers,
    this.revisionDate = '',
    this.typewriterMode = false,
    this.suppressAutofocus = false,
    this.searchQuery = '',
    this.searchMatchCase = false,
    this.activeMatch,
    this.scrollController,
    this.paperSize = ScreenplayPaperSize.usLetter,
  });

  final ScreenplayEditorController controller;
  final PaginationResult pagination;
  final double zoom;
  final bool nightPaperMode;
  final bool showSceneNumbers;
  final String revisionDate;
  final bool typewriterMode;
  final bool suppressAutofocus;
  final String searchQuery;
  final bool searchMatchCase;
  final FindMatch? activeMatch;
  final ScrollController? scrollController;
  final ScreenplayPaperSize paperSize;

  @override
  State<ScreenplayCanvas> createState() => ScreenplayCanvasState();
}

class ScreenplayCanvasState extends State<ScreenplayCanvas> {
  final ControllerMap _textControllers = {};
  final FocusNodeMap _focusNodes = {};
  final GlobalKeyMap _itemKeys = {};

  List<String> _suggestions = const [];
  int _selectedSuggestion = 0;
  String? _autocompleteElementId;
  int _lastStructureVersion = -1;
  int _lastFocusedIndex = -1;
  List<_CanvasEntry> _latestEntries = const [];
  ScrollController? _fallbackScrollController;
  final Map<String, VoidCallback> _focusListeners = {};
  final Map<String, double> _rowMaxWidths = {};
  bool _suppressAutoFocusSync = false;
  int _focusGeneration = 0;

  ScrollController get _activeScrollController =>
      widget.scrollController ??
      (_fallbackScrollController ??= ScrollController());

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onDocumentChanged);
    _syncControllers();
    _lastStructureVersion = widget.controller.structureVersion;
    _lastFocusedIndex = widget.controller.focusedIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.suppressAutofocus) return;
      final primary = FocusManager.instance.primaryFocus;
      final hasTextFocus = primary?.context?.widget is EditableText;
      if (!hasTextFocus) {
        focusCurrentElement();
      }
    });
  }

  @override
  void didUpdateWidget(covariant ScreenplayCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onDocumentChanged);
      widget.controller.addListener(_onDocumentChanged);
      _syncControllers();
      _lastStructureVersion = widget.controller.structureVersion;
      _lastFocusedIndex = widget.controller.focusedIndex;
      _anchorEntryIndex = 0;
      _anchorEpoch++;
      _cachedEntries = null;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onDocumentChanged);
    for (final c in _textControllers.values) {
      c.dispose();
    }
    for (final entry in _focusNodes.entries) {
      final listener = _focusListeners[entry.key];
      if (listener != null) {
        entry.value.removeListener(listener);
      }
      entry.value.dispose();
    }
    _focusListeners.clear();
    _fallbackScrollController?.dispose();
    super.dispose();
  }

  void _onDocumentChanged() {
    final structVer = widget.controller.structureVersion;
    final focusIdx = widget.controller.focusedIndex;
    final focusChanged = focusIdx != _lastFocusedIndex;
    final needsRebuild = structVer != _lastStructureVersion ||
        focusChanged ||
        _autocompleteElementId != null;
    if (needsRebuild) {
      _syncControllers();
      _lastStructureVersion = structVer;
      _lastFocusedIndex = focusIdx;
      if (mounted) {
        setState(() {});
      }
      if (focusChanged && !widget.suppressAutofocus && !_suppressAutoFocusSync) {
        final primary = FocusManager.instance.primaryFocus;
        final hasCanvasFocus = _focusNodes.values.any((n) => n.hasFocus);
        final hasOtherEditableFocus =
            !hasCanvasFocus && primary?.context?.widget is EditableText;
        if (!hasOtherEditableFocus) {
          final els = widget.controller.elements;
          if (focusIdx >= 0 && focusIdx < els.length) {
            _scheduleFocusAndSelection(
              els[focusIdx].id,
              cursorOffset: els[focusIdx].text.length,
            );
          }
        }
      }
    }
  }

  void _handleNodeFocusChanged(String elementId) {
    final node = _focusNodes[elementId];
    if (!mounted || node == null || !node.hasFocus) return;
    final idx = widget.controller.elements.indexWhere((e) => e.id == elementId);
    if (idx < 0) return;
    if (_autocompleteElementId != null && _autocompleteElementId != elementId) {
      _clearAutocomplete();
    }
    if (widget.controller.focusedIndex != idx) {
      _suppressAutoFocusSync = true;
      try {
        widget.controller.setFocusedIndex(idx);
      } finally {
        _suppressAutoFocusSync = false;
      }
      if (mounted) setState(() {});
    }
  }

  EditorStepOutcome _runCanvasAction(EditorStepOutcome Function() action) {
    _suppressAutoFocusSync = true;
    try {
      return action();
    } finally {
      _suppressAutoFocusSync = false;
    }
  }

  void _syncControllers() {
    final activeIds = <String>{};
    for (final el in widget.controller.elements) {
      activeIds.add(el.id);
      final existing = _textControllers[el.id];
      if (existing == null) {
        _textControllers[el.id] = _HighlightTextController(text: el.text);
      } else if (existing.text != el.text) {
        final prevSel = existing.selection;
        final prevLen = existing.text.length;
        final safeBase = prevSel.isValid
            ? prevSel.baseOffset.clamp(0, el.text.length)
            : el.text.length;
        final safeExtent = prevSel.isValid
            ? prevSel.extentOffset.clamp(0, el.text.length)
            : safeBase;
        final nextSel = (prevLen == el.text.length && prevSel.isValid)
            ? TextSelection(
                baseOffset: safeBase,
                extentOffset: safeExtent,
                affinity: prevSel.affinity,
                isDirectional: prevSel.isDirectional,
              )
            : TextSelection.collapsed(offset: safeBase);
        final composing = existing.value.composing;
        final validComposing = composing.isValid &&
                composing.start >= 0 &&
                composing.end <= el.text.length
            ? composing
            : TextRange.empty;
        existing.value = TextEditingValue(
          text: el.text,
          selection: nextSel,
          composing: validComposing,
        );
      }
      if (!_focusNodes.containsKey(el.id)) {
        final node = FocusNode();
        final id = el.id;
        void listener() => _handleNodeFocusChanged(id);
        node.addListener(listener);
        _focusNodes[id] = node;
        _focusListeners[id] = listener;
      }
      _itemKeys.putIfAbsent(el.id, () => GlobalKey());
    }

    final staleIds =
        _textControllers.keys.where((id) => !activeIds.contains(id)).toList();
    for (final id in staleIds) {
      _textControllers.remove(id)?.dispose();
      final listener = _focusListeners.remove(id);
      final node = _focusNodes.remove(id);
      if (node != null && listener != null) {
        node.removeListener(listener);
      }
      node?.dispose();
      _itemKeys.remove(id);
      _rowMaxWidths.remove(id);
    }
  }

  void _scheduleFocusAndSelection(
    String elementId, {
    int? cursorOffset,
    int? extentOffset,
    bool keepVisible = false,
  }) {
    final fgen = ++_focusGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || fgen != _focusGeneration) return;
      final ctrl = _textControllers[elementId];
      final node = _focusNodes[elementId];
      if (ctrl != null && cursorOffset != null) {
        final safeBase = cursorOffset.clamp(0, ctrl.text.length);
        final safeExtent =
            (extentOffset ?? safeBase).clamp(0, ctrl.text.length);
        ctrl.selection = TextSelection(
          baseOffset: safeBase,
          extentOffset: safeExtent,
        );
      }
      node?.requestFocus();
      if (keepVisible || widget.typewriterMode) {
        final ctx = _itemKeys[elementId]?.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            alignment: widget.typewriterMode ? 0.40 : 0.0,
            alignmentPolicy: widget.typewriterMode
                ? ScrollPositionAlignmentPolicy.explicit
                : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          );
        }
      }
    });
  }

  void focusCurrentElement({int? cursorOffset}) {
    final els = widget.controller.elements;
    if (els.isEmpty) return;
    final idx = widget.controller.focusedIndex.clamp(0, els.length - 1);
    final el = els[idx];
    if (mounted) setState(() {});
    _scheduleFocusAndSelection(
      el.id,
      cursorOffset: cursorOffset ?? el.text.length,
    );
  }

  List<_CanvasEntry>? _cachedEntries;
  Object? _cachedController;
  int _cachedStructVer = -1;
  Object? _cachedPagination;
  String _cachedRevDate = '';
  String _cachedActiveRevKey = '';
  int _cachedElementsLen = -1;
  String? _cachedFirstId;
  String? _cachedLastId;
  int _anchorEntryIndex = 0;
  int _anchorEpoch = 0;
  int _scrollGeneration = 0;

  Future<void> scrollToElement(
    String elementId, {
    bool stealFocus = true,
    int? cursorOffset,
    int? selectStart,
    int? selectEnd,
    bool updateFocusedIndex = true,
  }) async {
    final gen = ++_scrollGeneration;
    final els = widget.controller.elements;
    final idx = els.indexWhere((el) => el.id == elementId);
    if (idx < 0) return;
    if (updateFocusedIndex) {
      _suppressAutoFocusSync = true;
      try {
        widget.controller.setFocusedIndex(idx);
      } finally {
        _suppressAutoFocusSync = false;
      }
    }
    if (mounted) setState(() {});

    void finalize() {
      if (!mounted || gen != _scrollGeneration) return;
      final ctrl = _textControllers[elementId];
      if (ctrl != null && selectStart != null && selectEnd != null) {
        final s = selectStart.clamp(0, ctrl.text.length);
        final e = selectEnd.clamp(s, ctrl.text.length);
        ctrl.selection = TextSelection(baseOffset: s, extentOffset: e);
      } else if (ctrl != null && cursorOffset != null) {
        ctrl.selection = TextSelection.collapsed(
          offset: cursorOffset.clamp(0, ctrl.text.length),
        );
      }
      if (stealFocus) {
        _focusNodes[elementId]?.requestFocus();
      }
      final ctx = _itemKeys[elementId]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          alignment: 0.12,
        );
      }
    }

    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || gen != _scrollGeneration) return;

    if (_itemKeys[elementId]?.currentContext != null) {
      finalize();
      return;
    }

    if (_latestEntries.isNotEmpty) {
      final entryIdx = _latestEntries.indexWhere((entry) {
        if (entry is _SingleElementEntry) return entry.elementIndex == idx;
        if (entry is _DualDialogueEntry) {
          return idx >= entry.leftStart && idx < entry.rightEnd;
        }
        return false;
      });

      if (entryIdx >= 0) {
        final sc = _activeScrollController;
        if (sc.hasClients) {
          final clamped = 0.0.clamp(
            sc.position.minScrollExtent,
            sc.position.maxScrollExtent,
          );
          if ((sc.position.pixels - clamped).abs() >= 1.0) {
            sc.jumpTo(clamped);
          }
        }
        if (mounted) {
          setState(() {
            _anchorEntryIndex = entryIdx;
            _anchorEpoch++;
          });
        }
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || gen != _scrollGeneration) return;
      }
    }

    finalize();
  }

  void _applyOutcome(EditorStepOutcome outcome, {bool keepVisible = false}) {
    final elements = widget.controller.elements;
    if (outcome.focusedIndex < 0 || outcome.focusedIndex >= elements.length) {
      return;
    }
    final target = elements[outcome.focusedIndex];
    if (mounted) setState(() {});

    int? resolvedCursor = outcome.cursorOffset;
    if (outcome.verticalDelta != null && resolvedCursor != null) {
      final geom = BlockGeometry.forElement(
        target,
        compact: target.isDualDialogue,
        rightDeltaPt: widget.paperSize.rightMarginDeltaPt,
      );
      final maxWidth = _rowMaxWidths[target.id] ??
          ((widget.paperSize.pageWidthPt * widget.zoom - 2.0) -
              (geom.leftPt + geom.rightPt) * widget.zoom);
      final style = EighthPageTheme.screenplayTextStyle(
        nightMode: widget.nightPaperMode,
        zoom: widget.zoom,
        bold: geom.bold,
        italic: geom.italic,
      );
      resolvedCursor = ScreenplayBlockRow.offsetForVisualLine(
        text: target.text,
        style: style,
        textAlign: geom.textAlign,
        maxWidth: maxWidth,
        targetColumn: resolvedCursor,
        lastLine: outcome.verticalDelta! < 0,
      );
    }

    if (keepVisible && _itemKeys[target.id]?.currentContext == null) {
      scrollToElement(
        target.id,
        stealFocus: true,
        cursorOffset: resolvedCursor,
        updateFocusedIndex: false,
      );
    } else {
      _scheduleFocusAndSelection(
        target.id,
        cursorOffset: resolvedCursor,
        keepVisible: keepVisible,
      );
    }

    if (outcome.openAutocomplete) {
      _refreshAutocomplete(target);
    } else {
      _clearAutocomplete();
    }
  }

  void _refreshAutocomplete(ScreenplayElement el) {
    final next = ScreenplayAutocompleteExtractor.suggestionsFor(
      elementType: el.type,
      currentText: el.text,
      allElements: widget.controller.elements,
    );
    setState(() {
      _autocompleteElementId = next.isEmpty ? null : el.id;
      _suggestions = next;
      _selectedSuggestion = 0;
    });
  }

  void _clearAutocomplete() {
    if (_suggestions.isEmpty && _autocompleteElementId == null) return;
    setState(() {
      _suggestions = const [];
      _autocompleteElementId = null;
      _selectedSuggestion = 0;
    });
  }

  double _topGapLines(int index, List<ScreenplayElement> elements) {
    if (index == 0) return 0.0;
    final curr = elements[index];
    final prev = elements[index - 1];
    if (curr.type == ScreenplayElementType.sceneHeading) return 2.0;
    if ((prev.type == ScreenplayElementType.character ||
            prev.type == ScreenplayElementType.parenthetical) &&
        (curr.type == ScreenplayElementType.dialogue ||
            curr.type == ScreenplayElementType.parenthetical)) {
      return 0.0;
    }
    return 1.0;
  }

  String? _continuedCharacterAtPage(int pageNumber) {
    if (pageNumber < 2 || pageNumber > widget.pagination.pages.length) {
      return null;
    }
    final page = widget.pagination.pages[pageNumber - 1];
    if (page.lines.isEmpty) return null;
    final first = page.lines.first;
    if (first.isContinuationMarker &&
        first.type == ScreenplayElementType.character) {
      final hasFollowingSpeech = page.lines.skip(1).any(
        (l) =>
            !l.isContinuationMarker &&
            (l.type == ScreenplayElementType.dialogue ||
                l.type == ScreenplayElementType.parenthetical),
      );
      if (!hasFollowingSpeech) return null;
      return first.text.replaceAll(RegExp(r"\s*\(CONT'D\)\s*$"), '').trim();
    }
    return null;
  }

  int _dialogueBlockEnd(int charIndex, List<ScreenplayElement> elements) {
    int end = charIndex + 1;
    while (end < elements.length &&
        (elements[end].type == ScreenplayElementType.dialogue ||
            elements[end].type == ScreenplayElementType.parenthetical)) {
      end++;
    }
    return end;
  }

  Widget _buildRowWidget(
    int i,
    List<ScreenplayElement> elements,
    int focusedIndex,
    double zoom, {
    String? sceneLabel,
    bool compactColumn = false,
  }) {
    final el = elements[i];
    final isAutoTarget = _autocompleteElementId == el.id;
    final ctrl = _textControllers[el.id]!
      ..searchQuery = widget.searchQuery
      ..searchMatchCase = widget.searchMatchCase
      ..activeStartOffset =
          (widget.activeMatch?.elementId == el.id)
              ? widget.activeMatch!.startOffset
              : null;
    return KeyedSubtree(
      key: _itemKeys[el.id],
      child: ScreenplayBlockRow(
        element: el,
        isFocused: i == focusedIndex,
        controller: ctrl,
        focusNode: _focusNodes[el.id]!,
        zoom: zoom,
        nightPaperMode: widget.nightPaperMode,
        topGapLines: compactColumn && el.type == ScreenplayElementType.character
            ? 0.0
            : _topGapLines(i, elements),
        showSceneNumbers: widget.showSceneNumbers,
        sceneNumberLabel: sceneLabel,
        compactColumn: compactColumn,
        paperSize: widget.paperSize,
        suggestions: isAutoTarget ? _suggestions : const [],
        selectedSuggestionIndex: isAutoTarget ? _selectedSuggestion : 0,
        onChanged: (val) {
          final curSel = _textControllers[el.id]?.selection;
          final curOff =
              (curSel != null && curSel.isValid) ? curSel.baseOffset : null;
          final outcome = _runCanvasAction(
            () => widget.controller.onTextChanged(
              i,
              val,
              cursorOffset: curOff,
            ),
          );
          if (outcome.cursorOffset != null) {
            _applyOutcome(outcome);
          } else if (outcome.openAutocomplete) {
            _refreshAutocomplete(widget.controller.elements[i]);
          } else {
            _clearAutocomplete();
          }
          if (widget.typewriterMode) {
            final ctx = _itemKeys[el.id]?.currentContext;
            if (ctx != null) {
              Scrollable.ensureVisible(
                ctx,
                duration: const Duration(milliseconds: 90),
                curve: Curves.easeOut,
                alignment: 0.40,
                alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
              );
            }
          }
        },
        onEnterPressed: (start, end) {
          final outcome = _runCanvasAction(
            () => widget.controller.handleEnter(
              i,
              cursorOffset: start,
              selectionEnd: end,
            ),
          );
          _applyOutcome(outcome, keepVisible: true);
        },
        onTabPressed: (cursorOffset) {
          final outcome = _runCanvasAction(
            () => widget.controller.handleTab(i, cursorOffset: cursorOffset),
          );
          _applyOutcome(outcome);
        },
        onShiftTabPressed: (cursorOffset) {
          final outcome = _runCanvasAction(
            () => widget.controller.handleShiftTab(
              i,
              cursorOffset: cursorOffset,
            ),
          );
          _applyOutcome(outcome);
        },
        onBackspaceEmpty: () {
          final outcome = _runCanvasAction(
            () => widget.controller.deleteEmptyElement(i),
          );
          _applyOutcome(outcome, keepVisible: true);
        },
        onBackspaceAtStart: () {
          final outcome = _runCanvasAction(
            () => widget.controller.mergeWithPrevious(i),
          );
          _applyOutcome(outcome, keepVisible: true);
        },
        onDeleteAtEnd: () {
          final outcome = _runCanvasAction(
            () => widget.controller.deleteForwardAtEnd(i),
          );
          _applyOutcome(outcome, keepVisible: true);
        },
        onMoveVertical: (delta, columnOffset) {
          final outcome = _runCanvasAction(
            () => widget.controller.moveFocusVertical(i, delta, columnOffset),
          );
          _applyOutcome(outcome, keepVisible: true);
        },
        onMoveHorizontal: (delta) {
          final outcome = _runCanvasAction(
            () => widget.controller.moveFocusHorizontal(i, delta),
          );
          _applyOutcome(outcome, keepVisible: true);
        },
        onLayoutWidth: (elementId, width) {
          _rowMaxWidths[elementId] = width;
        },
        onMoveSuggestion: (delta) {
          if (_suggestions.isEmpty) return;
          setState(() {
            _selectedSuggestion =
                (_selectedSuggestion + delta) % _suggestions.length;
          });
        },
        onDismissSuggestions: _clearAutocomplete,
        onToggleRevision: () => widget.controller.toggleElementRevision(i),
        onTapElement: (baseOffset, extentOffset) {
          final ctrl = _textControllers[el.id];
          if (ctrl != null) {
            final safeBase = baseOffset.clamp(0, ctrl.text.length);
            final safeExtent = extentOffset.clamp(0, ctrl.text.length);
            ctrl.selection = TextSelection(
              baseOffset: safeBase,
              extentOffset: safeExtent,
            );
          }
          _suppressAutoFocusSync = true;
          try {
            widget.controller.setFocusedIndex(i);
          } finally {
            _suppressAutoFocusSync = false;
          }
          if (mounted) setState(() {});
          _scheduleFocusAndSelection(
            el.id,
            cursorOffset: baseOffset,
            extentOffset: extentOffset,
          );
        },
        onSelectSuggestion: (chosen) {
          final outcome = widget.controller.onTextChanged(i, chosen);
          _clearAutocomplete();
          _applyOutcome(
            EditorStepOutcome(
              focusedIndex: outcome.focusedIndex,
              cursorOffset: chosen.length,
            ),
          );
        },
      ),
    );
  }

  List<_CanvasEntry> _buildEntries(List<ScreenplayElement> elements) {
    final pageMap = widget.pagination.elementStartPage;
    int sceneCounter = 0;
    int lastRenderedPage = 1;
    final entries = <_CanvasEntry>[];

    int i = 0;
    while (i < elements.length) {
      final el = elements[i];
      if (el.type == ScreenplayElementType.sceneHeading) {
        sceneCounter++;
      }
      final elPage = pageMap[el.id] ?? lastRenderedPage;
      if (elPage > lastRenderedPage) {
        for (int p = lastRenderedPage + 1; p <= elPage; p++) {
          final pageObj = (p >= 1 && p <= widget.pagination.pages.length)
              ? widget.pagination.pages[p - 1]
              : null;
          String? revBanner;
          if (pageObj != null && pageObj.hasRevisions) {
            final revKey = pageObj.dominantRevisionKey ??
                widget.controller.activeRevisionKey;
            final revColor = WgaRevisionColor.fromStorageKey(revKey);
            if (revColor != WgaRevisionColor.white) {
              final d = widget.revisionDate.trim();
              revBanner =
                  d.isNotEmpty ? '${revColor.headerTag} ($d)' : revColor.headerTag;
            }
          }
          entries.add(
            _PageBreakEntry(
              nextPageNumber: p,
              nextPageLabel: pageObj?.pageLabel,
              revisionBanner: revBanner,
              continuedCharacter:
                  p == elPage ? _continuedCharacterAtPage(p) : null,
            ),
          );
        }
        lastRenderedPage = elPage;
      }

      if (el.type == ScreenplayElementType.character && !el.isDualDialogue) {
        final leftEnd = _dialogueBlockEnd(i, elements);
        if (leftEnd < elements.length &&
            elements[leftEnd].type == ScreenplayElementType.character &&
            elements[leftEnd].isDualDialogue) {
          final rightEnd = _dialogueBlockEnd(leftEnd, elements);
          entries.add(
            _DualDialogueEntry(
              leftStart: i,
              leftEnd: leftEnd,
              rightStart: leftEnd,
              rightEnd: rightEnd,
            ),
          );
          i = rightEnd;
          continue;
        }
      }

      final sceneLabel = el.type == ScreenplayElementType.sceneHeading
          ? (el.sceneNumber?.trim().isNotEmpty == true
              ? el.sceneNumber!.trim()
              : '$sceneCounter')
          : null;

      entries.add(
        _SingleElementEntry(
          elementIndex: i,
          sceneLabel: sceneLabel,
        ),
      );
      i++;
    }
    return entries;
  }

  Widget _buildEntryItem(
    int entryIdx,
    List<_CanvasEntry> entries,
    List<ScreenplayElement> elements,
    int focusedIndex,
    double zoom,
  ) {
    final entry = entries[entryIdx];
    Widget child;
    if (entry is _PageBreakEntry) {
      child = WgaPageBreakMarker(
        nextPageNumber: entry.nextPageNumber,
        nextPageLabel: entry.nextPageLabel,
        revisionBanner: entry.revisionBanner,
        zoom: zoom,
        nightPaperMode: widget.nightPaperMode,
        continuedCharacter: entry.continuedCharacter,
      );
    } else if (entry is _DualDialogueEntry) {
      child = Padding(
        padding: EdgeInsets.only(
          top: (entry.leftStart == 0 ? 0.0 : 12.0) * zoom,
          left: 108.0 * zoom,
          right: widget.paperSize.rightMarginPt * zoom,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int k = entry.leftStart; k < entry.leftEnd; k++)
                    _buildRowWidget(
                      k,
                      elements,
                      focusedIndex,
                      zoom,
                      compactColumn: true,
                    ),
                ],
              ),
            ),
            SizedBox(width: 18.0 * zoom),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int k = entry.rightStart; k < entry.rightEnd; k++)
                    _buildRowWidget(
                      k,
                      elements,
                      focusedIndex,
                      zoom,
                      compactColumn: true,
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    } else {
      final single = entry as _SingleElementEntry;
      child = _buildRowWidget(
        single.elementIndex,
        elements,
        focusedIndex,
        zoom,
        sceneLabel: single.sceneLabel,
      );
    }

    final topPad = entryIdx == 0 ? 72.0 * zoom : 0.0;
    final bottomPad = entryIdx == entries.length - 1 ? 240.0 : 0.0;
    if (topPad > 0 || bottomPad > 0) {
      return Padding(
        padding: EdgeInsets.only(top: topPad, bottom: bottomPad),
        child: child,
      );
    }
    return child;
  }

  @override
  Widget build(BuildContext context) {
    final double pageWidthPt = widget.paperSize.pageWidthPt;
    final zoom = widget.zoom;
    final elements = widget.controller.elements;
    final focusedIndex = widget.controller.focusedIndex;

    final paperColor = widget.nightPaperMode
        ? EighthPageColors.paperNight
        : EighthPageColors.paperLight;

    final structVer = widget.controller.structureVersion;
    final firstId = elements.isEmpty ? null : elements.first.id;
    final lastId = elements.isEmpty ? null : elements.last.id;
    if (_cachedEntries == null ||
        !identical(_cachedController, widget.controller) ||
        _cachedStructVer != structVer ||
        !identical(_cachedPagination, widget.pagination) ||
        _cachedRevDate != widget.revisionDate ||
        _cachedActiveRevKey != widget.controller.activeRevisionKey ||
        _cachedElementsLen != elements.length ||
        _cachedFirstId != firstId ||
        _cachedLastId != lastId) {
      _cachedEntries = _buildEntries(elements);
      _cachedController = widget.controller;
      _cachedStructVer = structVer;
      _cachedPagination = widget.pagination;
      _cachedRevDate = widget.revisionDate;
      _cachedActiveRevKey = widget.controller.activeRevisionKey;
      _cachedElementsLen = elements.length;
      _cachedFirstId = firstId;
      _cachedLastId = lastId;
    }
    final entries = _cachedEntries!;
    _latestEntries = entries;

    final safeAnchor =
        _anchorEntryIndex.clamp(0, entries.isEmpty ? 0 : entries.length - 1);
    final centerKey = ValueKey<String>('canvas_center_$_anchorEpoch');
    final inkColor = widget.nightPaperMode
        ? EighthPageColors.inkNight
        : EighthPageColors.inkLight;
    final selectionTheme = Theme.of(context).copyWith(
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: inkColor,
        selectionColor: widget.nightPaperMode
            ? const Color(0xFF3B82F6).withValues(alpha: 0.42)
            : const Color(0xFF93C5FD),
        selectionHandleColor: const Color(0xFF2563EB),
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Center(
        child: Container(
          width: pageWidthPt * zoom,
          decoration: BoxDecoration(
            color: paperColor,
            border: const Border.symmetric(
              vertical: BorderSide(color: EighthPageColors.border, width: 1),
            ),
          ),
          child: Theme(
            data: selectionTheme,
            child: CustomScrollView(
              controller: _activeScrollController,
              center: centerKey,
              slivers: [
                if (safeAnchor > 0)
                  SliverList(
                    key: ValueKey<String>('canvas_before_$_anchorEpoch'),
                    delegate: SliverChildBuilderDelegate(
                      (context, revIdx) {
                        final entryIdx = safeAnchor - 1 - revIdx;
                        return _buildEntryItem(
                          entryIdx,
                          entries,
                          elements,
                          focusedIndex,
                          zoom,
                        );
                      },
                      childCount: safeAnchor,
                    ),
                  ),
                SliverList(
                  key: centerKey,
                  delegate: SliverChildBuilderDelegate(
                    (context, fwdIdx) {
                      final entryIdx = safeAnchor + fwdIdx;
                      return _buildEntryItem(
                        entryIdx,
                        entries,
                        elements,
                        focusedIndex,
                        zoom,
                      );
                    },
                    childCount: entries.length - safeAnchor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
