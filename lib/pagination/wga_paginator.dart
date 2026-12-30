import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';

enum PaginatedLineAlign { left, right, center }

class PaginatedLine {
  const PaginatedLine({
    this.elementId,
    required this.type,
    required this.text,
    required this.leftMarginIn,
    required this.rightMarginIn,
    this.bold = false,
    this.italic = false,
    this.align = PaginatedLineAlign.left,
    this.sceneNumber,
    this.isContinuationMarker = false,
    this.isRevised = false,
    this.revisionColorKey,
    this.dualRightLine,
  });

  final String? elementId;
  final ScreenplayElementType type;
  final String text;
  final double leftMarginIn;
  final double rightMarginIn;
  final bool bold;
  final bool italic;
  final PaginatedLineAlign align;
  final String? sceneNumber;
  final bool isContinuationMarker;
  final bool isRevised;
  final String? revisionColorKey;
  final PaginatedLine? dualRightLine;
}

class PaginatedPage {
  const PaginatedPage({
    required this.pageNumber,
    String? pageLabel,
    required this.lines,
  }) : pageLabel = pageLabel ?? '$pageNumber';

  final int pageNumber;
  final String pageLabel;
  final List<PaginatedLine> lines;

  bool get hasRevisions => lines.any(
        (l) => l.isRevised || (l.dualRightLine?.isRevised ?? false),
      );

  String? get dominantRevisionKey {
    String? found;
    for (final line in lines) {
      if (line.isRevised &&
          line.revisionColorKey != null &&
          line.revisionColorKey!.isNotEmpty &&
          line.revisionColorKey != 'white') {
        found = line.revisionColorKey;
      }
      final right = line.dualRightLine;
      if (right != null &&
          right.isRevised &&
          right.revisionColorKey != null &&
          right.revisionColorKey!.isNotEmpty &&
          right.revisionColorKey != 'white') {
        found = right.revisionColorKey;
      }
    }
    return found;
  }
}

class PaginationResult {
  const PaginationResult({
    required this.pages,
    required this.elementStartPage,
    required this.eighthPagesLabel,
    this.linesPerPage = WgaPaginator.linesPerPage,
  });

  final List<PaginatedPage> pages;
  final Map<String, int> elementStartPage;
  final String eighthPagesLabel;
  final int linesPerPage;

  int get totalPages => pages.isEmpty ? 1 : pages.length;

  String labelForPageNumber(int pageNumber) {
    if (pageNumber >= 1 && pageNumber <= pages.length) {
      return pages[pageNumber - 1].pageLabel;
    }
    return '$pageNumber';
  }
}

class WgaPaginator {
  static const int linesPerPage = 55;

  static int maxCharsForType(
    ScreenplayElementType type, {
    bool compactColumn = false,
    String text = '',
  }) {
    if (compactColumn) {
      switch (type) {
        case ScreenplayElementType.parenthetical:
          return 24;
        case ScreenplayElementType.character:
        case ScreenplayElementType.dialogue:
        case ScreenplayElementType.lyric:
          return 28;
        default:
          break;
      }
    }
    switch (type) {
      case ScreenplayElementType.sceneHeading:
      case ScreenplayElementType.action:
      case ScreenplayElementType.centered:
      case ScreenplayElementType.section:
      case ScreenplayElementType.synopsis:
      case ScreenplayElementType.pageBreak:
        return 60;
      case ScreenplayElementType.character:
        return 38;
      case ScreenplayElementType.parenthetical:
        return 25;
      case ScreenplayElementType.dialogue:
      case ScreenplayElementType.lyric:
        return 35;
      case ScreenplayElementType.transition:
        return text.trim().toUpperCase() == 'FADE IN:' ? 60 : 25;
    }
  }

