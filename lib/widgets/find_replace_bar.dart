import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/screenplay_element.dart';
import '../services/production_tools_service.dart';
import '../theme/app_theme.dart';

class FindSearchState {
  const FindSearchState({
    this.query = '',
    this.matchCase = false,
    this.activeMatch,
  });

  final String query;
  final bool matchCase;
  final FindMatch? activeMatch;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FindSearchState &&
        other.query == query &&
        other.matchCase == matchCase &&
        other.activeMatch?.elementId == activeMatch?.elementId &&
        other.activeMatch?.startOffset == activeMatch?.startOffset &&
        other.activeMatch?.endOffset == activeMatch?.endOffset;
  }

  @override
  int get hashCode => Object.hash(
        query,
        matchCase,
        activeMatch?.elementId,
        activeMatch?.startOffset,
        activeMatch?.endOffset,
      );
}

class FindReplaceBar extends StatefulWidget {
  const FindReplaceBar({
    super.key,
    required this.elements,
    this.documentVersion = 0,
    required this.initialShowReplace,
    required this.onJumpToMatch,
    this.onSearchStateChanged,
    required this.onReplaceElements,
    required this.onClose,
  });

  final List<ScreenplayElement> elements;
  final int documentVersion;
  final bool initialShowReplace;
  final ValueChanged<FindMatch> onJumpToMatch;
  final ValueChanged<FindSearchState>? onSearchStateChanged;
  final ValueChanged<List<ScreenplayElement>> onReplaceElements;
  final VoidCallback onClose;

  @override
  State<FindReplaceBar> createState() => FindReplaceBarState();
}

class FindReplaceBarState extends State<FindReplaceBar> {
  final TextEditingController _findCtrl = TextEditingController();
  final TextEditingController _replaceCtrl = TextEditingController();
  final FocusNode _findFocus = FocusNode();
  final FocusNode _replaceFocus = FocusNode();

  late bool _showReplace;
  Timer? _searchDebounce;
  bool _matchCase = false;
  List<FindMatch> _matches = const [];
  int _activeMatchIndex = 0;
  String _lastQuery = '';
  bool _lastMatchCase = false;

  bool get _searchIsStale =>
      _lastQuery != _findCtrl.text || _lastMatchCase != _matchCase;

  @override
  void initState() {
    super.initState();
    _showReplace = widget.initialShowReplace;
    _lockSearchFocus();
  }

