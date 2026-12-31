import 'package:flutter/foundation.dart';

import '../pagination/wga_paginator.dart';
import '../services/production_tools_service.dart';
import '../widgets/element_autocomplete.dart';
import 'screenplay_element.dart';

class EditorStepOutcome {
  const EditorStepOutcome({
    required this.focusedIndex,
    this.cursorOffset,
    this.openAutocomplete = false,
    this.verticalDelta,
  });

  final int focusedIndex;
  final int? cursorOffset;
  final bool openAutocomplete;
  final int? verticalDelta;
}

class ScreenplayEditorController extends ChangeNotifier {
  static final RegExp _upperAsciiRegex = RegExp(r'[A-Z]');
  static final RegExp _lowerAsciiRegex = RegExp(r'[a-z]');
  static final RegExp _trailingCaretRegex = RegExp(r'\s*\^\s*$');
  static final RegExp _outerParensRegex = RegExp(r'^\(|\)$');
  static final RegExp _whitespaceRegex = RegExp(r'\s+');
  ScreenplayEditorController({
    required List<ScreenplayElement> elements,
    this.autoContdEnabled = true,
    this.activeRevisionKey = 'white',
  }) : _elements = List<ScreenplayElement>.from(
          elements.isEmpty
              ? const [
                  ScreenplayElement(
                    id: 'el_0',
                    type: ScreenplayElementType.transition,
                    text: 'FADE IN:',
                  ),
                ]
              : elements,
        ) {
    _focusedIndex = _elements.length - 1;
  }

  static final RegExp _sceneStartRegex = RegExp(
    r'^(INT\.\/EXT\.|INT\/EXT\.|I\/E\.|INT\.|EXT\.|EST\.)(\s|$)',
    caseSensitive: false,
  );

  List<ScreenplayElement> _elements;
  final List<List<ScreenplayElement>> _undoStack = [];
  final List<List<ScreenplayElement>> _redoStack = [];
  final List<int> _undoFocusStack = [];
  final List<int> _redoFocusStack = [];
  int _focusedIndex = 0;
  int _idCounter = 1000;
  int _structureVersion = 0;
  int _lastTypingUndoIndex = -1;
  DateTime _lastTypingUndoAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool autoContdEnabled;
  String activeRevisionKey;

  List<ScreenplayElement> get elements => List.unmodifiable(_elements);
  int get focusedIndex => _focusedIndex.clamp(0, _elements.length - 1);
  int get structureVersion => _structureVersion;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  bool get isRevisionTrackingActive =>
      activeRevisionKey.isNotEmpty && activeRevisionKey != 'white';

  String _nextId() => 'el_${DateTime.now().microsecondsSinceEpoch}_${_idCounter++}';

  void _pushUndoSnapshot({bool resetTypingBurst = true}) {
    _structureVersion++;
    _undoStack.add(List<ScreenplayElement>.from(_elements));
    _undoFocusStack.add(focusedIndex);
    if (_undoStack.length > 100) {
      _undoStack.removeAt(0);
      _undoFocusStack.removeAt(0);
    }
    _redoStack.clear();
    _redoFocusStack.clear();
    if (resetTypingBurst) {
      _lastTypingUndoIndex = -1;
    }
  }

  void _maybePushTypingSnapshot(int index, String prevText, String nextText) {
    final now = DateTime.now();
    final sameBlock = _lastTypingUndoIndex == index;
    final elapsedMs = now.difference(_lastTypingUndoAt).inMilliseconds;
    final wordBoundary = nextText.endsWith(' ') && !prevText.endsWith(' ');
    final bigJump = (nextText.length - prevText.length).abs() > 1;
    if (!sameBlock || elapsedMs > 1200 || wordBoundary || bigJump) {
      _pushUndoSnapshot(resetTypingBurst: false);
      _lastTypingUndoIndex = index;
    }
    _lastTypingUndoAt = now;
  }

