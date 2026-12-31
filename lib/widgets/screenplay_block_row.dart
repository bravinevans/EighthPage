import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';
import '../services/production_tools_service.dart';
import '../theme/app_theme.dart';
import 'element_autocomplete.dart';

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
    this.onRequestFindFocus,
    required this.onChanged,
    required this.onEnterPressed,
    required this.onTabPressed,
    this.onShiftTabPressed,
    required this.onBackspaceEmpty,
    required this.onBackspaceAtStart,
    required this.onDeleteAtEnd,
    required this.onMoveVertical,
    this.onMoveHorizontal,
    this.onLayoutWidth,
    required this.onSelectSuggestion,
    required this.onMoveSuggestion,
    required this.onDismissSuggestions,
    this.onToggleRevision,
    this.onTapElement,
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
  final VoidCallback? onRequestFindFocus;
  final ValueChanged<String> onChanged;
  final void Function(int selectionStart, int selectionEnd) onEnterPressed;
  final ValueChanged<int> onTabPressed;
  final ValueChanged<int>? onShiftTabPressed;
  final VoidCallback onBackspaceEmpty;
  final VoidCallback onBackspaceAtStart;
  final VoidCallback onDeleteAtEnd;
  final void Function(int delta, int columnOffset) onMoveVertical;
  final ValueChanged<int>? onMoveHorizontal;
  final void Function(String elementId, double maxWidth)? onLayoutWidth;
  final ValueChanged<String> onSelectSuggestion;
  final ValueChanged<int> onMoveSuggestion;
  final VoidCallback onDismissSuggestions;
  final VoidCallback? onToggleRevision;
  final void Function(int baseOffset, int extentOffset)? onTapElement;

  static int offsetForVisualLine({
    required String text,
    required TextStyle style,
    required TextAlign textAlign,
    required double maxWidth,
    required int targetColumn,
    required bool lastLine,
  }) {
    if (text.isEmpty || maxWidth <= 0) return 0;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: textAlign,
      textDirection: TextDirection.ltr,
    );
    try {
      painter.layout(maxWidth: maxWidth);
      final metrics = painter.computeLineMetrics();
      if (metrics.isEmpty) return 0;
      if (!lastLine) {
        final boundary = painter.getLineBoundary(const TextPosition(offset: 0));
        var lineEnd = boundary.end;
        if (lineEnd > 0 && text[lineEnd - 1] == '\n') {
          lineEnd -= 1;
        }
        return targetColumn.clamp(0, lineEnd);
      }
      if (text.endsWith('\n')) {
        return text.length;
      }
      double totalHeight = 0;
      for (final m in metrics) {
        totalHeight += m.height;
      }
      final probeY = (totalHeight - metrics.last.height * 0.5).clamp(0.0, totalHeight);
      final linePos = painter.getPositionForOffset(Offset(0, probeY));
      final boundary = painter.getLineBoundary(linePos);
      return (boundary.start + targetColumn).clamp(boundary.start, boundary.end);
    } finally {
      painter.dispose();
    }
  }

  ({bool isFirstLine, bool isLastLine, int columnInLine}) _measureCaretLine({
    required String text,
    required int offset,
    required TextStyle style,
    required TextAlign textAlign,
    required double maxWidth,
  }) {
    if (text.isEmpty || maxWidth <= 0) {
      return (isFirstLine: true, isLastLine: true, columnInLine: 0);
    }
    final safeOffset = offset.clamp(0, text.length);
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: textAlign,
      textDirection: TextDirection.ltr,
    );
    try {
      painter.layout(maxWidth: maxWidth);
      final metrics = painter.computeLineMetrics();
      if (metrics.isEmpty) {
        return (isFirstLine: true, isLastLine: true, columnInLine: safeOffset);
      }
      if (text.endsWith('\n') && safeOffset == text.length) {
        return (isFirstLine: false, isLastLine: true, columnInLine: 0);
      }
      final caretDy = painter
          .getOffsetForCaret(TextPosition(offset: safeOffset), Rect.zero)
          .dy;
      double lineBottom = 0;
      int currentLine = 0;
      for (int idx = 0; idx < metrics.length; idx++) {
        lineBottom += metrics[idx].height;
        if (caretDy < lineBottom - 0.5 || idx == metrics.length - 1) {
          currentLine = idx;
          break;
        }
      }
      final boundary =
          painter.getLineBoundary(TextPosition(offset: safeOffset));
      final col = (safeOffset - boundary.start).clamp(0, text.length);
      return (
        isFirstLine: currentLine == 0,
        isLastLine: currentLine >= metrics.length - 1,
        columnInLine: col,
      );
    } finally {
      painter.dispose();
    }
  }

  KeyEventResult _handleKeyEvent(
    FocusNode _,
    KeyEvent event, {
    required double maxWidth,
    required TextStyle textStyle,
    required TextAlign textAlign,
  }) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final hw = HardwareKeyboard.instance;
    final shift = hw.isShiftPressed;
    final hasModifier = hw.isControlPressed || hw.isAltPressed || hw.isMetaPressed;

    if (hasModifier) return KeyEventResult.ignored;

    if (isFocused && suggestions.isNotEmpty) {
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

    final sel = controller.selection;
    final len = controller.text.length;
    final isCollapsed = sel.isValid && sel.isCollapsed;

    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        !shift) {
      final start = sel.isValid ? sel.start.clamp(0, len) : len;
      final end = sel.isValid ? sel.end.clamp(start, len) : start;
      onEnterPressed(start, end);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.tab) {
      final offset = sel.isValid ? sel.baseOffset.clamp(0, len) : len;
      if (shift) {
        onShiftTabPressed?.call(offset);
      } else {
        onTabPressed(offset);
      }
      return KeyEventResult.handled;
    }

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
        sel.baseOffset == len) {
      onDeleteAtEnd();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowLeft && !shift && isCollapsed) {
      if (sel.baseOffset == 0) {
        onMoveHorizontal?.call(-1);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.arrowRight && !shift && isCollapsed) {
      if (sel.baseOffset == len) {
        onMoveHorizontal?.call(1);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.arrowUp && !shift) {
      if (!isCollapsed) return KeyEventResult.ignored;
      final info = _measureCaretLine(
        text: controller.text,
        offset: sel.baseOffset,
        style: textStyle,
        textAlign: textAlign,
        maxWidth: maxWidth,
      );
      if (info.isFirstLine) {
        onMoveVertical(-1, info.columnInLine);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.arrowDown && !shift) {
      if (!isCollapsed) return KeyEventResult.ignored;
      final info = _measureCaretLine(
        text: controller.text,
        offset: sel.baseOffset,
        style: textStyle,
        textAlign: textAlign,
        maxWidth: maxWidth,
      );
      if (info.isLastLine) {
        onMoveVertical(1, info.columnInLine);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final geom = BlockGeometry.forElement(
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

    final showDualBadge =
        element.type == ScreenplayElementType.character && element.isDualDialogue;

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
              if (showDualBadge)
                Positioned(
                  right: (compactColumn
                          ? 10.0
                          : (geom.rightPt > 18.0 ? geom.rightPt - 14.0 : 10.0)) *
                      zoom,
                  top: 0,
                  child: IgnorePointer(
                    child: Text(
                      '^',
                      style: textStyle.copyWith(
                        color: inkColor.withValues(alpha: 0.4),
                      ),
                    ),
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
                    ? LayoutBuilder(
                        builder: (context, constraints) {
                          final maxWidth = constraints.maxWidth;
                          onLayoutWidth?.call(element.id, maxWidth);
                          focusNode.onKeyEvent = (node, event) => _handleKeyEvent(
                                node,
                                event,
                                maxWidth: maxWidth,
                                textStyle: textStyle,
                                textAlign: geom.textAlign,
                              );
                          return TextField(
                            controller: controller,
                            focusNode: focusNode,
                            maxLines: null,
                            textAlign: geom.textAlign,
                            cursorColor: inkColor,
                            cursorWidth: 1.5,
                            style: textStyle,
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
                          );
                        },
                      )
                    : _UnfocusedBlockTapSurface(
                        controller: controller,
                        textStyle: textStyle,
                        textAlign: geom.textAlign,
                        selectionColor: nightPaperMode
                            ? const Color(0xFF3B82F6).withValues(alpha: 0.42)
                            : const Color(0xFF93C5FD),
                        onSelectRange: onTapElement,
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

class BlockGeometry {
  const BlockGeometry({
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

  static BlockGeometry forElement(
    ScreenplayElement el, {
    bool compact = false,
    double rightDeltaPt = 0.0,
  }) {
    if (compact) {
      switch (el.type) {
        case ScreenplayElementType.character:
          return const BlockGeometry(
            leftPt: 0.0,
            rightPt: 0.0,
            textAlign: TextAlign.center,
          );
        case ScreenplayElementType.parenthetical:
          return const BlockGeometry(
            leftPt: 18.0,
            rightPt: 18.0,
            textAlign: TextAlign.center,
          );
        case ScreenplayElementType.dialogue:
        case ScreenplayElementType.lyric:
          return BlockGeometry(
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
        return BlockGeometry(leftPt: 108.0, rightPt: 72.0 - rightDeltaPt, bold: true);
      case ScreenplayElementType.action:
        return BlockGeometry(leftPt: 108.0, rightPt: 72.0 - rightDeltaPt);
      case ScreenplayElementType.character:
        return BlockGeometry(leftPt: 266.4, rightPt: 72.0 - rightDeltaPt);
      case ScreenplayElementType.parenthetical:
        return BlockGeometry(leftPt: 223.2, rightPt: 208.8 - rightDeltaPt);
      case ScreenplayElementType.dialogue:
        return BlockGeometry(leftPt: 180.0, rightPt: 180.0 - rightDeltaPt);
      case ScreenplayElementType.transition:
        final isFadeIn = el.text.trim().toUpperCase() == 'FADE IN:';
        return BlockGeometry(
          leftPt: isFadeIn ? 108.0 : 360.0,
          rightPt: 72.0 - rightDeltaPt,
          textAlign: isFadeIn ? TextAlign.left : TextAlign.right,
        );
      case ScreenplayElementType.centered:
        return BlockGeometry(
          leftPt: 108.0,
          rightPt: 72.0 - rightDeltaPt,
          textAlign: TextAlign.center,
        );
      case ScreenplayElementType.lyric:
        return BlockGeometry(
          leftPt: 180.0,
          rightPt: 180.0 - rightDeltaPt,
          italic: true,
        );
      case ScreenplayElementType.section:
      case ScreenplayElementType.synopsis:
      case ScreenplayElementType.pageBreak:
        return const BlockGeometry(
          leftPt: 108.0,
          rightPt: 72.0,
          italic: true,
        );
    }
  }
}


class _UnfocusedBlockTapSurface extends StatefulWidget {
  const _UnfocusedBlockTapSurface({
    required this.controller,
    required this.textStyle,
    required this.textAlign,
    required this.selectionColor,
    this.onSelectRange,
  });

  final TextEditingController controller;
  final TextStyle textStyle;
  final TextAlign textAlign;
  final Color selectionColor;
  final void Function(int baseOffset, int extentOffset)? onSelectRange;

  @override
  State<_UnfocusedBlockTapSurface> createState() =>
      _UnfocusedBlockTapSurfaceState();
}

class _UnfocusedBlockTapSurfaceState extends State<_UnfocusedBlockTapSurface> {
  int? _activePointer;
  Offset? _downPos;
  int _anchorOffset = 0;
  int _extentOffset = 0;
  bool _isMouse = false;
  bool _canceledByScroll = false;
  List<TextBox> _selectionBoxes = const <TextBox>[];

  int _offsetAt(Offset localPos, double width) {
    final raw = widget.controller.text;
    if (raw.isEmpty || width <= 0) return 0;
    final painter = TextPainter(
      text: TextSpan(text: raw, style: widget.textStyle),
      textAlign: widget.textAlign,
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width);
    try {
      return painter.getPositionForOffset(localPos).offset.clamp(0, raw.length);
    } finally {
      painter.dispose();
    }
  }

  List<TextBox> _computeBoxes(int base, int extent, double width) {
    final raw = widget.controller.text;
    if (raw.isEmpty || width <= 0 || base == extent) {
      return const <TextBox>[];
    }
    final painter = TextPainter(
      text: TextSpan(text: raw, style: widget.textStyle),
      textAlign: widget.textAlign,
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width);
    try {
      final start = base < extent ? base : extent;
      final end = base < extent ? extent : base;
      return painter.getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: end),
      );
    } finally {
      painter.dispose();
    }
  }

  double _currentWidth() {
    final box = context.findRenderObject() as RenderBox?;
    return box?.size.width ?? 0;
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (widget.onSelectRange == null || _activePointer != null) return;
    final isMouse = event.kind == PointerDeviceKind.mouse;
    if (isMouse &&
        event.buttons != 0 &&
        (event.buttons & kPrimaryMouseButton) == 0) {
      return;
    }
    final width = _currentWidth();
    _activePointer = event.pointer;
    _downPos = event.localPosition;
    _isMouse = isMouse;
    _canceledByScroll = false;
    _anchorOffset = _offsetAt(event.localPosition, width);
    _extentOffset = _anchorOffset;
    if (_selectionBoxes.isNotEmpty) {
      setState(() => _selectionBoxes = const <TextBox>[]);
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointer || _downPos == null) return;
    if (!_isMouse) {
      if ((event.localPosition - _downPos!).distance > 12.0) {
        _canceledByScroll = true;
      }
      return;
    }
    final width = _currentWidth();
    final nextExtent = _offsetAt(event.localPosition, width);
    if (nextExtent == _extentOffset) return;
    _extentOffset = nextExtent;
    final boxes = _computeBoxes(_anchorOffset, _extentOffset, width);
    setState(() => _selectionBoxes = boxes);
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (event.pointer != _activePointer) return;
    final width = _currentWidth();
    final wasCanceled = _canceledByScroll;
    final isMouse = _isMouse;
    final anchor = _anchorOffset;
    final extent = isMouse ? _offsetAt(event.localPosition, width) : anchor;
    _activePointer = null;
    _downPos = null;
    _canceledByScroll = false;
    if (_selectionBoxes.isNotEmpty) {
      setState(() => _selectionBoxes = const <TextBox>[]);
    }
    if (!wasCanceled) {
      widget.onSelectRange?.call(anchor, extent);
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    _downPos = null;
    _canceledByScroll = false;
    if (_selectionBoxes.isNotEmpty) {
      setState(() => _selectionBoxes = const <TextBox>[]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textWidget = SizedBox(
      width: double.infinity,
      child: Text.rich(
        widget.controller.text.isEmpty
            ? TextSpan(text: ' ', style: widget.textStyle)
            : widget.controller.buildTextSpan(
                context: context,
                style: widget.textStyle,
                withComposing: false,
              ),
        textAlign: widget.textAlign,
        style: widget.textStyle,
      ),
    );
    return MouseRegion(
      cursor: SystemMouseCursors.text,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _handlePointerDown,
        onPointerMove: _handlePointerMove,
        onPointerUp: _handlePointerUp,
        onPointerCancel: _handlePointerCancel,
        child: _selectionBoxes.isEmpty
            ? textWidget
            : CustomPaint(
                painter: _SelectionBoxesPainter(
                  boxes: _selectionBoxes,
                  color: widget.selectionColor,
                ),
                child: textWidget,
              ),
      ),
    );
  }
}

class _SelectionBoxesPainter extends CustomPainter {
  const _SelectionBoxesPainter({
    required this.boxes,
    required this.color,
  });

  final List<TextBox> boxes;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (final box in boxes) {
      canvas.drawRect(box.toRect(), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SelectionBoxesPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.boxes != boxes;
}