  static PaginationResult paginate(
    List<ScreenplayElement> elements, {
    Map<String, String> lockedPageAnchors = const <String, String>{},
    ScreenplayPaperSize paperSize = ScreenplayPaperSize.usLetter,
  }) {
    final maxLines = paperSize.linesPerPage;
    final rightDeltaIn = paperSize.rightMarginDeltaIn;
    final pages = <PaginatedPage>[];
    final elementStartPage = <String, int>{};
    var currentLines = <PaginatedLine>[];

    final isLocked = lockedPageAnchors.isNotEmpty;
    String currentBaseLabel = '1';
    int aPageSuffixIndex = 0;

    String activePageLabel() {
      if (!isLocked) return '${pages.length + 1}';
      if (aPageSuffixIndex <= 0) return currentBaseLabel;
      return '$currentBaseLabel${_alphaSuffix(aPageSuffixIndex)}';
    }

    int currentPageNumber() => pages.length + 1;
    int remainingLines() => maxLines - currentLines.length;

    void flushPage({String? nextLockedBaseLabel}) {
      if (currentLines.isEmpty) {
        if (isLocked && nextLockedBaseLabel != null) {
          currentBaseLabel = nextLockedBaseLabel;
          aPageSuffixIndex = 0;
        }
        return;
      }
      pages.add(
        PaginatedPage(
          pageNumber: currentPageNumber(),
          pageLabel: activePageLabel(),
          lines: currentLines,
        ),
      );
      currentLines = <PaginatedLine>[];
      if (isLocked) {
        if (nextLockedBaseLabel != null) {
          currentBaseLabel = nextLockedBaseLabel;
          aPageSuffixIndex = 0;
        } else {
          aPageSuffixIndex++;
        }
      }
    }

    void addBlankLines(int count) {
      if (currentLines.isEmpty) return;
      for (int i = 0; i < count && remainingLines() > 0; i++) {
        currentLines.add(
          PaginatedLine(
            type: ScreenplayElementType.action,
            text: '',
            leftMarginIn: 1.5,
            rightMarginIn: 1.0 - rightDeltaIn,
          ),
        );
      }
    }

    int i = 0;
    while (i < elements.length) {
      final el = elements[i];

      // Suppress Fountain outline notes (# Section / = Synopsis) from printed pages
      if (el.type == ScreenplayElementType.section ||
          el.type == ScreenplayElementType.synopsis) {
        elementStartPage[el.id] = currentPageNumber();
        i++;
        continue;
      }

      // Enforce locked page anchor boundary if this element starts a locked page
      if (isLocked) {
        final anchoredLabel = lockedPageAnchors[el.id];
        if (anchoredLabel != null &&
            anchoredLabel.isNotEmpty &&
            anchoredLabel != currentBaseLabel) {
          flushPage(nextLockedBaseLabel: anchoredLabel);
        }
      }

      if (el.type == ScreenplayElementType.pageBreak) {
        elementStartPage[el.id] = currentPageNumber();
        flushPage();
        i++;
        continue;
      }

      // Group Character + following Parenthetical / Dialogue into one block (or Dual Dialogue pair)
      if (el.type == ScreenplayElementType.character) {
        final leftBlock = <ScreenplayElement>[el];
        int j = i + 1;
        while (j < elements.length &&
            (elements[j].type == ScreenplayElementType.dialogue ||
                elements[j].type == ScreenplayElementType.parenthetical)) {
          leftBlock.add(elements[j]);
          j++;
        }

        // Check for side-by-side Dual Dialogue (^)
        if (!el.isDualDialogue &&
            j < elements.length &&
            elements[j].type == ScreenplayElementType.character &&
            elements[j].isDualDialogue) {
          final rightBlock = <ScreenplayElement>[elements[j]];
          int k = j + 1;
          while (k < elements.length &&
              (elements[k].type == ScreenplayElementType.dialogue ||
                  elements[k].type == ScreenplayElementType.parenthetical)) {
            rightBlock.add(elements[k]);
            k++;
          }

          _paginateDualDialogueBlocks(
            leftBlock: leftBlock,
            rightBlock: rightBlock,
            currentLines: () => currentLines,
            currentPageNumber: currentPageNumber,
            remainingLines: remainingLines,
            addBlankLines: addBlankLines,
            flushPage: () => flushPage(),
            elementStartPage: elementStartPage,
            maxLines: maxLines,
            rightDeltaIn: rightDeltaIn,
          );
          i = k;
          continue;
        }

        _paginateDialogueBlock(
          block: leftBlock,
          currentLines: () => currentLines,
          currentPageNumber: currentPageNumber,
          remainingLines: remainingLines,
          addBlankLines: addBlankLines,
          flushPage: () => flushPage(),
          elementStartPage: elementStartPage,
          rightDeltaIn: rightDeltaIn,
        );
        i = j;
        continue;
      }

      final wrapped = _wrapElement(el, rightDeltaIn: rightDeltaIn);
      final blankBefore = el.type == ScreenplayElementType.sceneHeading ? 2 : 1;
      final effectiveBlankBefore = currentLines.isEmpty ? 0 : blankBefore;

      // WGA Scene Heading orphan protection: require heading + 1 blank + >=2 following lines
      if (el.type == ScreenplayElementType.sceneHeading) {
        int followingNeeded = 0;
        int nextIdx = i + 1;
        while (nextIdx < elements.length &&
            (elements[nextIdx].type == ScreenplayElementType.section ||
                elements[nextIdx].type == ScreenplayElementType.synopsis)) {
          nextIdx++;
        }
        if (nextIdx < elements.length) {
          final nextEl = elements[nextIdx];
          if (nextEl.type == ScreenplayElementType.character) {
            followingNeeded = 4;
          } else {
            final nextLines = _wrapElement(nextEl, rightDeltaIn: rightDeltaIn).length;
            followingNeeded = 1 + (nextLines < 2 ? nextLines : 2);
          }
        }
        final totalNeeded = effectiveBlankBefore + wrapped.length + followingNeeded;
        if (currentLines.isNotEmpty && remainingLines() < totalNeeded) {
          flushPage();
        }
      } else if (currentLines.isNotEmpty &&
          remainingLines() < effectiveBlankBefore + wrapped.length) {
        flushPage();
      }

      if (currentLines.isNotEmpty) {
        addBlankLines(blankBefore);
      }
      elementStartPage[el.id] = currentPageNumber();

      for (final line in wrapped) {
        if (remainingLines() <= 0) {
          flushPage();
        }
        currentLines.add(line);
      }
      i++;
    }

    if (currentLines.isNotEmpty || pages.isEmpty) {
      pages.add(
        PaginatedPage(
          pageNumber: currentPageNumber(),
          pageLabel: activePageLabel(),
          lines: currentLines,
        ),
      );
    }

    return PaginationResult(
      pages: pages,
      elementStartPage: elementStartPage,
      eighthPagesLabel: _computeEighthPages(pages, linesPerPage: maxLines),
      linesPerPage: maxLines,
    );
  }