  ScreenplayElement _applyRevisionDiff(
    ScreenplayElement previous,
    ScreenplayElement updated,
  ) {
    if (!isRevisionTrackingActive) return updated;
    final maxChars = WgaPaginator.maxCharsForType(
      updated.type,
      compactColumn: updated.isDualDialogue,
      text: updated.text,
    );
    final existing = previous.revisionColorKey == activeRevisionKey
        ? previous.revisedLines
        : const <int>{};
    final nextLines = ProductionToolsService.computeRevisedLineIndices(
      oldText: previous.text,
      newText: updated.text,
      maxChars: maxChars,
      existingRevised: existing,
    );
    if (nextLines.isEmpty) {
      return updated.copyWith(clearRevision: true);
    }
    return updated.copyWith(
      revisionColorKey: activeRevisionKey,
      revisedLines: nextLines,
    );
  }

  ScreenplayElement _markWholeElementRevised(ScreenplayElement el) {
    if (!isRevisionTrackingActive) return el;
    final maxChars = WgaPaginator.maxCharsForType(
      el.type,
      compactColumn: el.isDualDialogue,
      text: el.text,
    );
    final lineCount = WgaPaginator.wrapText(el.text, maxChars).length;
    return el.copyWith(
      revisionColorKey: activeRevisionKey,
      revisedLines: {for (int i = 0; i < lineCount; i++) i},
    );
  }

  void clearAllRevisions() {
    _pushUndoSnapshot();
    _elements = ProductionToolsService.clearRevisionMarks(_elements);
    notifyListeners();
  }

  void toggleElementRevision(int index) {
    if (index < 0 || index >= _elements.length) return;
    _pushUndoSnapshot();
    final el = _elements[index];
    if (el.hasRevisions) {
      _elements[index] = el.copyWith(clearRevision: true);
    } else {
      final revKey = isRevisionTrackingActive ? activeRevisionKey : 'blue';
      final maxChars = WgaPaginator.maxCharsForType(
        el.type,
        compactColumn: el.isDualDialogue,
        text: el.text,
      );
      final lineCount = WgaPaginator.wrapText(el.text, maxChars).length;
      _elements[index] = el.copyWith(
        revisionColorKey: revKey,
        revisedLines: {for (int i = 0; i < lineCount; i++) i},
      );
    }
    notifyListeners();
  }

  void setFocusedIndex(int index) {
    if (index < 0 || index >= _elements.length || index == _focusedIndex) return;
    _focusedIndex = index;
    notifyListeners();
  }

  void replaceAll(List<ScreenplayElement> nextElements, {int? focusIndex}) {
    _pushUndoSnapshot();
    _elements = List<ScreenplayElement>.from(nextElements);
    if (focusIndex != null) {
      _focusedIndex = focusIndex.clamp(0, _elements.length - 1);
    }
    notifyListeners();
  }

  bool undo() {
    if (_undoStack.isEmpty) return false;
    _structureVersion++;
    _lastTypingUndoIndex = -1;
    _redoStack.add(List<ScreenplayElement>.from(_elements));
    _redoFocusStack.add(focusedIndex);
    _elements = _undoStack.removeLast();
    final restoredFocus = _undoFocusStack.isNotEmpty
        ? _undoFocusStack.removeLast()
        : _focusedIndex;
    _focusedIndex = restoredFocus.clamp(0, _elements.length - 1);
    notifyListeners();
    return true;
  }

  bool redo() {
    if (_redoStack.isEmpty) return false;
    _structureVersion++;
    _lastTypingUndoIndex = -1;
    _undoStack.add(List<ScreenplayElement>.from(_elements));
    _undoFocusStack.add(focusedIndex);
    _elements = _redoStack.removeLast();
    final restoredFocus = _redoFocusStack.isNotEmpty
        ? _redoFocusStack.removeLast()
        : _focusedIndex;
    _focusedIndex = restoredFocus.clamp(0, _elements.length - 1);
    notifyListeners();
    return true;
  }

