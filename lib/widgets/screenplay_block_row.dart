import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';
import '../services/production_tools_service.dart';
import '../theme/app_theme.dart';
import 'element_autocomplete.dart';
import 'fountain_rich_text.dart';

class ScreenplayBlockRow extends StatelessWidget {
  const ScreenplayBlockRow({
    super.key,
    required this.element,
    required this.isFocused,
    required this.controller,
    required this.focusNode,
    required this.zoom,
    required this.nightPaperMode,
    required this.topGapLines,
    required this.showSceneNumbers,
    this.sceneNumberLabel,
    this.compactColumn = false,
    this.paperSize = ScreenplayPaperSize.usLetter,
    this.suggestions = const [],
    this.selectedSuggestionIndex = 0,
    this.searchQuery = '',
    this.searchMatchCase = false,
    this.activeMatch,
    this.onRequestFindFocus,
    required this.onFocused,
    required this.onChanged,
    required this.onEnterPressed,
    required this.onTabPressed,
    required this.onBackspaceEmpty,
    required this.onBackspaceAtStart,
    required this.onDeleteAtEnd,
    required this.onMoveVertical,
    required this.onSelectSuggestion,
    required this.onMoveSuggestion,
    required this.onDismissSuggestions,
    this.onToggleRevision,
  });

  final ScreenplayElement element;
  final bool isFocused;
  final TextEditingController controller;
  final FocusNode focusNode;
  final double zoom;
  final bool nightPaperMode;
  final double topGapLines;
  final bool showSceneNumbers;
  final String? sceneNumberLabel;
  final bool compactColumn;
  final ScreenplayPaperSize paperSize;
  final List<String> suggestions;
  final int selectedSuggestionIndex;
  final String searchQuery;
  final bool searchMatchCase;
  final FindMatch? activeMatch;
  final VoidCallback? onRequestFindFocus;
  final VoidCallback onFocused;
  final ValueChanged<String> onChanged;
  final VoidCallback onEnterPressed;
  final ValueChanged<int> onTabPressed;
  final VoidCallback onBackspaceEmpty;
  final VoidCallback onBackspaceAtStart;
  final VoidCallback onDeleteAtEnd;
  final void Function(int delta, int columnOffset) onMoveVertical;
  final ValueChanged<String> onSelectSuggestion;
  final ValueChanged<int> onMoveSuggestion;
  final VoidCallback onDismissSuggestions;
  final VoidCallback? onToggleRevision;

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final shift = HardwareKeyboard.instance.isShiftPressed;