  static void _paginateDualDialogueBlocks({
    required List<ScreenplayElement> leftBlock,
    required List<ScreenplayElement> rightBlock,
    required List<PaginatedLine> Function() currentLines,
    required int Function() currentPageNumber,
    required int Function() remainingLines,
    required void Function(int) addBlankLines,
    required void Function() flushPage,
    required Map<String, int> elementStartPage,
    required int maxLines,
    required double rightDeltaIn,
  }) {
    final leftLines = <PaginatedLine>[];
    for (final el in leftBlock) {
      leftLines.addAll(
        _wrapDualColumnElement(el, isRightColumn: false, rightDeltaIn: rightDeltaIn),
      );
    }
    final rightLines = <PaginatedLine>[];
    for (final el in rightBlock) {
      rightLines.addAll(
        _wrapDualColumnElement(el, isRightColumn: true, rightDeltaIn: rightDeltaIn),
      );
    }

    final totalRows =
        leftLines.length > rightLines.length ? leftLines.length : rightLines.length;
    final blankBefore = currentLines().isEmpty ? 0 : 1;

    if (currentLines().isNotEmpty &&
        totalRows <= maxLines &&
        remainingLines() < blankBefore + totalRows) {
      flushPage();
    }

    if (currentLines().isNotEmpty) {
      addBlankLines(1);
    }

    final startPage = currentPageNumber();
    for (final el in leftBlock) {
      elementStartPage.putIfAbsent(el.id, () => startPage);
    }
    for (final el in rightBlock) {
      elementStartPage.putIfAbsent(el.id, () => startPage);
    }

    for (int r = 0; r < totalRows; r++) {
      if (remainingLines() <= 0) {
        flushPage();
      }
      final left = r < leftLines.length
          ? leftLines[r]
          : PaginatedLine(
              type: ScreenplayElementType.dialogue,
              text: '',
              leftMarginIn: 1.5,
              rightMarginIn: 4.1 - rightDeltaIn,
            );
      final right = r < rightLines.length ? rightLines[r] : null;
      if (left.elementId != null) {
        elementStartPage.putIfAbsent(left.elementId!, () => currentPageNumber());
      }
      if (right?.elementId != null) {
        elementStartPage.putIfAbsent(right!.elementId!, () => currentPageNumber());
      }
      currentLines().add(
        PaginatedLine(
          elementId: left.elementId ?? right?.elementId,
          type: left.type,
          text: left.text,
          leftMarginIn: left.leftMarginIn,
          rightMarginIn: left.rightMarginIn,
          bold: left.bold,
          italic: left.italic,
          align: left.align,
          isRevised: left.isRevised || (right?.isRevised ?? false),
          revisionColorKey: left.revisionColorKey ?? right?.revisionColorKey,
          dualRightLine: right,
        ),
      );
    }
  }