  void toggleDualDialogue(int index) {
    if (index < 0 || index >= _elements.length) return;
    int charIdx = -1;
    for (int k = index; k >= 0; k--) {
      final t = _elements[k].type;
      if (t == ScreenplayElementType.character) {
        charIdx = k;
        break;
      }
      if (t != ScreenplayElementType.dialogue &&
          t != ScreenplayElementType.parenthetical) {
        break;
      }
    }
    if (charIdx < 0) return;

    int prevScan = charIdx - 1;
    while (prevScan >= 0 &&
        (_elements[prevScan].type == ScreenplayElementType.dialogue ||
            _elements[prevScan].type == ScreenplayElementType.parenthetical)) {
      prevScan--;
    }
    final hasPrevCharacter =
        prevScan >= 0 && _elements[prevScan].type == ScreenplayElementType.character;

    int targetCharIdx = charIdx;
    if (!hasPrevCharacter && !_elements[charIdx].isDualDialogue) {
      int nextScan = charIdx + 1;
      while (nextScan < _elements.length &&
          (_elements[nextScan].type == ScreenplayElementType.dialogue ||
              _elements[nextScan].type == ScreenplayElementType.parenthetical)) {
        nextScan++;
      }
      if (nextScan < _elements.length &&
          _elements[nextScan].type == ScreenplayElementType.character) {
        targetCharIdx = nextScan;
      }
    }

    _pushUndoSnapshot();
    final nextVal = !_elements[targetCharIdx].isDualDialogue;
    var updated = _elements[targetCharIdx].copyWith(isDualDialogue: nextVal);
    if (isRevisionTrackingActive) {
      updated = _markWholeElementRevised(updated);
    }
    _elements[targetCharIdx] = updated;
    _structureVersion++;
    notifyListeners();
  }