    if (suggestions.isNotEmpty) {
      if (key == LogicalKeyboardKey.arrowDown) {
        onMoveSuggestion(1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        onMoveSuggestion(-1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.escape) {
        onDismissSuggestions();
        return KeyEventResult.handled;
      }
      if ((key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.numpadEnter ||
              key == LogicalKeyboardKey.tab) &&
          !shift) {
        final chosen = suggestions[
            selectedSuggestionIndex.clamp(0, suggestions.length - 1)];
        onSelectSuggestion(chosen);
        return KeyEventResult.handled;
      }
    }

    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        !shift) {
      onEnterPressed();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.tab && !shift) {
      onTabPressed(controller.selection.baseOffset);
      return KeyEventResult.handled;
    }

    final sel = controller.selection;
    final isCollapsed = sel.isValid && sel.isCollapsed;

    if (key == LogicalKeyboardKey.backspace) {
      if (controller.text.isEmpty) {
        onBackspaceEmpty();
        return KeyEventResult.handled;
      }
      if (isCollapsed && sel.baseOffset == 0) {
        onBackspaceAtStart();
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.delete &&
        isCollapsed &&
        sel.baseOffset == controller.text.length) {
      onDeleteAtEnd();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowUp && !shift) {
      final before = isCollapsed
          ? controller.text.substring(0, sel.baseOffset.clamp(0, controller.text.length))
          : '';
      if (!before.contains('\n')) {
        onMoveVertical(-1, isCollapsed ? sel.baseOffset : 0);
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.arrowDown && !shift) {
      final after = isCollapsed
          ? controller.text.substring(sel.baseOffset.clamp(0, controller.text.length))
          : '';
      if (!after.contains('\n')) {
        onMoveVertical(1, isCollapsed ? sel.baseOffset : controller.text.length);
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final geom = _BlockGeometry.forElement(
      element,
      compact: compactColumn,
      rightDeltaPt: paperSize.rightMarginDeltaPt,
    );
    final lineHeightPt = 12.0 * zoom;
    final inkColor = nightPaperMode
        ? EighthPageColors.inkNight
        : EighthPageColors.inkLight;

    final textStyle = EighthPageTheme.screenplayTextStyle(
      nightMode: nightPaperMode,
      zoom: zoom,
      bold: geom.bold,
      italic: geom.italic,
    );

    final showNums = showSceneNumbers &&
        element.type == ScreenplayElementType.sceneHeading &&
        sceneNumberLabel != null &&
        sceneNumberLabel!.isNotEmpty;

    final hasRevision = element.hasRevisions;
    final revColor = hasRevision
        ? WgaRevisionColor.fromStorageKey(element.revisionColorKey)
        : WgaRevisionColor.white;
    final revBadgeColor = nightPaperMode
        ? Color(revColor.swatchHex)
        : EighthPageColors.inkLight;

    if (isFocused) {
      focusNode.onKeyEvent = _handleKeyEvent;
    }

    final displaySpan = _buildHighlightedSpan(
      rawText: element.type == ScreenplayElementType.character &&
              element.isDualDialogue
          ? '${element.text} ^'
          : element.text,
      baseStyle: textStyle,
    );

    return Padding(
      padding: EdgeInsets.only(top: topGapLines * lineHeightPt),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              if (showNums)
                Positioned(
                  left: 54.0 * zoom,
                  top: 0,
                  child: Text(
                    sceneNumberLabel!,
                    style: textStyle,
                  ),
                ),
              if (showNums)
                Positioned(
                  right: paperSize.editorRightSceneNumberPt * zoom,
                  top: 0,
                  child: Text(
                    sceneNumberLabel!,
                    style: textStyle,
                  ),
                ),
              if (hasRevision)
                Positioned(
                  right: (compactColumn ? 2.0 : paperSize.editorRevisionMarkPt) * zoom,
                  top: 0,
                  child: Tooltip(
                    message: '${revColor.label} (Click to clear *)',
                    child: GestureDetector(
                      onTap: onToggleRevision,
                      child: Text(
                        '*',
                        style: textStyle.copyWith(
                          color: revBadgeColor,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.only(
                  left: geom.leftPt * zoom,
                  right: geom.rightPt * zoom,
                ),
                child: isFocused
                    ? Theme(
                        data: Theme.of(context).copyWith(
                          textSelectionTheme: TextSelectionThemeData(
                            cursorColor: inkColor,
                            selectionColor: nightPaperMode
                                ? const Color(0xFF3B82F6).withValues(alpha: 0.42)
                                : const Color(0xFF93C5FD),
                            selectionHandleColor: const Color(0xFF2563EB),
                          ),
                        ),
                        child: TextField(
                          controller: controller,
                          focusNode: focusNode,
                          maxLines: null,
                          textAlign: geom.textAlign,
                          cursorColor: inkColor,
                          cursorWidth: 1.5,
                          style: textStyle,
                          onTap: onFocused,
                          onChanged: onChanged,
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            isCollapsed: true,
                            contentPadding: EdgeInsets.zero,
                            hintText: _hintFor(element.type),
                            hintStyle: textStyle.copyWith(
                              color: inkColor.withValues(alpha: 0.25),
                            ),
                          ),
                        ),
                      )
                    : MouseRegion(
                        cursor: SystemMouseCursors.text,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onFocused,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minHeight: lineHeightPt),
                            child: element.text.isEmpty
                                ? Text(
                                    _hintFor(element.type) ?? '',
                                    textAlign: geom.textAlign,
                                    style: textStyle.copyWith(
                                      color: inkColor.withValues(alpha: 0.25),
                                    ),
                                  )
                                : Text.rich(
                                    displaySpan,
                                    textAlign: geom.textAlign,
                                  ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
          if (isFocused && suggestions.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(
                left: geom.leftPt * zoom,
                top: 4,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ElementAutocompletePopup(
                  suggestions: suggestions,
                  selectedIndex: selectedSuggestionIndex,
                  onSelect: onSelectSuggestion,
                ),
              ),
            ),
        ],
      ),
    );
  }

  TextSpan _buildHighlightedSpan({
    required String rawText,
    required TextStyle baseStyle,
  }) {
    final baseSpan = FountainRichTextBuilder.buildSpan(
      text: rawText,
      baseStyle: baseStyle,
    );
    if (searchQuery.isEmpty || element.text.isEmpty) {
      return baseSpan;
    }
    final haystack =
        searchMatchCase ? element.text : element.text.toLowerCase();
    final needle = searchMatchCase ? searchQuery : searchQuery.toLowerCase();
    final spans = <InlineSpan>[];
    int cursor = 0;
    while (cursor < element.text.length) {
      final idx = haystack.indexOf(needle, cursor);
      if (idx < 0) {
        spans.add(TextSpan(text: rawText.substring(cursor), style: baseStyle));
        break;
      }
      if (idx > cursor) {
        spans.add(TextSpan(text: rawText.substring(cursor, idx), style: baseStyle));
      }
      final end = idx + searchQuery.length;
      final isCurrentMatch = activeMatch != null &&
          activeMatch!.elementId == element.id &&
          activeMatch!.startOffset == idx;
      spans.add(
        TextSpan(
          text: rawText.substring(idx, end),
          style: baseStyle.copyWith(
            color: const Color(0xFF09090B),
            backgroundColor: isCurrentMatch
                ? const Color(0xFFFB923C)
                : const Color(0xFFFDE047),
            fontWeight: isCurrentMatch ? FontWeight.bold : baseStyle.fontWeight,
          ),
        ),
      );
      cursor = end;
    }
    if (cursor >= element.text.length && rawText.length > element.text.length) {
      spans.add(
        TextSpan(
          text: rawText.substring(element.text.length),
          style: baseStyle,
        ),
      );
    }
    return TextSpan(children: spans, style: baseStyle);
  }

  String? _hintFor(ScreenplayElementType type) {
    switch (type) {
      case ScreenplayElementType.sceneHeading:
        return 'INT. LOCATION - DAY';
      case ScreenplayElementType.character:
        return 'CHARACTER';
      case ScreenplayElementType.parenthetical:
        return '(beat)';
      case ScreenplayElementType.dialogue:
        return 'Dialogue...';
      case ScreenplayElementType.transition:
        return 'CUT TO:';
      default:
        return null;
    }
  }
}

class _BlockGeometry {
  const _BlockGeometry({
    required this.leftPt,
    required this.rightPt,
    this.bold = false,
    this.italic = false,
    this.textAlign = TextAlign.left,
  });

  final double leftPt;
  final double rightPt;
  final bool bold;
  final bool italic;
  final TextAlign textAlign;

  static _BlockGeometry forElement(
    ScreenplayElement el, {
    bool compact = false,
    double rightDeltaPt = 0.0,
  }) {
    if (compact) {
      switch (el.type) {
        case ScreenplayElementType.character:
          return const _BlockGeometry(
            leftPt: 0.0,
            rightPt: 0.0,
            textAlign: TextAlign.center,
          );
        case ScreenplayElementType.parenthetical:
          return const _BlockGeometry(
            leftPt: 18.0,
            rightPt: 18.0,
            textAlign: TextAlign.center,
          );
        case ScreenplayElementType.dialogue:
        case ScreenplayElementType.lyric:
          return _BlockGeometry(
            leftPt: 0.0,
            rightPt: 0.0,
            italic: el.type == ScreenplayElementType.lyric,
          );
        default:
          break;
      }
    }
    switch (el.type) {
      case ScreenplayElementType.sceneHeading:
        return _BlockGeometry(leftPt: 108.0, rightPt: 72.0 - rightDeltaPt, bold: true);
      case ScreenplayElementType.action:
        return _BlockGeometry(leftPt: 108.0, rightPt: 72.0 - rightDeltaPt);
      case ScreenplayElementType.character:
        return _BlockGeometry(leftPt: 266.4, rightPt: 72.0 - rightDeltaPt);
      case ScreenplayElementType.parenthetical:
        return _BlockGeometry(leftPt: 223.2, rightPt: 208.8 - rightDeltaPt);
      case ScreenplayElementType.dialogue:
        return _BlockGeometry(leftPt: 180.0, rightPt: 180.0 - rightDeltaPt);
      case ScreenplayElementType.transition:
        final isFadeIn = el.text.trim().toUpperCase() == 'FADE IN:';
        return _BlockGeometry(
          leftPt: isFadeIn ? 108.0 : 360.0,
          rightPt: 72.0 - rightDeltaPt,
          textAlign: isFadeIn ? TextAlign.left : TextAlign.right,
        );
      case ScreenplayElementType.centered:
        return _BlockGeometry(
          leftPt: 108.0,
          rightPt: 72.0 - rightDeltaPt,
          textAlign: TextAlign.center,
        );
      case ScreenplayElementType.lyric:
        return _BlockGeometry(
          leftPt: 180.0,
          rightPt: 180.0 - rightDeltaPt,
          italic: true,
        );
      case ScreenplayElementType.section:
      case ScreenplayElementType.synopsis:
      case ScreenplayElementType.pageBreak:
        return const _BlockGeometry(
          leftPt: 108.0,
          rightPt: 72.0,
          italic: true,
        );
    }
  }
}