  static List<PaginatedLine> _wrapDualColumnElement(
    ScreenplayElement el, {
    required bool isRightColumn,
    double rightDeltaIn = 0.0,
  }) {
    final maxChars = maxCharsForType(el.type, compactColumn: true, text: el.text);
    final rawLines = wrapText(el.text, maxChars);
    final leftIn = isRightColumn ? 4.6 : 1.5;
    final rightIn = (isRightColumn ? 1.0 : 4.1) - rightDeltaIn;
    final align = (el.type == ScreenplayElementType.character ||
            el.type == ScreenplayElementType.parenthetical)
        ? PaginatedLineAlign.center
        : PaginatedLineAlign.left;

    return [
      for (int i = 0; i < rawLines.length; i++)
        PaginatedLine(
          elementId: el.id,
          type: el.type,
          text: rawLines[i],
          leftMarginIn: leftIn,
          rightMarginIn: rightIn,
          italic: el.type == ScreenplayElementType.lyric,
          align: align,
          isRevised: el.hasRevisions && el.revisedLines.contains(i),
          revisionColorKey: el.revisionColorKey,
        ),
    ];
  }

  static void _paginateDialogueBlock({
    required List<ScreenplayElement> block,
    required List<PaginatedLine> Function() currentLines,
    required int Function() currentPageNumber,
    required int Function() remainingLines,
    required void Function(int) addBlankLines,
    required void Function() flushPage,
    required Map<String, int> elementStartPage,
    required double rightDeltaIn,
  }) {
    final characterEl = block.first;
    final cueLines = _wrapElement(characterEl, rightDeltaIn: rightDeltaIn);
    final bodyLines = <PaginatedLine>[];
    for (int k = 1; k < block.length; k++) {
      bodyLines.addAll(_wrapElement(block[k], rightDeltaIn: rightDeltaIn));
    }

    final minBodyOnStart = bodyLines.length < 2 ? bodyLines.length : 2;
    final blankBefore = currentLines().isEmpty ? 0 : 1;
    final minStartNeeded = blankBefore + cueLines.length + minBodyOnStart;

    if (currentLines().isNotEmpty && remainingLines() < minStartNeeded) {
      flushPage();
    }

    if (currentLines().isNotEmpty) {
      addBlankLines(1);
    }

    final startPage = currentPageNumber();
    for (final el in block) {
      elementStartPage.putIfAbsent(el.id, () => startPage);
    }

    currentLines().addAll(cueLines);

    if (bodyLines.isEmpty) return;

    final baseCharName = characterEl.text
        .replaceAll(RegExp(r'\s*\(CONT.?D\)\s*$', caseSensitive: false), '')
        .trim()
        .toUpperCase();

    int cursor = 0;
    while (cursor < bodyLines.length) {
      final remainingAfterCursor = bodyLines.length - cursor;
      final avail = remainingLines();

      if (remainingAfterCursor <= avail) {
        for (int idx = cursor; idx < bodyLines.length; idx++) {
          final line = bodyLines[idx];
          if (line.elementId != null) {
            elementStartPage.putIfAbsent(line.elementId!, () => currentPageNumber());
          }
          currentLines().add(line);
        }
        break;
      }

      final takeCount = avail - 1;
      if (takeCount < 2) {
        if (cursor == 0 && currentLines().length >= cueLines.length) {
          currentLines().removeRange(
            currentLines().length - cueLines.length,
            currentLines().length,
          );
          if (currentLines().isNotEmpty && currentLines().last.text.isEmpty) {
            currentLines().removeLast();
          }
        }
        flushPage();
        currentLines().add(
          PaginatedLine(
            elementId: characterEl.id,
            type: ScreenplayElementType.character,
            text: cursor == 0 ? characterEl.text.toUpperCase() : '$baseCharName (CONT\'D)',
            leftMarginIn: 3.7,
            rightMarginIn: 1.0 - rightDeltaIn,
            isContinuationMarker: cursor > 0,
            isRevised: cursor == 0 && characterEl.hasRevisions,
            revisionColorKey: characterEl.revisionColorKey,
          ),
        );
        continue;
      }

      for (int idx = cursor; idx < cursor + takeCount; idx++) {
        final line = bodyLines[idx];
        if (line.elementId != null) {
          elementStartPage.putIfAbsent(line.elementId!, () => currentPageNumber());
        }
        currentLines().add(line);
      }
      cursor += takeCount;

      currentLines().add(
        PaginatedLine(
          type: ScreenplayElementType.dialogue,
          text: '(MORE)',
          leftMarginIn: 2.5,
          rightMarginIn: 2.5 - rightDeltaIn,
          align: PaginatedLineAlign.center,
          isContinuationMarker: true,
        ),
      );
      flushPage();

      currentLines().add(
        PaginatedLine(
          elementId: characterEl.id,
          type: ScreenplayElementType.character,
          text: '$baseCharName (CONT\'D)',
          leftMarginIn: 3.7,
          rightMarginIn: 1.0 - rightDeltaIn,
          isContinuationMarker: true,
        ),
      );
    }
  }