  /// Live Fountain auto-detection while typing in block [index].
  EditorStepOutcome onTextChanged(
    int index,
    String rawText, {
    int? cursorOffset,
  }) {
    if (index < 0 || index >= _elements.length) {
      return EditorStepOutcome(focusedIndex: focusedIndex);
    }
    final current = _elements[index];
    var nextType = current.type;
    var nextText = rawText;
    int? cursor;

    final trimmedLeft = rawText.trimLeft();
    final upper = trimmedLeft.toUpperCase();

    if (current.type == ScreenplayElementType.action) {
      if (_sceneStartRegex.hasMatch(trimmedLeft)) {
        nextType = ScreenplayElementType.sceneHeading;
        nextText = rawText.toUpperCase();
      } else if (trimmedLeft.startsWith('.') &&
          !trimmedLeft.startsWith('..') &&
          trimmedLeft.length > 1) {
        final leadingSpaces = rawText.length - trimmedLeft.length;
        nextType = ScreenplayElementType.sceneHeading;
        nextText = trimmedLeft.substring(1).toUpperCase();
        if (cursorOffset != null) {
          cursor = (cursorOffset - (leadingSpaces + 1)).clamp(0, nextText.length);
        }
      } else if (trimmedLeft.startsWith('>') && !trimmedLeft.endsWith('<')) {
        final afterMarker = trimmedLeft.substring(1).trimLeft();
        final removed = rawText.length - afterMarker.length;
        nextType = ScreenplayElementType.transition;
        nextText = afterMarker.toUpperCase();
        if (cursorOffset != null) {
          cursor = (cursorOffset - removed).clamp(0, nextText.length);
        }
      } else if (upper == 'FADE IN:' ||
          upper == 'FADE OUT.' ||
          upper == 'FADE TO BLACK.' ||
          (trimmedLeft == upper &&
              _upperAsciiRegex.hasMatch(trimmedLeft) &&
              upper.endsWith('TO:'))) {
        nextType = ScreenplayElementType.transition;
        nextText = rawText.toUpperCase();
      } else if (trimmedLeft.startsWith('@') && trimmedLeft.length > 1) {
        final leadingSpaces = rawText.length - trimmedLeft.length;
        nextType = ScreenplayElementType.character;
        nextText = trimmedLeft.substring(1).toUpperCase();
        if (cursorOffset != null) {
          cursor = (cursorOffset - (leadingSpaces + 1)).clamp(0, nextText.length);
        }
      }
    } else if (current.type == ScreenplayElementType.character &&
        rawText.trimRight().endsWith('^')) {
      final cleaned =
          rawText.replaceFirst(_trailingCaretRegex, '').toUpperCase();
      _pushUndoSnapshot();
      _elements[index] = _applyRevisionDiff(
        current,
        current.copyWith(text: cleaned, isDualDialogue: true),
      );
      _focusedIndex = index;
      notifyListeners();
      return EditorStepOutcome(
        focusedIndex: index,
        cursorOffset: (cursorOffset ?? cleaned.length).clamp(0, cleaned.length),
      );
    } else if (current.type == ScreenplayElementType.sceneHeading ||
        current.type == ScreenplayElementType.character ||
        current.type == ScreenplayElementType.transition) {
      nextText = rawText.toUpperCase();
    } else if (current.type == ScreenplayElementType.dialogue &&
        trimmedLeft == '(') {
      nextType = ScreenplayElementType.parenthetical;
      nextText = '()';
      cursor = 1;
    }

    if (nextType != current.type || nextText != current.text) {
      if (nextType != current.type) {
        _pushUndoSnapshot();
      } else {
        _maybePushTypingSnapshot(index, current.text, nextText);
      }
      _elements[index] = _applyRevisionDiff(
        current,
        current.copyWith(type: nextType, text: nextText),
      );
      _focusedIndex = index;
      notifyListeners();
    }

    final showAuto = nextType == ScreenplayElementType.character ||
        nextType == ScreenplayElementType.sceneHeading;
    return EditorStepOutcome(
      focusedIndex: index,
      cursorOffset: cursor,
      openAutocomplete: showAuto && nextText.trim().isNotEmpty,
    );
  }

  /// Direct Ctrl+1..6 element conversion.
  EditorStepOutcome setElementType(int index, ScreenplayElementType targetType) {
    if (index < 0 || index >= _elements.length) {
      return EditorStepOutcome(focusedIndex: focusedIndex);
    }
    _pushUndoSnapshot();
    final current = _elements[index];
    var text = current.text;
    int? cursor;

    if (targetType == ScreenplayElementType.sceneHeading ||
        targetType == ScreenplayElementType.character ||
        targetType == ScreenplayElementType.transition) {
      text = text.toUpperCase();
    } else if (targetType == ScreenplayElementType.parenthetical) {
      final t = text.trim();
      if (t.isEmpty) {
        text = '()';
        cursor = 1;
      } else if (!t.startsWith('(') || !t.endsWith(')')) {
        text = '($t)';
      }
    }

    _elements[index] = _markWholeElementRevised(
      current.copyWith(type: targetType, text: text),
    );
    _focusedIndex = index;
    notifyListeners();
    return EditorStepOutcome(
      focusedIndex: index,
      cursorOffset: cursor,
      openAutocomplete:
          targetType == ScreenplayElementType.character && text.trim().isEmpty,
    );
  }