  void _lockSearchFocus() {
    _findFocus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _findFocus.requestFocus();
      Future<void>.delayed(const Duration(milliseconds: 30), () {
        if (mounted && !_replaceFocus.hasFocus) {
          _findFocus.requestFocus();
        }
      });
    });
  }

  void _notifySearchState() {
    widget.onSearchStateChanged?.call(
      FindSearchState(
        query: _findCtrl.text,
        matchCase: _matchCase,
        activeMatch: _matches.isEmpty ? null : _matches[_activeMatchIndex],
      ),
    );
  }

  @override
  void didUpdateWidget(covariant FindReplaceBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialShowReplace && !oldWidget.initialShowReplace) {
      setState(() => _showReplace = true);
    }
    if (oldWidget.documentVersion != widget.documentVersion ||
        oldWidget.elements.length != widget.elements.length) {
      final previousActive =
          _matches.isEmpty ? null : _matches[_activeMatchIndex];
      _recomputeMatches(
        jumpToActive: false,
        notifyParent: false,
        useSetState: false,
      );
      final nextActive =
          _matches.isEmpty ? null : _matches[_activeMatchIndex];
      if (previousActive?.elementId != nextActive?.elementId ||
          previousActive?.startOffset != nextActive?.startOffset ||
          previousActive?.endOffset != nextActive?.endOffset) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _notifySearchState();
        });
      }
    }
  }

  void focusSearch({bool openReplace = false}) {
    if (openReplace && !_showReplace) {
      setState(() => _showReplace = true);
    }
    _lockSearchFocus();
    _findCtrl.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _findCtrl.text.length,
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _findCtrl.dispose();
    _replaceCtrl.dispose();
    _findFocus.dispose();
    _replaceFocus.dispose();
    super.dispose();
  }

  void _recomputeMatches({
    bool jumpToActive = true,
    bool notifyParent = true,
    bool useSetState = true,
  }) {
    final query = _findCtrl.text;
    final matchCase = _matchCase;
    final queryChanged = query != _lastQuery || matchCase != _lastMatchCase;
    final found = ProductionToolsService.findMatches(
      widget.elements,
      query,
      matchCase: matchCase,
    );
    int nextIdx = 0;
    if (found.isNotEmpty && !queryChanged) {
      nextIdx = _activeMatchIndex.clamp(0, found.length - 1);
    }
    void apply() {
      _matches = found;
      _activeMatchIndex = nextIdx;
      _lastQuery = query;
      _lastMatchCase = matchCase;
    }

    if (useSetState) {
      setState(apply);
    } else {
      apply();
    }
    if (notifyParent) {
      _notifySearchState();
    }
    if (jumpToActive && found.isNotEmpty) {
      widget.onJumpToMatch(found[nextIdx]);
    }
  }

  void _stepMatch(int delta) {
    _searchDebounce?.cancel();
    if (_searchIsStale) {
      _recomputeMatches(jumpToActive: true);
      return;
    }
    if (_matches.isEmpty) return;
    final nextIdx = (_activeMatchIndex + delta) % _matches.length;
    final wrapped = nextIdx < 0 ? nextIdx + _matches.length : nextIdx;
    setState(() => _activeMatchIndex = wrapped);
    _notifySearchState();
    widget.onJumpToMatch(_matches[wrapped]);
  }

  void _replaceCurrent() {
    _searchDebounce?.cancel();
    if (_searchIsStale) {
      _recomputeMatches(jumpToActive: true);
      return;
    }
    if (_matches.isEmpty) return;
    final target = _matches[_activeMatchIndex];
    final nextElements = ProductionToolsService.replaceSingle(
      widget.elements,
      target,
      _replaceCtrl.text,
    );
    widget.onReplaceElements(nextElements);
  }

  void _replaceAll() {
    _searchDebounce?.cancel();
    if (_searchIsStale) {
      _recomputeMatches(jumpToActive: false);
    }
    if (_findCtrl.text.isEmpty || _matches.isEmpty) return;
    final nextElements = ProductionToolsService.replaceAll(
      widget.elements,
      _findCtrl.text,
      _replaceCtrl.text,
      matchCase: _matchCase,
    );
    widget.onReplaceElements(nextElements);
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(
        color: EighthPageColors.mutedText,
        fontSize: 11.5,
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
        borderSide: const BorderSide(color: EighthPageColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(4),
        borderSide: const BorderSide(color: EighthPageColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(4),
        borderSide: const BorderSide(color: EighthPageColors.focusedBorder),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final countLabel = _findCtrl.text.isEmpty
        ? '0 matches'
        : _matches.isEmpty
            ? '0 matches'
            : '${_activeMatchIndex + 1} of ${_matches.length}';

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
        const SingleActivator(LogicalKeyboardKey.enter, shift: true): () =>
            _stepMatch(-1),
      },
      child: Container(
        decoration: const BoxDecoration(
          color: EighthPageColors.panelSurface,
          border: Border(
            bottom: BorderSide(color: EighthPageColors.border, width: 1),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _SmallIconButton(
                  label: _showReplace ? 'v' : '>',
                  tooltip: 'Toggle Replace',
                  onTap: () => setState(() => _showReplace = !_showReplace),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 240,
                  height: 28,
                  child: TextField(
                    controller: _findCtrl,
                    focusNode: _findFocus,
                    maxLines: 1,
                    cursorColor: EighthPageColors.primaryText,
                    cursorWidth: 1.5,
                    onChanged: (_) {
                      _searchDebounce?.cancel();
                      _searchDebounce = Timer(
                        const Duration(milliseconds: 120),
                        () {
                          if (mounted) _recomputeMatches(jumpToActive: false);
                        },
                      );
                    },
                    onSubmitted: (_) {
                      _searchDebounce?.cancel();
                      if (_searchIsStale || _matches.isEmpty) {
                        _recomputeMatches(jumpToActive: true);
                      } else {
                        _stepMatch(1);
                      }
                      _findFocus.requestFocus();
                    },
                    style: const TextStyle(
                      color: EighthPageColors.primaryText,
                      fontSize: 12,
                    ),
                    decoration: _inputDecoration('Find in script...'),
                  ),
                ),
                const SizedBox(width: 6),
                _SmallIconButton(
                  label: 'Aa',
                  tooltip: 'Match Case',
                  active: _matchCase,
                  onTap: () {
                    _searchDebounce?.cancel();
                    setState(() => _matchCase = !_matchCase);
                    _recomputeMatches(jumpToActive: true);
                    _findFocus.requestFocus();
                  },
                ),
                const SizedBox(width: 8),
                Text(
                  countLabel,
                  style: const TextStyle(
                    color: EighthPageColors.secondaryText,
                    fontSize: 11.5,
                  ),
                ),
                const SizedBox(width: 8),
                _SmallIconButton(
                  label: '↑',
                  tooltip: 'Previous Match (Shift+Enter)',
                  onTap: () => _stepMatch(-1),
                ),
                const SizedBox(width: 4),
                _SmallIconButton(
                  label: '↓',
                  tooltip: 'Next Match (Enter)',
                  onTap: () => _stepMatch(1),
                ),
                const Spacer(),
                _SmallIconButton(
                  label: '×',
                  tooltip: 'Close (Esc)',
                  onTap: widget.onClose,
                ),
              ],
            ),
            if (_showReplace) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const SizedBox(width: 30),
                  SizedBox(
                    width: 240,
                    height: 28,
                    child: TextField(
                      controller: _replaceCtrl,
                      focusNode: _replaceFocus,
                      maxLines: 1,
                      cursorColor: EighthPageColors.primaryText,
                      cursorWidth: 1.5,
                      onSubmitted: (_) {
                        if (_matches.isNotEmpty) {
                          _replaceCurrent();
                        }
                        _replaceFocus.requestFocus();
                      },
                      style: const TextStyle(
                        color: EighthPageColors.primaryText,
                        fontSize: 12,
                      ),
                      decoration: _inputDecoration('Replace with...'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _SmallTextButton(
                    label: 'Replace',
                    onTap: _matches.isEmpty ? null : _replaceCurrent,
                  ),
                  const SizedBox(width: 4),
                  _SmallTextButton(
                    label: 'Replace All',
                    onTap: _matches.isEmpty ? null : _replaceAll,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SmallIconButton extends StatelessWidget {
  const _SmallIconButton({
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? EighthPageColors.primaryText
                : EighthPageColors.elevatedSurface,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: active
                  ? EighthPageColors.primaryText
                  : EighthPageColors.border,
              width: 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active
                  ? EighthPageColors.deskVoid
                  : EighthPageColors.primaryText,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _SmallTextButton extends StatelessWidget {
  const _SmallTextButton({
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: EighthPageColors.elevatedSurface,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: EighthPageColors.border, width: 1),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: enabled
                ? EighthPageColors.primaryText
                : EighthPageColors.mutedText,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