  static List<PaginatedLine> _wrapElement(
    ScreenplayElement el, {
    double rightDeltaIn = 0.0,
  }) {
    final spec = _layoutSpecFor(el, rightDeltaIn: rightDeltaIn);
    final rawLines = wrapText(el.text, spec.maxChars);
    final result = <PaginatedLine>[];
    for (int i = 0; i < rawLines.length; i++) {
      result.add(
        PaginatedLine(
          elementId: el.id,
          type: el.type,
          text: rawLines[i],
          leftMarginIn: spec.leftMarginIn,
          rightMarginIn: spec.rightMarginIn,
          bold: spec.bold,
          italic: spec.italic,
          align: spec.align,
          sceneNumber: (i == 0 && el.type == ScreenplayElementType.sceneHeading)
              ? el.sceneNumber
              : null,
          isRevised: el.hasRevisions && el.revisedLines.contains(i),
          revisionColorKey: el.revisionColorKey,
        ),
      );
    }
    return result;
  }

  static _ElementLayoutSpec _layoutSpecFor(
    ScreenplayElement el, {
    double rightDeltaIn = 0.0,
  }) {
    switch (el.type) {
      case ScreenplayElementType.sceneHeading:
        return _ElementLayoutSpec(
          leftMarginIn: 1.5,
          rightMarginIn: 1.0 - rightDeltaIn,
          maxChars: 60,
          bold: true,
        );
      case ScreenplayElementType.action:
        return _ElementLayoutSpec(
          leftMarginIn: 1.5,
          rightMarginIn: 1.0 - rightDeltaIn,
          maxChars: 60,
        );
      case ScreenplayElementType.character:
        return _ElementLayoutSpec(
          leftMarginIn: 3.7,
          rightMarginIn: 1.0 - rightDeltaIn,
          maxChars: 38,
        );
      case ScreenplayElementType.parenthetical:
        return _ElementLayoutSpec(
          leftMarginIn: 3.1,
          rightMarginIn: 2.9 - rightDeltaIn,
          maxChars: 25,
        );
      case ScreenplayElementType.dialogue:
        return _ElementLayoutSpec(
          leftMarginIn: 2.5,
          rightMarginIn: 2.5 - rightDeltaIn,
          maxChars: 35,
        );
      case ScreenplayElementType.transition:
        final isFadeIn = el.text.trim().toUpperCase() == 'FADE IN:';
        return _ElementLayoutSpec(
          leftMarginIn: isFadeIn ? 1.5 : 5.0,
          rightMarginIn: 1.0 - rightDeltaIn,
          maxChars: isFadeIn ? 60 : 25,
          align: isFadeIn ? PaginatedLineAlign.left : PaginatedLineAlign.right,
        );
      case ScreenplayElementType.centered:
        return _ElementLayoutSpec(
          leftMarginIn: 1.5,
          rightMarginIn: 1.0 - rightDeltaIn,
          maxChars: 60,
          align: PaginatedLineAlign.center,
        );
      case ScreenplayElementType.lyric:
        return _ElementLayoutSpec(
          leftMarginIn: 2.5,
          rightMarginIn: 2.5 - rightDeltaIn,
          maxChars: 35,
          italic: true,
        );
      case ScreenplayElementType.section:
      case ScreenplayElementType.synopsis:
      case ScreenplayElementType.pageBreak:
        return _ElementLayoutSpec(
          leftMarginIn: 1.5,
          rightMarginIn: 1.0 - rightDeltaIn,
          maxChars: 60,
          italic: true,
        );
    }
  }