  /// Smart Tab state transitions matching Highland 2 / Fade In workflow.
  EditorStepOutcome handleTab(int index, {int cursorOffset = 0}) {
    if (index < 0 || index >= _elements.length) {
      return EditorStepOutcome(focusedIndex: focusedIndex);
    }
    _pushUndoSnapshot();
    final current = _elements[index];
    final isEmpty = current.text.trim().isEmpty;
    final safeCursor = cursorOffset.clamp(0, current.text.length);

    switch (current.type) {
      case ScreenplayElementType.action:
        final upper = current.text.toUpperCase();
        _elements[index] = _markWholeElementRevised(
          current.copyWith(
            type: ScreenplayElementType.character,
            text: upper,
          ),
        );
        _focusedIndex = index;
        notifyListeners();
        return EditorStepOutcome(
          focusedIndex: index,
          cursorOffset: upper.length,
          openAutocomplete: isEmpty,
        );

      case ScreenplayElementType.character:
        _elements[index] = _markWholeElementRevised(
          current.copyWith(
            type: ScreenplayElementType.transition,
            text: current.text.toUpperCase(),
          ),
        );
        _focusedIndex = index;
        notifyListeners();
        return EditorStepOutcome(focusedIndex: index);

      case ScreenplayElementType.transition:
        _elements[index] = _markWholeElementRevised(
          current.copyWith(type: ScreenplayElementType.action),
        );
        _focusedIndex = index;
        notifyListeners();
        return EditorStepOutcome(focusedIndex: index);

      case ScreenplayElementType.dialogue:
        if (isEmpty || safeCursor == 0) {
          final inner = current.text.trim();
          final nextText = inner.isEmpty ? '()' : '($inner)';
          _elements[index] = _markWholeElementRevised(
            current.copyWith(
              type: ScreenplayElementType.parenthetical,
              text: nextText,
            ),
          );
          _focusedIndex = index;
          notifyListeners();
          return EditorStepOutcome(
            focusedIndex: index,
            cursorOffset: inner.isEmpty ? 1 : nextText.length - 1,
          );
        }
        return EditorStepOutcome(focusedIndex: index);

      case ScreenplayElementType.parenthetical:
        final inner = current.text.trim().replaceAll(_outerParensRegex, '');
        _elements[index] = _markWholeElementRevised(
          current.copyWith(
            type: ScreenplayElementType.dialogue,
            text: inner,
          ),
        );
        _focusedIndex = index;
        notifyListeners();
        return EditorStepOutcome(focusedIndex: index, cursorOffset: inner.length);

      default:
        return EditorStepOutcome(focusedIndex: index);
    }
  }

  /// Reverse Tab transition keeping keyboard focus inside the editor.
  EditorStepOutcome handleShiftTab(int index, {int cursorOffset = 0}) {
    if (index < 0 || index >= _elements.length) {
      return EditorStepOutcome(focusedIndex: focusedIndex);
    }
    final current = _elements[index];
    final safeCursor = cursorOffset.clamp(0, current.text.length);
    switch (current.type) {
      case ScreenplayElementType.transition:
        _pushUndoSnapshot();
        _elements[index] = _markWholeElementRevised(
          current.copyWith(
            type: ScreenplayElementType.character,
            text: current.text.toUpperCase(),
          ),
        );
        _focusedIndex = index;
        notifyListeners();
        return EditorStepOutcome(
          focusedIndex: index,
          cursorOffset: safeCursor.clamp(0, _elements[index].text.length),
        );

      case ScreenplayElementType.character:
        _pushUndoSnapshot();
        _elements[index] = _markWholeElementRevised(
          current.copyWith(type: ScreenplayElementType.action),
        );
        _focusedIndex = index;
        notifyListeners();
        return EditorStepOutcome(focusedIndex: index, cursorOffset: safeCursor);

      case ScreenplayElementType.parenthetical:
        _pushUndoSnapshot();
        final inner = current.text.trim().replaceAll(_outerParensRegex, '');
        _elements[index] = _markWholeElementRevised(
          current.copyWith(
            type: ScreenplayElementType.dialogue,
            text: inner,
          ),
        );
        _focusedIndex = index;
        notifyListeners();
        return EditorStepOutcome(
          focusedIndex: index,
          cursorOffset: safeCursor.clamp(0, inner.length),
        );

      default:
        return EditorStepOutcome(focusedIndex: index);
    }
  }

