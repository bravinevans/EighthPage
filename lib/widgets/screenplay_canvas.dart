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

  String searchQuery = '';
  bool searchMatchCase = false;
  int? activeStartOffset;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final baseStyle = style ?? const TextStyle();
    if (searchQuery.isEmpty || text.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final haystack = searchMatchCase ? text : text.toLowerCase();
    final needle = searchMatchCase ? searchQuery : searchQuery.toLowerCase();
    final spans = <InlineSpan>[];
    int cursor = 0;
    while (cursor < text.length) {
      final idx = haystack.indexOf(needle, cursor);
      if (idx < 0) {
        spans.add(TextSpan(text: text.substring(cursor), style: baseStyle));
        break;
      }
      if (idx > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, idx), style: baseStyle));
      }
      final end = idx + searchQuery.length;
      final isCurrent = activeStartOffset == idx;
      spans.add(
        TextSpan(
          text: text.substring(idx, end),
          style: baseStyle.copyWith(
            color: const Color(0xFF09090B),
            backgroundColor: isCurrent
                ? const Color(0xFFFB923C)
                : const Color(0xFFFDE047),
            fontWeight: isCurrent ? FontWeight.bold : baseStyle.fontWeight,
          ),
        ),
      );
      cursor = end;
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
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onDocumentChanged);
    for (final c in _textControllers.values) {
      c.dispose();
    }
    for (final f in _focusNodes.values) {
      f.dispose();
    }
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
      if (focusChanged && !widget.suppressAutofocus) {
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

  void _syncControllers() {
    final activeIds = <String>{};
    for (final el in widget.controller.elements) {
      activeIds.add(el.id);
      final existing = _textControllers[el.id];
      if (existing == null) {
        _textControllers[el.id] = _HighlightTextController(text: el.text);
      } else if (existing.text != el.text) {
        final offset = existing.selection.baseOffset.clamp(0, el.text.length);
        existing.value = TextEditingValue(
          text: el.text,
          selection: TextSelection.collapsed(offset: offset),
        );
      }
      _focusNodes.putIfAbsent(el.id, () => FocusNode());
      _itemKeys.putIfAbsent(el.id, () => GlobalKey());
    }

    final staleIds =
        _textControllers.keys.where((id) => !activeIds.contains(id)).toList();
    for (final id in staleIds) {
      _textControllers.remove(id)?.dispose();
      _focusNodes.remove(id)?.dispose();
      _itemKeys.remove(id);
    }
  }

  void _scheduleFocusAndSelection(
    String elementId, {
    int? cursorOffset,
    bool keepVisible = false,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctrl = _textControllers[elementId];
      final node = _focusNodes[elementId];
      if (ctrl != null && cursorOffset != null) {
        final safeOffset = cursorOffset.clamp(0, ctrl.text.length);
        ctrl.selection = TextSelection.collapsed(offset: safeOffset);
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
      cursorOffset: cursorOffset,
    );
  }

  int _scrollGeneration = 0;

  Future<void> scrollToElement(
    String elementId, {
    bool stealFocus = true,
    int? selectStart,
    int? selectEnd,
  }) async {
    final gen = ++_scrollGeneration;
    final els = widget.controller.elements;
    final idx = els.indexWhere((el) => el.id == elementId);
    if (idx < 0) return;
    widget.controller.setFocusedIndex(idx);
    if (mounted) setState(() {});

    void finalize() {
      if (!mounted || gen != _scrollGeneration) return;
      final ctrl = _textControllers[elementId];
      if (ctrl != null && selectStart != null && selectEnd != null) {
        final s = selectStart.clamp(0, ctrl.text.length);
        final e = selectEnd.clamp(s, ctrl.text.length);
        ctrl.selection = TextSelection(baseOffset: s, extentOffset: e);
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

    final sc = _activeScrollController;
    if (sc.hasClients && _latestEntries.isNotEmpty) {
      final entryIdx = _latestEntries.indexWhere((entry) {
        if (entry is _SingleElementEntry) return entry.elementIndex == idx;
        if (entry is _DualDialogueEntry) {
          return idx >= entry.leftStart && idx < entry.rightEnd;
        }
        return false;
      });

      if (entryIdx >= 0 && sc.position.maxScrollExtent > sc.position.minScrollExtent) {
        double lowPx = sc.position.minScrollExtent;
        double highPx = sc.position.maxScrollExtent;
        bool seenUpperBound = false;
        double nextPx = (lowPx + (entryIdx / _latestEntries.length) * (highPx - lowPx))
            .clamp(lowPx, highPx);

        for (int attempt = 0; attempt < 24; attempt++) {
          if (!mounted || gen != _scrollGeneration || !sc.hasClients) return;
          if (_itemKeys[elementId]?.currentContext != null) break;

          final minExt = sc.position.minScrollExtent;
          final maxExt = sc.position.maxScrollExtent;
          if (lowPx < minExt) lowPx = minExt;
          if (!seenUpperBound || highPx > maxExt) {
            highPx = maxExt;
          }
          if (highPx < lowPx) highPx = lowPx;

          final targetOffset = nextPx.clamp(minExt, maxExt);
          final moved = (targetOffset - sc.position.pixels).abs() >= 0.5;
          if (moved) {
            sc.jumpTo(targetOffset);
            await WidgetsBinding.instance.endOfFrame;
          } else if (attempt > 0) {
            break;
          }
          if (!mounted || gen != _scrollGeneration || !sc.hasClients) return;
          if (_itemKeys[elementId]?.currentContext != null) break;

          final currentEls = widget.controller.elements;
          int? minMounted;
          int? maxMounted;
          for (int i = 0; i < _latestEntries.length; i++) {
            final entry = _latestEntries[i];
            bool isMounted = false;
            if (entry is _SingleElementEntry) {
              final elemIdx = entry.elementIndex;
              if (elemIdx >= 0 && elemIdx < currentEls.length) {
                isMounted = _itemKeys[currentEls[elemIdx].id]?.currentContext != null;
              }
            } else if (entry is _DualDialogueEntry) {
              for (int elemIdx = entry.leftStart;
                  elemIdx < entry.rightEnd && elemIdx < currentEls.length;
                  elemIdx++) {
                if (elemIdx >= 0 &&
                    _itemKeys[currentEls[elemIdx].id]?.currentContext != null) {
                  isMounted = true;
                  break;
                }
              }
            }
            if (isMounted) {
              if (minMounted == null || i < minMounted) minMounted = i;
              if (maxMounted == null || i > maxMounted) maxMounted = i;
            }
          }

          final updatedMaxExt = sc.position.maxScrollExtent;
          if (!seenUpperBound && updatedMaxExt > highPx) {
            highPx = updatedMaxExt;
          }

          if (minMounted == null || maxMounted == null) {
            nextPx = (lowPx + highPx) * 0.5;
          } else if (maxMounted < entryIdx) {
            lowPx = (targetOffset + 1.0).clamp(minExt, updatedMaxExt);
            if (!seenUpperBound) highPx = updatedMaxExt;
            final span = (maxMounted - minMounted).clamp(1, _latestEntries.length);
            final est = targetOffset +
                ((entryIdx - maxMounted) / span) * (sc.position.viewportDimension * 0.85);
            nextPx = (est > lowPx && est < highPx) ? est : (lowPx + highPx) * 0.5;
          } else if (minMounted > entryIdx) {
            seenUpperBound = true;
            highPx = (targetOffset - 1.0).clamp(lowPx, updatedMaxExt);
            final span = (maxMounted - minMounted).clamp(1, _latestEntries.length);
            final est = targetOffset -
                ((minMounted - entryIdx) / span) * (sc.position.viewportDimension * 0.85);
            nextPx = (est > lowPx && est < highPx) ? est : (lowPx + highPx) * 0.5;
          } else {
            break;
          }
          if (seenUpperBound && (highPx - lowPx).abs() < 1.0) break;
        }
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
    _scheduleFocusAndSelection(
      target.id,
      cursorOffset: outcome.cursorOffset,
      keepVisible: keepVisible,
    );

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
        searchQuery: widget.searchQuery,
        searchMatchCase: widget.searchMatchCase,
        activeMatch: widget.activeMatch,
        onFocused: () {
          if (_autocompleteElementId != el.id) _clearAutocomplete();
          if (widget.controller.focusedIndex != i) {
            widget.controller.setFocusedIndex(i);
            setState(() {});
            _scheduleFocusAndSelection(el.id);
          } else if (_focusNodes[el.id]?.hasFocus != true) {
            _scheduleFocusAndSelection(el.id);
          }
        },
        onChanged: (val) {
          final outcome = widget.controller.onTextChanged(i, val);
          if (outcome.cursorOffset != null || outcome.openAutocomplete) {
            _applyOutcome(outcome);
          } else if (widget.typewriterMode) {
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
        onEnterPressed: () {
          final outcome = widget.controller.handleEnter(i);
          _applyOutcome(outcome, keepVisible: true);
        },
        onTabPressed: (cursorOffset) {
          final outcome =
              widget.controller.handleTab(i, cursorOffset: cursorOffset);
          _applyOutcome(outcome);
        },
        onBackspaceEmpty: () {
          final outcome = widget.controller.deleteEmptyElement(i);
          _applyOutcome(outcome);
        },
        onBackspaceAtStart: () {
          final outcome = widget.controller.mergeWithPrevious(i);
          _applyOutcome(outcome);
        },
        onDeleteAtEnd: () {
          final outcome = widget.controller.deleteForwardAtEnd(i);
          _applyOutcome(outcome);
        },
        onMoveVertical: (delta, columnOffset) {
          final outcome =
              widget.controller.moveFocusVertical(i, delta, columnOffset);
          _applyOutcome(outcome, keepVisible: true);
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

  @override
  Widget build(BuildContext context) {
    final double pageWidthPt = widget.paperSize.pageWidthPt;
    final zoom = widget.zoom;
    final elements = widget.controller.elements;
    final focusedIndex = widget.controller.focusedIndex;

    final paperColor = widget.nightPaperMode
        ? EighthPageColors.paperNight
        : EighthPageColors.paperLight;

    final entries = _buildEntries(elements);
    _latestEntries = entries;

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
          child: ListView.builder(
            controller: _activeScrollController,
            padding: EdgeInsets.only(
              top: 72.0 * zoom,
              bottom: 240.0,
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              if (entry is _PageBreakEntry) {
                return WgaPageBreakMarker(
                  nextPageNumber: entry.nextPageNumber,
                  nextPageLabel: entry.nextPageLabel,
                  revisionBanner: entry.revisionBanner,
                  zoom: zoom,
                  nightPaperMode: widget.nightPaperMode,
                  continuedCharacter: entry.continuedCharacter,
                );
              }
              if (entry is _DualDialogueEntry) {
                return Padding(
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
              }
              final single = entry as _SingleElementEntry;
              return _buildRowWidget(
                single.elementIndex,
                elements,
                focusedIndex,
                zoom,
                sceneLabel: single.sceneLabel,
              );
            },
          ),
        ),
      ),
    );
  }
}