  static List<String> wrapText(String text, int maxChars) {
    final normalized = text.replaceAll('\r\n', '\n');
    final paragraphs = normalized.split('\n');
    final wrapped = <String>[];

    for (final para in paragraphs) {
      if (para.isEmpty) {
        wrapped.add('');
        continue;
      }
      final words = para.split(RegExp(r'\s+'));
      var current = '';
      for (final word in words) {
        if (word.isEmpty) continue;
        if (current.isEmpty) {
          if (word.length <= maxChars) {
            current = word;
          } else {
            for (int start = 0; start < word.length; start += maxChars) {
              final end = (start + maxChars).clamp(0, word.length);
              final slice = word.substring(start, end);
              if (end < word.length) {
                wrapped.add(slice);
              } else {
                current = slice;
              }
            }
          }
        } else if (current.length + 1 + word.length <= maxChars) {
          current = '$current $word';
        } else {
          wrapped.add(current);
          if (word.length <= maxChars) {
            current = word;
          } else {
            current = '';
            for (int start = 0; start < word.length; start += maxChars) {
              final end = (start + maxChars).clamp(0, word.length);
              final slice = word.substring(start, end);
              if (end < word.length) {
                wrapped.add(slice);
              } else {
                current = slice;
              }
            }
          }
        }
      }
      if (current.isNotEmpty || para.trim().isEmpty) {
        wrapped.add(current);
      }
    }

    return wrapped.isEmpty ? const [''] : wrapped;
  }

  static String _alphaSuffix(int index) {
    var n = index;
    final buf = StringBuffer();
    while (n > 0) {
      n--;
      buf.writeCharCode(65 + (n % 26));
      n ~/= 26;
    }
    return buf.toString().split('').reversed.join();
  }

  static String _computeEighthPages(
    List<PaginatedPage> pages, {
    int linesPerPage = WgaPaginator.linesPerPage,
  }) {
    if (pages.isEmpty) return '0/8';
    final fullPages = pages.length - 1;
    final lastLines = pages.last.lines.length.clamp(1, linesPerPage);
    final eighths = ((lastLines / linesPerPage) * 8).ceil().clamp(1, 8);
    if (eighths == 8) {
      return '${fullPages + 1}';
    }
    return fullPages == 0 ? '$eighths/8' : '$fullPages $eighths/8';
  }
}

class _ElementLayoutSpec {
  const _ElementLayoutSpec({
    required this.leftMarginIn,
    required this.rightMarginIn,
    required this.maxChars,
    this.bold = false,
    this.italic = false,
    this.align = PaginatedLineAlign.left,
  });

  final double leftMarginIn;
  final double rightMarginIn;
  final int maxChars;
  final bool bold;
  final bool italic;
  final PaginatedLineAlign align;
}