  /// Smart Enter: splits text at [cursorOffset]..[selectionEnd], replaces
  /// selections, and applies screenplay transitions at end-of-block.
  EditorStepOutcome handleEnter(
    int index, {
    int? cursorOffset,
    int? selectionEnd,
  }) {
    if (index < 0 || index >= _elements.length) {
      return EditorStepOutcome(focusedIndex: focusedIndex);
    }
    _pushUndoSnapshot();
    var current = _elements[index];
    final len = current.text.length;
    final rawStart = (cursorOffset ?? len).clamp(0, len);
    final rawEnd = (selectionEnd ?? rawStart).clamp(rawStart, len);
    final hasSelection = rawEnd > rawStart;

    if (rawStart < len) {
      final beforeRaw = current.text.substring(0, rawStart);
      final afterRaw = current.text.substring(rawEnd);
      final beforeTrimmed =
          afterRaw.trim().isNotEmpty ? beforeRaw.trimRight() : beforeRaw;
      final afterTrimmed = afterRaw.trimLeft();

      if (afterTrimmed.isNotEmpty) {
        if (beforeTrimmed.isEmpty) {
          final blankAbove = _markWholeElementRevised(
            ScreenplayElement(
              id: _nextId(),
              type: ScreenplayElementType.action,
              text: '',
            ),
          );
          final moved = _applyRevisionDiff(
            current,
            current.copyWith(text: afterTrimmed),
          );
          _elements[index] = moved;
          _elements.insert(index, blankAbove);
          final movedIdx = index + 1;
          _focusedIndex = movedIdx;
          notifyListeners();
          return EditorStepOutcome(focusedIndex: movedIdx, cursorOffset: 0);
        }

        var headText = beforeTrimmed;
        if (current.type == ScreenplayElementType.parenthetical) {
          final rawHead = headText.trim();
          if (!rawHead.startsWith('(') || !rawHead.endsWith(')')) {
            headText = '(${rawHead.replaceAll(_outerParensRegex, '')})';
          }
        }
        _elements[index] = _applyRevisionDiff(
          current,
          current.copyWith(text: headText),
        );
        final nextType = switch (current.type) {
          ScreenplayElementType.dialogue ||
          ScreenplayElementType.character ||
          ScreenplayElementType.parenthetical =>
            ScreenplayElementType.dialogue,
          _ => ScreenplayElementType.action,
        };
        return _insertAfter(index, nextType, initialText: afterTrimmed);
      }

      if (hasSelection) {
        current = _applyRevisionDiff(
          current,
          current.copyWith(text: beforeRaw),
        );
        _elements[index] = current;
      }
    }

    final trimmed = current.text.trim();

    if (current.type == ScreenplayElementType.action &&
        trimmed.isNotEmpty &&
        _looksLikeAllCapsCharacter(trimmed)) {
      var cue = trimmed.startsWith('@') ? trimmed.substring(1).trim() : trimmed;
      cue = _applyAutoContdIfNeeded(index, cue.toUpperCase());
      current = _markWholeElementRevised(
        current.copyWith(
          type: ScreenplayElementType.character,
          text: cue,
        ),
      );
      _elements[index] = current;
    }

    switch (current.type) {
      case ScreenplayElementType.sceneHeading:
      case ScreenplayElementType.transition:
      case ScreenplayElementType.centered:
        return _insertAfter(index, ScreenplayElementType.action);

      case ScreenplayElementType.action:
        return _insertAfter(index, ScreenplayElementType.action);

      case ScreenplayElementType.character:
        final normalizedCue = _applyAutoContdIfNeeded(
          index,
          current.text.trim().toUpperCase(),
        );
        _elements[index] = current.copyWith(text: normalizedCue);
        return _insertAfter(index, ScreenplayElementType.dialogue);

      case ScreenplayElementType.parenthetical:
        final raw = current.text.trim();
        if (!raw.startsWith('(') || !raw.endsWith(')')) {
          final cleaned = raw.replaceAll(_outerParensRegex, '');
          _elements[index] = current.copyWith(text: '($cleaned)');
        }
        return _insertAfter(index, ScreenplayElementType.dialogue);

      case ScreenplayElementType.dialogue:
        if (trimmed.isEmpty) {
          _elements[index] = current.copyWith(type: ScreenplayElementType.action);
          _focusedIndex = index;
          notifyListeners();
          return EditorStepOutcome(focusedIndex: index, cursorOffset: 0);
        }
        return _insertAfter(index, ScreenplayElementType.action);

      default:
        return _insertAfter(index, ScreenplayElementType.action);
    }
  }

