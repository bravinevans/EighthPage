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
}

class PaginatedPage {
  const PaginatedPage({
    required this.pageNumber,
    required this.lines,
  });

  final int pageNumber;
  final List<PaginatedLine> lines;
}

class PaginationResult {
  const PaginationResult({
    required this.pages,
    required this.elementStartPage,
    required this.eighthPagesLabel,
  });

  final List<PaginatedPage> pages;
  final Map<String, int> elementStartPage;
  final String eighthPagesLabel;

  int get totalPages => pages.isEmpty ? 1 : pages.length;
}

class WgaPaginator {
  static const int linesPerPage = 55;

  static PaginationResult paginate(List<ScreenplayElement> elements) {
    final pages = <PaginatedPage>[];
    final elementStartPage = <String, int>{};
    var currentLines = <PaginatedLine>[];

    int currentPageNumber() => pages.length + 1;
    int remainingLines() => linesPerPage - currentLines.length;

    void flushPage() {
      if (currentLines.isEmpty) return;
      pages.add(PaginatedPage(pageNumber: currentPageNumber(), lines: currentLines));
      currentLines = <PaginatedLine>[];
    }

    void addBlankLines(int count) {
      if (currentLines.isEmpty) return;
      for (int i = 0; i < count && remainingLines() > 0; i++) {
        currentLines.add(
          const PaginatedLine(
            type: ScreenplayElementType.action,
            text: '',
            leftMarginIn: 1.5,
            rightMarginIn: 1.0,
          ),
        );
      }
    }

    int i = 0;
    while (i < elements.length) {
      final el = elements[i];

      if (el.type == ScreenplayElementType.pageBreak) {
        elementStartPage[el.id] = currentPageNumber();
        flushPage();
        i++;
        continue;
      }

      // Group Character + following Parenthetical / Dialogue into one atomic block
      if (el.type == ScreenplayElementType.character) {
        final block = <ScreenplayElement>[el];
        int j = i + 1;
        while (j < elements.length &&
            (elements[j].type == ScreenplayElementType.dialogue ||
                elements[j].type == ScreenplayElementType.parenthetical)) {
          block.add(elements[j]);
          j++;
        }
        _paginateDialogueBlock(
          block: block,
          currentLines: () => currentLines,
          currentPageNumber: currentPageNumber,
          remainingLines: remainingLines,
          addBlankLines: addBlankLines,
          flushPage: flushPage,
          elementStartPage: elementStartPage,
        );
        i = j;
        continue;
      }

      final wrapped = _wrapElement(el);
      final blankBefore = el.type == ScreenplayElementType.sceneHeading ? 2 : 1;
      final effectiveBlankBefore = currentLines.isEmpty ? 0 : blankBefore;

      // WGA Scene Heading orphan protection: require heading + 1 blank + >=2 following lines
      if (el.type == ScreenplayElementType.sceneHeading) {
        int followingNeeded = 0;
        if (i + 1 < elements.length) {
          final nextEl = elements[i + 1];
          if (nextEl.type == ScreenplayElementType.character) {
            followingNeeded = 4; // 1 blank + character + 2 dialogue lines
          } else {
            final nextLines = _wrapElement(nextEl).length;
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
      pages.add(PaginatedPage(pageNumber: currentPageNumber(), lines: currentLines));
    }

    return PaginationResult(
      pages: pages,
      elementStartPage: elementStartPage,
      eighthPagesLabel: _computeEighthPages(pages),
    );
  }

  static void _paginateDialogueBlock({
    required List<ScreenplayElement> block,
    required List<PaginatedLine> Function() currentLines,
    required int Function() currentPageNumber,
    required int Function() remainingLines,
    required void Function(int) addBlankLines,
    required void Function() flushPage,
    required Map<String, int> elementStartPage,
  }) {
    final characterEl = block.first;
    final cueLines = _wrapElement(characterEl);
    final bodyLines = <PaginatedLine>[];
    for (int k = 1; k < block.length; k++) {
      bodyLines.addAll(_wrapElement(block[k]));
    }

    final minBodyOnStart = bodyLines.length < 2 ? bodyLines.length : 2;
    final blankBefore = currentLines().isEmpty ? 0 : 1;
    final minStartNeeded = blankBefore + cueLines.length + minBodyOnStart;

    // Orphan protection: never leave Character cue alone or with <2 lines at bottom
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

      // Must split across page boundary: reserve 1 line at bottom for (MORE)
      final takeCount = avail - 1;
      if (takeCount < 2) {
        // Not enough room for 2 lines + (MORE); undo cue if just placed and push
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
            rightMarginIn: 1.0,
            isContinuationMarker: cursor > 0,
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
        const PaginatedLine(
          type: ScreenplayElementType.dialogue,
          text: '(MORE)',
          leftMarginIn: 2.5,
          rightMarginIn: 2.5,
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
          rightMarginIn: 1.0,
          isContinuationMarker: true,
        ),
      );
    }
  }

  static List<PaginatedLine> _wrapElement(ScreenplayElement el) {
    final spec = _layoutSpecFor(el);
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
        ),
      );
    }
    return result;
  }

  static _ElementLayoutSpec _layoutSpecFor(ScreenplayElement el) {
    switch (el.type) {
      case ScreenplayElementType.sceneHeading:
        return const _ElementLayoutSpec(
          leftMarginIn: 1.5,
          rightMarginIn: 1.0,
          maxChars: 60,
          bold: true,
        );
      case ScreenplayElementType.action:
        return const _ElementLayoutSpec(
          leftMarginIn: 1.5,
          rightMarginIn: 1.0,
          maxChars: 60,
        );
      case ScreenplayElementType.character:
        return const _ElementLayoutSpec(
          leftMarginIn: 3.7,
          rightMarginIn: 1.0,
          maxChars: 38,
        );
      case ScreenplayElementType.parenthetical:
        return const _ElementLayoutSpec(
          leftMarginIn: 3.1,
          rightMarginIn: 2.9,
          maxChars: 25,
        );
      case ScreenplayElementType.dialogue:
        return const _ElementLayoutSpec(
          leftMarginIn: 2.5,
          rightMarginIn: 2.5,
          maxChars: 35,
        );
      case ScreenplayElementType.transition:
        final isFadeIn = el.text.trim().toUpperCase() == 'FADE IN:';
        return _ElementLayoutSpec(
          leftMarginIn: isFadeIn ? 1.5 : 5.5,
          rightMarginIn: 1.0,
          maxChars: isFadeIn ? 60 : 20,
          align: isFadeIn ? PaginatedLineAlign.left : PaginatedLineAlign.right,
        );
      case ScreenplayElementType.centered:
        return const _ElementLayoutSpec(
          leftMarginIn: 1.5,
          rightMarginIn: 1.0,
          maxChars: 60,
          align: PaginatedLineAlign.center,
        );
      case ScreenplayElementType.lyric:
        return const _ElementLayoutSpec(
          leftMarginIn: 2.5,
          rightMarginIn: 2.5,
          maxChars: 35,
          italic: true,
        );
      case ScreenplayElementType.section:
      case ScreenplayElementType.synopsis:
      case ScreenplayElementType.pageBreak:
        return const _ElementLayoutSpec(
          leftMarginIn: 1.5,
          rightMarginIn: 1.0,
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

  static String _computeEighthPages(List<PaginatedPage> pages) {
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