  EditorStepOutcome deleteEmptyElement(int index) {
    if (index < 0 || index >= _elements.length) {
      return EditorStepOutcome(focusedIndex: focusedIndex);
    }
    final current = _elements[index];
    if (current.text.isNotEmpty) {
      return EditorStepOutcome(focusedIndex: index);
    }
    if (current.type != ScreenplayElementType.action &&
        current.type != ScreenplayElementType.sceneHeading) {
      _pushUndoSnapshot();
      _elements[index] = current.copyWith(type: ScreenplayElementType.action);
      _focusedIndex = index;
      notifyListeners();
      return EditorStepOutcome(focusedIndex: index, cursorOffset: 0);
    }
    if (index == 0) {
      return EditorStepOutcome(focusedIndex: 0);
    }
    _pushUndoSnapshot();
    _elements.removeAt(index);
    final nextFocus = (index - 1).clamp(0, _elements.length - 1);
    _focusedIndex = nextFocus;
    notifyListeners();
    return EditorStepOutcome(
      focusedIndex: nextFocus,
      cursorOffset: _elements[nextFocus].text.length,
    );
  }

  /// Backspace at offset 0 of a non-empty block merges it into the block above.
  EditorStepOutcome mergeWithPrevious(int index) {
    if (index <= 0 || index >= _elements.length) {
      return EditorStepOutcome(focusedIndex: focusedIndex, cursorOffset: 0);
    }
    _pushUndoSnapshot();
    final prev = _elements[index - 1];
    final curr = _elements[index];
    final joinCursor = prev.text.length;
    final needsSpace = prev.text.isNotEmpty &&
        curr.text.isNotEmpty &&
        !prev.text.endsWith(' ') &&
        !curr.text.startsWith(' ');
    final rawMerged = '${prev.text}${needsSpace ? ' ' : ''}${curr.text}';
    final mergedText = _isUpperCaseType(prev.type)
        ? rawMerged.toUpperCase()
        : rawMerged;
    _elements[index - 1] = _applyRevisionDiff(
      prev,
      prev.copyWith(text: mergedText),
    );
    _elements.removeAt(index);
    final nextFocus = index - 1;
    _focusedIndex = nextFocus;
    notifyListeners();
    return EditorStepOutcome(
      focusedIndex: nextFocus,
      cursorOffset: joinCursor,
    );
  }

  /// Forward Delete at the end of a block pulls the next block up into it.
  EditorStepOutcome deleteForwardAtEnd(int index) {
    if (index < 0 || index >= _elements.length - 1) {
      return EditorStepOutcome(
        focusedIndex: focusedIndex,
        cursorOffset: index >= 0 && index < _elements.length
            ? _elements[index].text.length
            : 0,
      );
    }
    _pushUndoSnapshot();
    final curr = _elements[index];
    final next = _elements[index + 1];
    final stayCursor = curr.text.length;
    final needsSpace = curr.text.isNotEmpty &&
        next.text.isNotEmpty &&
        !curr.text.endsWith(' ') &&
        !next.text.startsWith(' ');
    final rawMerged = '${curr.text}${needsSpace ? ' ' : ''}${next.text}';
    final mergedText = _isUpperCaseType(curr.type)
        ? rawMerged.toUpperCase()
        : rawMerged;
    _elements[index] = _applyRevisionDiff(
      curr,
      curr.copyWith(text: mergedText),
    );
    _elements.removeAt(index + 1);
    _focusedIndex = index;
    notifyListeners();
    return EditorStepOutcome(
      focusedIndex: index,
      cursorOffset: stayCursor,
    );
  }

  /// Move cursor vertically across screenplay blocks while preserving column.
  EditorStepOutcome moveFocusVertical(int index, int delta, int columnOffset) {
    final target = (index + delta).clamp(0, _elements.length - 1);
    if (target == index) {
      return EditorStepOutcome(
        focusedIndex: index,
        cursorOffset: delta < 0 ? 0 : _elements[index].text.length,
      );
    }
    _focusedIndex = target;
    notifyListeners();
    return EditorStepOutcome(
      focusedIndex: target,
      cursorOffset: columnOffset.clamp(0, _elements[target].text.length),
      verticalDelta: delta,
    );
  }

  /// Move cursor horizontally across adjacent block boundaries.
  EditorStepOutcome moveFocusHorizontal(int index, int delta) {
    final target = (index + delta).clamp(0, _elements.length - 1);
    if (target == index) {
      return EditorStepOutcome(
        focusedIndex: index,
        cursorOffset: delta < 0 ? 0 : _elements[index].text.length,
      );
    }
    _focusedIndex = target;
    notifyListeners();
    return EditorStepOutcome(
      focusedIndex: target,
      cursorOffset: delta < 0 ? _elements[target].text.length : 0,
    );
  }

  bool _isUpperCaseType(ScreenplayElementType type) =>
      type == ScreenplayElementType.sceneHeading ||
      type == ScreenplayElementType.character ||
      type == ScreenplayElementType.transition;

  EditorStepOutcome _insertAfter(
    int index,
    ScreenplayElementType nextType, {
    String initialText = '',
  }) {
    final newEl = _markWholeElementRevised(
      ScreenplayElement(
        id: _nextId(),
        type: nextType,
        text: initialText,
      ),
    );
    final insertIdx = index + 1;
    _elements.insert(insertIdx, newEl);
    _focusedIndex = insertIdx;
    notifyListeners();
    return EditorStepOutcome(focusedIndex: insertIdx, cursorOffset: 0);
  }

  bool _looksLikeAllCapsCharacter(String line) {
    if (line.startsWith('@') && line.length > 1) return true;
    if (line.startsWith('.') || line.startsWith('>') || line.startsWith('!')) {
      return false;
    }
    if (line.endsWith('TO:') || line == 'FADE IN:' || line == 'FADE OUT.') {
      return false;
    }
    final hasUpper = _upperAsciiRegex.hasMatch(line);
    final hasLower = _lowerAsciiRegex.hasMatch(line);
    final wordCount = line.split(_whitespaceRegex).length;
    return hasUpper && !hasLower && wordCount <= 3 && line.length <= 28;
  }

  String _applyAutoContdIfNeeded(int index, String cue) {
    if (!autoContdEnabled || cue.isEmpty || cue.contains('CONT')) return cue;
    final base = ScreenplayAutocompleteExtractor.normalizeCharacterName(cue);
    if (base.isEmpty) return cue;

    int seenActionCount = 0;
    for (int i = index - 1; i >= 0; i--) {
      final el = _elements[i];
      if (el.type == ScreenplayElementType.sceneHeading) return cue;
      if (el.type == ScreenplayElementType.action) {
        seenActionCount++;
        if (seenActionCount > 2) return cue;
      }
      if (el.type == ScreenplayElementType.character) {
        final prevBase =
            ScreenplayAutocompleteExtractor.normalizeCharacterName(el.text);
        if (prevBase == base && seenActionCount > 0) {
          return '$cue (CONT\'D)';
        }
        return cue;
      }
    }
    return cue;
  }
}
