import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';
import '../models/title_page_metadata.dart';
import '../pagination/wga_paginator.dart';
import '../services/production_tools_service.dart';

class SmartTextImporter {
  static final RegExp _numberedSceneRegex = RegExp(
    r'^([A-Z]?\d+(?:[\.\-]?[A-Z0-9]+)?)\s+(INT\.\/EXT\.|INT\/EXT|I\/E\.?|INT\.?|EXT\.?|EST\.?)\s+(.+)$',
    caseSensitive: false,
  );

  static final RegExp _sceneStartRegex = RegExp(
    r'^(INT\.\/EXT\.|INT\/EXT|I\/E\.?|INT\.?|EXT\.?|EST\.?)\s+(.+)$',
    caseSensitive: false,
  );

  static final RegExp _omittedSceneRegex = RegExp(
    r'^([A-Z]?\d+[A-Z]?)\s+OMITTED(?:\s+\1)?$',
    caseSensitive: false,
  );

  static final RegExp _timeOfDaySuffixRegex = RegExp(
    r'^(.+?)(?:\s+(?:[-–—]+\s*)?|\s*(?:--+|–|—)\s*)(DAY|NIGHT|DAWN|DUSK|CONTINUOUS|LATER|MORNING|EVENING|MOMENTS LATER|SAME TIME)$',
    caseSensitive: false,
  );

  static final RegExp _shotOrDirectivePrefixRegex = RegExp(
    r'^(?:INSERT\s+CUT|INSERT|ANGLE\s+ON|CLOSE\s+ON|(?:EXTREME\s+)?CLOSE[\s-]?UP(?:\s+ON)?|POV|P\.O\.V\.|SUPER|TITLE(?:\s+CARD)?|CARD|CHYRON|INTERCUT(?:\s+WITH)?|MONTAGE(?:\s+OF)?|FLASHBACK(?:\s+TO)?|SERIES\s+OF\s+SHOTS|SUBTITLE|SIGN|NOTE|ON\s+SCREEN|BACK\s+TO|TIME\s+CUT|MATCH\s+CUT(?:\s+TO)?)\s*:',
    caseSensitive: false,
  );

  static final RegExp _colonDialogueRegex = RegExp(
    r'^([A-Z][A-Za-z0-9 .\-\x27\(\)]{0,34}):\s+(.+)$',
  );

  static final RegExp _leadingParenRegex = RegExp(
    r'^\(([^)]+)\)\s*(.*)$',
  );

  static final RegExp _pageNumberOnlyRegex = RegExp(
    r'^(?:p\.?\s*)?[A-Z]?\d+[A-Z]?\.?$',
    caseSensitive: false,
  );

  static final RegExp _pageXOfYFooterRegex = RegExp(
    r'^(?:.{1,100}(?:\s{2,}|\t))?(?:page|pg\.?)\s+\d+\s*(?:of|/)\s*\d+$',
    caseSensitive: false,
  );

  static final RegExp _transitionRegex = RegExp(
    r'^(?:[A-Z][A-Z0-9 \-]{0,28}\s+TO:|(?:[A-Z][A-Z0-9 \-]{0,28}\s+)?TO\s+(?:BLACK|WHITE)[.:]?)$',
  );

  static final RegExp _runningHeaderRegex = RegExp(
    r'^(?:.+\s+(?:Rev\.?|Revision|Revised|Draft)\s+[\d/.\-A-Za-z]+\s+[A-Z]?\d+[A-Z]?\.?|\d{1,2}/\d{1,2}/\d{2,4}\s*\([^)]+\)\s*[\dA-Za-z.\s]+)$',
    caseSensitive: false,
  );

  static final RegExp _revHeaderWithPageRegex = RegExp(
    r'^(?:.+?\s+)??((?:(?:2nd|second|double)\s+)?(?:white|blue|pink|yellow|green|goldenrod|buff|salmon|cherry|tan))\s+(?:rev\.?|revision|revised|draft)(?:\s*\(([^()]*\d[^()]*)\)|\s+(\d{1,2}/\d{1,2}/\d{2,4}))?\s+[A-Z]?\d+[A-Z]?\.?$',
    caseSensitive: false,
  );

  static final RegExp _revDateParenHeaderRegex = RegExp(
    r'^(\d{1,2}/\d{1,2}/\d{2,4})\s*\(\s*((?:(?:2nd|second|double)[\s\-]+)?(?:w\s*h\s*i\s*t\s*e|b\s*l\s*u\s*e|p\s*i\s*n\s*k|y\s*e\s*l\s*l\s*o\s*w|g\s*r\s*e\s*e\s*n|g\s*o\s*l\s*d\s*e\s*n\s*r\s*o\s*d|b\s*u\s*f\s*f|s\s*a\s*l\s*m\s*o\s*n|c\s*h\s*e\s*r\s*r\s*y|t\s*a\s*n))(?:\b[^()]*)?\)\s*[A-Z]?\d+[A-Z]?\.?$',
    caseSensitive: false,
  );

  static final RegExp _revPrefixDateParenHeaderRegex = RegExp(
    r'^(?:(?:.+?\s+)?(?:rev\.?|revision|revised)\s+(\d{1,2}/\d{1,2}/\d{2,4})\s*\(\s*([^()]+?)\s*\)\s+[A-Z]?\d+[A-Z]?\.?|(?:rev\.?|revision|revised)\s+(\d{1,2}/\d{1,2}/\d{2,4})\s*\(\s*([^()]+?)\s*\))$',
    caseSensitive: false,
  );

  static final RegExp _parenRevColorRegex = RegExp(
    r'^(?:(?:final|revised|shooting|production|network|studio)\s+)*((?:(?:2nd|second|double)[\s\-]+)?(?:w\s*h\s*i\s*t\s*e|b\s*l\s*u\s*e|p\s*i\s*n\s*k|y\s*e\s*l\s*l\s*o\s*w|g\s*r\s*e\s*e\s*n|g\s*o\s*l\s*d\s*e\s*n\s*r\s*o\s*d|b\s*u\s*f\s*f|s\s*a\s*l\s*m\s*o\s*n|c\s*h\s*e\s*r\s*r\s*y|t\s*a\s*n))\b',
    caseSensitive: false,
  );

  static final RegExp _revBannerRegex = RegExp(
    r'\b((?:(?:2nd|second|double)[\s\-]+)?(?:blue|pink|yellow|green|goldenrod|buff|salmon|cherry|tan))\s+(?:rev\.?|revision|revised|draft)\b',
    caseSensitive: false,
  );

  static final RegExp _trailingSceneNumAndStarRegex = RegExp(
    r'\s{4,}[A-Z]?\d+(?:[\.\-]?[A-Z0-9]+)?\.?\s*(\**)$',
  );

  static final RegExp _trailingStarRegex = RegExp(r'\s+\*+$');

  static final RegExp _creditLineRegex = RegExp(
    r'^(written by|screenplay by|story by|teleplay by|by)$',
    caseSensitive: false,
  );

  static ScreenplayDocument importPlainText({
    required String id,
    required String rawText,
    String? filePath,
    String? fallbackTitle,
    DateTime? lastModified,
  }) {
    rawText = _stripRepeatedWatermarkLines(rawText);
    final normalizedLineEndings = rawText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final firstFormFeedPos = normalizedLineEndings.indexOf('\f');
    final hasFormFeed = firstFormFeedPos >= 0;
    final firstPageEndIndex = hasFormFeed
        ? '\n'
                .allMatches(normalizedLineEndings.substring(0, firstFormFeedPos))
                .length +
            1
        : null;
    final rawLines = normalizedLineEndings.replaceAll('\f', '\n').split('\n');

    final parsedTitle = _extractTitlePageAndStartIndex(
      rawLines,
      fallbackTitle: (fallbackTitle ?? '').trim(),
      hasFormFeed: hasFormFeed,
      firstPageEndIndex: firstPageEndIndex,
    );
    final margins = _detectLayoutMargins(rawLines, parsedTitle.bodyStartIndex);

    final elements = <ScreenplayElement>[];
    int counter = 0;
    String nextId() => 'el_${counter++}';

    String? detectedRevColorKey = parsedTitle.revisionColorKey;
    String? currentPageRevColorKey = parsedTitle.revisionColorKey;
    String detectedRevDate = parsedTitle.revisionDate;
    bool hasAnyAsterisk = false;
    final pendingRevColorIndices = <int>[];

    void recordHeaderRevision(String line) {
      final revInfo = _parseRevisionHeaderInfo(line);
      if (revInfo == null) return;
      if (revInfo.colorKey != null) {
        currentPageRevColorKey = revInfo.colorKey;
        detectedRevColorKey = revInfo.colorKey;
      }
      if (revInfo.date.isNotEmpty &&
          (revInfo.colorKey != null || detectedRevColorKey == null)) {
        detectedRevDate = revInfo.date;
      }
    }

    void addSingleElement(
      ScreenplayElementType type,
      String text, {
      String? sceneNumber,
      required bool revised,
    }) {
      final idx = elements.length;
      Set<int> revLines = const <int>{};
      String? revColor;
      if (revised) {
        hasAnyAsterisk = true;
        final maxChars = WgaPaginator.maxCharsForType(
          type,
          compactColumn: false,
          text: text,
        );
        final wrappedCount = WgaPaginator.wrapText(text, maxChars).length;
        final count = wrappedCount < 1 ? 1 : wrappedCount;
        revLines = {for (int li = 0; li < count; li++) li};
        if (currentPageRevColorKey != null) {
          revColor = currentPageRevColorKey;
        } else {
          pendingRevColorIndices.add(idx);
          revColor = 'blue';
        }
      }
      elements.add(
        ScreenplayElement(
          id: nextId(),
          type: type,
          text: text,
          sceneNumber: sceneNumber,
          revisionColorKey: revColor,
          revisedLines: revLines,
        ),
      );
    }

    void addPartElement(
      ScreenplayElementType type,
      List<({String text, bool revised, String? colorKey})> parts,
    ) {
      if (parts.isEmpty) return;
      final joined = _joinWrappedLines(parts.map((p) => p.text).toList());
      final revLines = _mapPartRevisionsToWrappedLines(
        type: type,
        joinedText: joined,
        parts: parts,
      );
      String? revColor;
      if (revLines.isNotEmpty) {
        hasAnyAsterisk = true;
        for (final p in parts) {
          if (p.revised && p.colorKey != null) {
            revColor = p.colorKey;
          }
        }
        if (revColor == null) {
          pendingRevColorIndices.add(elements.length);
          revColor = 'blue';
        }
      }
      elements.add(
        ScreenplayElement(
          id: nextId(),
          type: type,
          text: joined,
          revisionColorKey: revColor,
          revisedLines: revLines,
        ),
      );
    }

    bool seenTheEnd = false;
    int elementsAfterEnd = 0;

    int i = parsedTitle.bodyStartIndex;
    while (i < rawLines.length) {
      final rawLine = rawLines[i];
      final indent = _leadingSpaces(rawLine);
      final parsedLine = _stripLineAndDetectRevision(rawLine);
      final line = parsedLine.text;
      if (line.isEmpty) {
        i++;
        continue;
      }

      final rawTrimmed = rawLine.trim();
      if (_isNoiseOrHeaderLine(rawTrimmed)) {
        recordHeaderRevision(rawTrimmed);
        i++;
        continue;
      }
      if (_isNoiseOrHeaderLine(line)) {
        recordHeaderRevision(line);
        i++;
        continue;
      }

      // Drop scanned/OCR back-matter pages after THE END once real script content exists
      if (seenTheEnd) {
        if (_isSceneHeadingLine(line) != null) {
          seenTheEnd = false;
          elementsAfterEnd = 0;
        } else {
          elementsAfterEnd++;
          if (elementsAfterEnd > 4 || _looksLikeOcrGarbage(line)) {
            i++;
            continue;
          }
        }
      }

      final lower = line.toLowerCase();

      if (lower == 'the end' || lower == 'the end.') {
        addSingleElement(
          ScreenplayElementType.centered,
          'THE END',
          revised: parsedLine.hasAsterisk,
        );
        if (elements.length >= 8) {
          seenTheEnd = true;
        }
        i++;
        continue;
      }

      // Transitions
      if (lower == 'fade in' || lower == 'fade in:') {
        addSingleElement(
          ScreenplayElementType.transition,
          'FADE IN:',
          revised: parsedLine.hasAsterisk,
        );
        i++;
        continue;
      }
      if (lower == 'fade out' || lower == 'fade out.' || lower == 'fade out:') {
        addSingleElement(
          ScreenplayElementType.transition,
          'FADE OUT.',
          revised: parsedLine.hasAsterisk,
        );
        i++;
        continue;
      }
      if (lower == 'fade to black' || lower == 'fade to black.') {
        addSingleElement(
          ScreenplayElementType.transition,
          'FADE TO BLACK.',
          revised: parsedLine.hasAsterisk,
        );
        i++;
        continue;
      }
      if (_transitionRegex.hasMatch(line) ||
          (indent >= 38 &&
              RegExp(
                r'^(?:[A-Za-z0-9 \-]{2,28}\s+to(?:\s+(?:black|white)[.:]?)?:?|to\s+(?:black|white)[.:]?)$',
                caseSensitive: false,
              ).hasMatch(line))) {
        final upperLine = line.toUpperCase();
        final isToBlackOrWhite =
            RegExp(r'(?:^|\s)TO\s+(?:BLACK|WHITE)[.:]?$').hasMatch(upperLine);
        final clean = isToBlackOrWhite
            ? (RegExp(r'[.:]$').hasMatch(upperLine)
                ? upperLine
                : '$upperLine.')
            : (upperLine.endsWith(':') ? upperLine : '$upperLine:');
        addSingleElement(
          ScreenplayElementType.transition,
          clean,
          revised: parsedLine.hasAsterisk,
        );
        i++;
        continue;
      }

      // Scene Headings (numbered shooting-script headings & standard headings)
      final sceneInfo = _isSceneHeadingLine(line);
      if (sceneInfo != null) {
        addSingleElement(
          ScreenplayElementType.sceneHeading,
          sceneInfo.text,
          sceneNumber: sceneInfo.sceneNumber,
          revised: parsedLine.hasAsterisk,
        );
        i++;
        continue;
      }

      // Inline "CHARACTER: (parenthetical) Dialogue" lines
      final colonMatch = _matchInlineColonDialogue(line);
      if (colonMatch != null) {
        final speaker = _normalizeCharacterCue(colonMatch.group(1)!);
        final speech = colonMatch.group(2)!.trim();
        addSingleElement(
          ScreenplayElementType.character,
          speaker,
          revised: parsedLine.hasAsterisk,
        );
        final parenMatch = _leadingParenRegex.firstMatch(speech);
        final dialogueParts = <({String text, bool revised, String? colorKey})>[];
        if (parenMatch != null) {
          addSingleElement(
            ScreenplayElementType.parenthetical,
            '(${parenMatch.group(1)!.trim()})',
            revised: parsedLine.hasAsterisk,
          );
          final remainder = parenMatch.group(2)!.trim();
          if (remainder.isNotEmpty) {
            dialogueParts.add((
              text: remainder,
              revised: parsedLine.hasAsterisk,
              colorKey: currentPageRevColorKey,
            ));
          }
        } else {
          dialogueParts.add((
            text: speech,
            revised: parsedLine.hasAsterisk,
            colorKey: currentPageRevColorKey,
          ));
        }
        i++;
        while (i < rawLines.length) {
          final nextRaw = rawLines[i];
          final nextIndent = _leadingSpaces(nextRaw);
          final nextParsed = _stripLineAndDetectRevision(nextRaw);
          final nextLine = nextParsed.text;
          if (nextLine.isEmpty) break;
          final nextRawTrimmed = nextRaw.trim();
          if (_isNoiseOrHeaderLine(nextRawTrimmed)) {
            recordHeaderRevision(nextRawTrimmed);
            i++;
            continue;
          }
          if (_isNoiseOrHeaderLine(nextLine)) {
            recordHeaderRevision(nextLine);
            i++;
            continue;
          }
          if ((nextIndent - indent).abs() > 4) break;
          final nextLower = nextLine.toLowerCase();
          if (nextLower == 'the end' ||
              nextLower == 'the end.' ||
              nextLower == 'fade in' ||
              nextLower == 'fade in:' ||
              nextLower == 'fade out' ||
              nextLower == 'fade out.' ||
              nextLower == 'fade to black' ||
              nextLower == 'fade to black.') {
            break;
          }
          if (_transitionRegex.hasMatch(nextLine)) break;
          if (_isSceneHeadingLine(nextLine) != null) break;
          if (_isShotOrDirectiveLine(nextLine)) break;
          if (_matchInlineColonDialogue(nextLine) != null) break;
          if (_isLikelyCharacterCue(
            nextLine,
            indent: nextIndent,
            lines: rawLines,
            index: i,
            hasIndentedLayout: margins.hasIndentedLayout,
            cueMinIndent: margins.cueMinIndent,
          )) {
            break;
          }
          final prevText =
              dialogueParts.isNotEmpty ? dialogueParts.last.text : line;
          final prevEndsSentence =
              RegExp(r'[.!?]["\x27\u201d\u2019)]?$').hasMatch(prevText);
          final nextStartsUpper = RegExp(r'^[A-Z]').hasMatch(nextLine);
          if (prevEndsSentence && prevText.length < 52 && nextStartsUpper) {
            break;
          }
          dialogueParts.add((
            text: nextLine,
            revised: nextParsed.hasAsterisk,
            colorKey: currentPageRevColorKey,
          ));
          i++;
        }
        if (dialogueParts.isNotEmpty) {
          addPartElement(ScreenplayElementType.dialogue, dialogueParts);
        }
        continue;
      }

      // Standalone ALL-CAPS Character Cue followed by dialogue / parenthetical
      if (_isLikelyCharacterCue(
        line,
        indent: indent,
        lines: rawLines,
        index: i,
        hasIndentedLayout: margins.hasIndentedLayout,
        cueMinIndent: margins.cueMinIndent,
      )) {
        final speaker = _normalizeCharacterCue(line);
        if (speaker.isNotEmpty) {
          addSingleElement(
            ScreenplayElementType.character,
            speaker,
            revised: parsedLine.hasAsterisk,
          );
          i++;
          final dialogueParts =
              <({String text, bool revised, String? colorKey})>[];
          void flushDialogue() {
            if (dialogueParts.isEmpty) return;
            addPartElement(ScreenplayElementType.dialogue, dialogueParts);
            dialogueParts.clear();
          }

          while (i < rawLines.length) {
            final nextRaw = rawLines[i];
            final nextIndent = _leadingSpaces(nextRaw);
            final nextParsed = _stripLineAndDetectRevision(nextRaw);
            final nextLine = nextParsed.text;
            if (nextLine.isEmpty) {
              // In pdftotext -layout, a blank line between parenthetical and dialogue or between
              // two dialogue lines of the same indented block can occur across page breaks.
              final peek = _peekNextNonEmpty(rawLines, i + 1);
              if (peek != null &&
                  !_isNoiseOrHeaderLine(peek.text) &&
                  !_isEndOrTransitionLine(peek.text) &&
                  _isSceneHeadingLine(peek.text) == null &&
                  !_isShotOrDirectiveLine(peek.text) &&
                  !(_looksLikeAllCapsCue(peek.text) &&
                      !peek.text.startsWith('(')) &&
                  peek.indent >= margins.dialogueMinIndent) {
                flushDialogue();
                i++;
                continue;
              }
              break;
            }
            final nextRawTrimmed = rawLines[i].trim();
            if (_isNoiseOrHeaderLine(nextRawTrimmed)) {
              recordHeaderRevision(nextRawTrimmed);
              i++;
              continue;
            }
            if (_isNoiseOrHeaderLine(nextLine)) {
              recordHeaderRevision(nextLine);
              i++;
              continue;
            }
            if (_isEndOrTransitionLine(nextLine)) {
              break;
            }
            if (_isSceneHeadingLine(nextLine) != null) {
              break;
            }
            if (_isShotOrDirectiveLine(nextLine)) {
              break;
            }
            if (_looksLikeAllCapsCue(nextLine) &&
                !nextLine.startsWith('(') &&
                nextIndent >= margins.cueMinIndent) {
              break;
            }
            if (margins.hasIndentedLayout &&
                nextIndent < margins.dialogueMinIndent) {
              break;
            }
            if (nextLine.startsWith('(') && nextLine.endsWith(')')) {
              flushDialogue();
              addSingleElement(
                ScreenplayElementType.parenthetical,
                nextLine,
                revised: nextParsed.hasAsterisk,
              );
            } else {
              dialogueParts.add((
                text: nextLine,
                revised: nextParsed.hasAsterisk,
                colorKey: currentPageRevColorKey,
              ));
            }
            i++;
          }
          flushDialogue();
          continue;
        }
      }

      // Action paragraph: unwrap contiguous soft-wrapped lines at similar action margin
      final actionParts = <({String text, bool revised, String? colorKey})>[
        (
          text: line,
          revised: parsedLine.hasAsterisk,
          colorKey: currentPageRevColorKey,
        ),
      ];
      i++;
      while (i < rawLines.length) {
        final nextRaw = rawLines[i];
        final nextIndent = _leadingSpaces(nextRaw);
        final nextParsed = _stripLineAndDetectRevision(nextRaw);
        final nextLine = nextParsed.text;
        if (nextLine.isEmpty) break;
        final nextRawTrimmed = nextRaw.trim();
        if (_isNoiseOrHeaderLine(nextRawTrimmed)) {
          recordHeaderRevision(nextRawTrimmed);
          i++;
          continue;
        }
        if (_isNoiseOrHeaderLine(nextLine)) {
          recordHeaderRevision(nextLine);
          i++;
          continue;
        }
        final nextLower = nextLine.toLowerCase();
        if (nextLower == 'the end' ||
            nextLower == 'the end.' ||
            nextLower == 'fade in' ||
            nextLower == 'fade in:' ||
            nextLower == 'fade out' ||
            nextLower == 'fade out.' ||
            nextLower == 'fade to black' ||
            nextLower == 'fade to black.') {
          break;
        }
        if (_isSceneHeadingLine(nextLine) != null) break;
        if (_isShotOrDirectiveLine(nextLine)) break;
        if (_matchInlineColonDialogue(nextLine) != null) break;
        if (_isLikelyCharacterCue(
          nextLine,
          indent: nextIndent,
          lines: rawLines,
          index: i,
          hasIndentedLayout: margins.hasIndentedLayout,
          cueMinIndent: margins.cueMinIndent,
        )) {
          break;
        }
        if (_transitionRegex.hasMatch(nextLine)) break;
        actionParts.add((
          text: nextLine,
          revised: nextParsed.hasAsterisk,
          colorKey: currentPageRevColorKey,
        ));
        i++;
      }

      addPartElement(ScreenplayElementType.action, actionParts);
    }

    final resolvedActiveRevKey =
        detectedRevColorKey ?? (hasAnyAsterisk ? 'blue' : 'white');
    if (pendingRevColorIndices.isNotEmpty) {
      for (final idx in pendingRevColorIndices) {
        elements[idx] = elements[idx].copyWith(
          revisionColorKey: resolvedActiveRevKey,
        );
      }
    }

    return ScreenplayDocument(
      id: id,
      filePath: filePath,
      titlePage: parsedTitle.metadata,
      elements: elements.isEmpty
          ? const [
              ScreenplayElement(
                id: 'el_0',
                type: ScreenplayElementType.transition,
                text: 'FADE IN:',
              ),
            ]
          : elements,
      activeRevisionKey: resolvedActiveRevKey,
      revisionDate: detectedRevDate,
      isDirty: false,
      lastModified: lastModified,
    );
  }

  static ({
    TitlePageMetadata metadata,
    int bodyStartIndex,
    String? revisionColorKey,
    String revisionDate,
  }) _extractTitlePageAndStartIndex(
    List<String> rawLines, {
    required String fallbackTitle,
    required bool hasFormFeed,
    int? firstPageEndIndex,
  }) {
    int firstBodyIdx = -1;
    final hasBoundedPage1 = firstPageEndIndex != null && firstPageEndIndex > 0;
    final scanLimit = hasBoundedPage1
        ? (firstPageEndIndex < rawLines.length
            ? firstPageEndIndex
            : rawLines.length)
        : (rawLines.length < 90 ? rawLines.length : 90);
    for (int i = 0; i < scanLimit; i++) {
      final clean = _cleanLine(rawLines[i]);
      if (clean.isEmpty) continue;
      final lower = clean.toLowerCase();
      if (lower == 'fade in' ||
          lower == 'fade in:' ||
          _isSceneHeadingLine(clean) != null) {
        firstBodyIdx = i;
        break;
      }
    }

    if (firstBodyIdx == 0) {
      return (
        metadata: TitlePageMetadata(title: fallbackTitle),
        bodyStartIndex: 0,
        revisionColorKey: null,
        revisionDate: '',
      );
    }

    if (firstBodyIdx < 0 &&
        hasBoundedPage1 &&
        firstPageEndIndex < rawLines.length) {
      final page1Lines = <String>[];
      bool page1HasRevHeader = false;
      for (int i = 0; i < firstPageEndIndex; i++) {
        final rawTrimmed = rawLines[i].trim();
        final clean = _cleanLine(rawLines[i]);
        if (clean.isEmpty) continue;
        if (_parseRevisionHeaderInfo(rawTrimmed) != null ||
            _parseRevisionHeaderInfo(clean) != null) {
          page1HasRevHeader = true;
        }
        if (_isNoiseOrHeaderLine(rawTrimmed) || _isNoiseOrHeaderLine(clean)) {
          continue;
        }
        page1Lines.add(clean);
      }
      final hasCredit = page1Lines.any((l) => _creditLineRegex.hasMatch(l));
      final hasTitleMarker = page1HasRevHeader ||
          page1Lines.any(
            (l) => RegExp(
              r'\b(based on|copyright|draft|shooting script)\b|©',
              caseSensitive: false,
            ).hasMatch(l),
          );
      final nextPageFirst = _peekNextNonEmpty(rawLines, firstPageEndIndex);
      final page2StartsWithSlug = nextPageFirst != null &&
          (nextPageFirst.text.toLowerCase() == 'fade in' ||
              nextPageFirst.text.toLowerCase() == 'fade in:' ||
              _isSceneHeadingLine(nextPageFirst.text) != null);
      if (hasCredit || hasTitleMarker || page2StartsWithSlug) {
        firstBodyIdx = firstPageEndIndex;
      }
    }

    if (firstBodyIdx <= 0) {
      return (
        metadata: TitlePageMetadata(title: fallbackTitle),
        bodyStartIndex: 0,
        revisionColorKey: null,
        revisionDate: '',
      );
    }

    final frontLines = <String>[];
    String? revisionColorKey;
    String revisionDate = '';
    String headerDraftDate = '';
    for (int i = 0; i < firstBodyIdx; i++) {
      final rawTrimmed = rawLines[i].trim();
      final clean = _cleanLine(rawLines[i]);
      if (clean.isEmpty) continue;
      final revInfo = _parseRevisionHeaderInfo(rawTrimmed) ??
          _parseRevisionHeaderInfo(clean);
      if (revInfo != null) {
        if (revInfo.colorKey != null) {
          revisionColorKey = revInfo.colorKey;
        }
        if (revInfo.date.isNotEmpty) {
          revisionDate = revInfo.date;
        }
        if (headerDraftDate.isEmpty) {
          headerDraftDate = clean;
        }
      }
      if (_isNoiseOrHeaderLine(rawTrimmed) || _isNoiseOrHeaderLine(clean)) {
        continue;
      }
      frontLines.add(clean);
    }

    if (frontLines.isEmpty) {
      return (
        metadata: TitlePageMetadata(title: fallbackTitle),
        bodyStartIndex: firstBodyIdx,
        revisionColorKey: revisionColorKey,
        revisionDate: revisionDate,
      );
    }

    String title = '';
    String credit = 'Written by';
    String author = '';
    String source = '';
    String draftDate = '';
    String contact = '';
    String copyright = '';

    int creditIdx = -1;
    for (int i = 0; i < frontLines.length; i++) {
      if (_creditLineRegex.hasMatch(frontLines[i])) {
        creditIdx = i;
        credit = frontLines[i];
        break;
      }
    }

    if (creditIdx < 0 && !hasFormFeed) {
      return (
        metadata: TitlePageMetadata(title: fallbackTitle),
        bodyStartIndex: 0,
        revisionColorKey: null,
        revisionDate: '',
      );
    }

    if (creditIdx >= 0) {
      if (creditIdx > 0) {
        // Take title lines above credit (skipping revision banners)
        final titleCandidates = frontLines
            .sublist(0, creditIdx)
            .where((l) => !RegExp(r'\b(rev\.?|draft|shooting script)\b', caseSensitive: false).hasMatch(l))
            .toList();
        if (titleCandidates.isNotEmpty) {
          title = titleCandidates.join(' ');
        }
      }
      if (creditIdx + 1 < frontLines.length) {
        author = frontLines[creditIdx + 1];
      }
    } else if (frontLines.isNotEmpty) {
      title = frontLines.first;
    }

    for (final rawFrontLine in frontLines) {
      final cells = rawFrontLine
          .split(RegExp(r'\s{4,}|\t+'))
          .map((c) => c.trim())
          .where((c) => c.isNotEmpty)
          .toList();
      final isTwoColumn = cells.length >= 2;
      for (int cellIdx = 0; cellIdx < cells.length; cellIdx++) {
        final line = cells[cellIdx];
        final isCopyright = line.contains('©') ||
            RegExp(r'\bcopyright\b', caseSensitive: false).hasMatch(line);
        if (copyright.isEmpty && isCopyright) {
          copyright = line;
        } else if (source.isEmpty &&
            RegExp(r'^(?:based\s+on|adapted\s+from)\b', caseSensitive: false)
                .hasMatch(line) &&
            line != title &&
            line != author) {
          source = line;
        } else if (draftDate.isEmpty &&
            RegExp(
              r'\b(draft|rev\.?|revised|\d{1,2}/\d{1,2}/\d{2,4}|\b20\d{2}\b)\b',
              caseSensitive: false,
            ).hasMatch(line) &&
            line != title &&
            line != author) {
          draftDate = line
              .replaceFirst(
                RegExp(r'^draft\s*:\s*', caseSensitive: false),
                '',
              )
              .trim();
        } else if (isTwoColumn &&
            cellIdx == cells.length - 1 &&
            line != title &&
            line != author) {
          contact = contact.isEmpty ? line : '$contact\n$line';
        }

        if (!isCopyright && line != title && line != author) {
          final revBannerMatch = _revBannerRegex.firstMatch(line);
          if (revBannerMatch != null) {
            final matchedKey =
                _revisionColorKeyFromPhrase(revBannerMatch.group(1)!);
            if (matchedKey != null) {
              revisionColorKey = matchedKey;
            }
            final dateMatch =
                RegExp(r'\(([^()]*\d[^()]*)\)').firstMatch(line) ??
                    RegExp(r'\b(\d{1,2}/\d{1,2}/\d{2,4})\b').firstMatch(line);
            final matchedDate = dateMatch?.group(1)?.trim() ?? '';
            if (matchedDate.isNotEmpty) {
              revisionDate = matchedDate;
            }
          }
        }
      }
    }

    if (draftDate.isEmpty && headerDraftDate.isNotEmpty) {
      draftDate = headerDraftDate;
    }

    return (
      metadata: TitlePageMetadata(
        title: title.isNotEmpty ? title : fallbackTitle,
        credit: credit,
        author: author,
        source: source,
        draftDate: draftDate,
        contact: contact,
        copyright: copyright,
      ),
      bodyStartIndex: firstBodyIdx,
      revisionColorKey: revisionColorKey,
      revisionDate: revisionDate,
    );
  }

  static ({String? colorKey, String date})? _parseRevisionHeaderInfo(String line) {
    final m1 = _revHeaderWithPageRegex.firstMatch(line);
    if (m1 != null) {
      final colorKey = _revisionColorKeyFromPhrase(m1.group(1) ?? '');
      final date = (m1.group(2) ?? m1.group(3) ?? '').trim();
      return (colorKey: colorKey, date: date);
    }
    final m2 = _revDateParenHeaderRegex.firstMatch(line);
    if (m2 != null) {
      final date = (m2.group(1) ?? '').trim();
      final colorKey = _extractRevisionColorKeyFromParen(m2.group(2) ?? '');
      return (colorKey: colorKey, date: date);
    }
    final m3 = _revPrefixDateParenHeaderRegex.firstMatch(line);
    if (m3 != null) {
      final date = (m3.group(1) ?? m3.group(3) ?? '').trim();
      final inner = (m3.group(2) ?? m3.group(4) ?? '').trim();
      final colorKey = _extractRevisionColorKeyFromParen(inner);
      return (colorKey: colorKey, date: date);
    }
    return null;
  }

  static String? _extractRevisionColorKeyFromParen(String inner) {
    final m = _parenRevColorRegex.firstMatch(inner.trim());
    if (m == null) return null;
    var token = m.group(1)!.trim().toLowerCase();
    String prefix = '';
    final prefixMatch =
        RegExp(r'^((?:2nd|second|double)[\s\-]+)').firstMatch(token);
    if (prefixMatch != null) {
      prefix = '2nd ';
      token = token.substring(prefixMatch.end);
    }
    final compactColor = token.replaceAll(RegExp(r'\s+'), '');
    return _revisionColorKeyFromPhrase('$prefix$compactColor');
  }

  static String? _revisionColorKeyFromPhrase(String phrase) {
    var cleaned = phrase
        .replaceAll(
          RegExp(
            r'\b(?:rev\.|rev\b|revision\b|revised\b|draft\b)',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'[.,;:]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
    if (cleaned.isEmpty || cleaned == 'white') return null;

    bool isSecond = false;
    final secondPrefix = RegExp(r'^(?:2nd|second|double)[\s\-]+');
    if (secondPrefix.hasMatch(cleaned)) {
      isSecond = true;
      cleaned = cleaned.replaceFirst(secondPrefix, '').trim();
    }

    if (isSecond) {
      return switch (cleaned) {
        'blue' => WgaRevisionColor.secondBlue.name,
        'pink' => WgaRevisionColor.secondPink.name,
        'yellow' => WgaRevisionColor.secondYellow.name,
        'green' => WgaRevisionColor.secondGreen.name,
        'goldenrod' => WgaRevisionColor.secondGoldenrod.name,
        _ => null,
      };
    }

    for (final c in WgaRevisionColor.values) {
      if (c != WgaRevisionColor.white && c.name.toLowerCase() == cleaned) {
        return c.name;
      }
    }
    return null;
  }

  static Set<int> _mapPartRevisionsToWrappedLines({
    required ScreenplayElementType type,
    required String joinedText,
    required List<({String text, bool revised, String? colorKey})> parts,
  }) {
    final revisedParts = parts.where((p) => p.revised).toList();
    if (revisedParts.isEmpty) return const <int>{};

    final maxChars = WgaPaginator.maxCharsForType(
      type,
      compactColumn: false,
      text: joinedText,
    );
    final wrapped = WgaPaginator.wrapText(joinedText, maxChars);
    if (wrapped.isEmpty) return const <int>{0};
    if (revisedParts.length == parts.length) {
      return {for (int i = 0; i < wrapped.length; i++) i};
    }

    final revisedSpans = <(int, int)>[];
    final buf = StringBuffer();
    for (final part in parts) {
      final trimmed = part.text.trim();
      if (trimmed.isEmpty) continue;
      int start;
      if (buf.isEmpty) {
        start = 0;
        buf.write(trimmed);
      } else {
        final prev = buf.toString();
        if (prev.endsWith('-') && !prev.endsWith('--')) {
          start = prev.length;
          buf.write(trimmed);
        } else {
          start = prev.length + 1;
          buf.write(' $trimmed');
        }
      }
      final end = start + trimmed.length;
      if (part.revised) {
        revisedSpans.add((start, end));
      }
    }

    final result = <int>{};
    int cursor = 0;
    for (int li = 0; li < wrapped.length; li++) {
      final needle = wrapped[li].trim();
      if (needle.isEmpty) continue;
      final idx = joinedText.indexOf(needle, cursor);
      if (idx < 0) {
        return {for (int i = 0; i < wrapped.length; i++) i};
      }
      final lineStart = idx;
      final lineEnd = idx + needle.length;
      cursor = lineEnd;
      for (final (spanStart, spanEnd) in revisedSpans) {
        if (lineStart < spanEnd && lineEnd > spanStart) {
          result.add(li);
          break;
        }
      }
    }
    return result.isNotEmpty
        ? result
        : {for (int i = 0; i < wrapped.length; i++) i};
  }

  static ({String text, String? sceneNumber})? _isSceneHeadingLine(String line) {
    final omittedMatch = _omittedSceneRegex.firstMatch(line);
    if (omittedMatch != null) {
      final num = omittedMatch.group(1)!.toUpperCase();
      return (text: 'OMITTED', sceneNumber: num);
    }

    String? sceneNum;
    String candidate = line;

    final numMatch = _numberedSceneRegex.firstMatch(line);
    if (numMatch != null) {
      sceneNum = numMatch.group(1)!.toUpperCase();
      candidate = '${numMatch.group(2)!} ${numMatch.group(3)!}';
      // Strip matching trailing scene number (e.g. "INT. ROOM - NIGHT 3" -> "INT. ROOM - NIGHT")
      final trailingNumRegex = RegExp(
        r'\s+' + RegExp.escape(sceneNum) + r'\.?$',
        caseSensitive: false,
      );
      candidate = candidate.replaceFirst(trailingNumRegex, '').trim();
    }

    final sceneMatch = _sceneStartRegex.firstMatch(candidate);
    if (sceneMatch == null) return null;

    final rawPrefix = sceneMatch.group(1)!.toUpperCase();
    final prefix = rawPrefix.endsWith('.') ? rawPrefix : '$rawPrefix.';
    var rest = sceneMatch
        .group(2)!
        .trim()
        .replaceFirst(RegExp(r'^[-–—]+\s*'), '')
        .trim()
        .toUpperCase();
    if (rest.isEmpty) return null;

    if (!rest.contains(' - ')) {
      final todMatch = _timeOfDaySuffixRegex.firstMatch(rest);
      if (todMatch != null) {
        final location =
            todMatch.group(1)!.replaceFirst(RegExp(r'[\s\-–—]+$'), '').trim();
        final timeOfDay = todMatch.group(2)!.trim();
        if (location.isNotEmpty) {
          rest = '$location - $timeOfDay';
        }
      }
    }

    return (text: '$prefix $rest', sceneNumber: sceneNum);
  }

  static int _leadingSpaces(String rawLine) {
    int count = 0;
    for (int i = 0; i < rawLine.length; i++) {
      final ch = rawLine.codeUnitAt(i);
      if (ch == 32) {
        count++;
      } else if (ch == 9) {
        count += 4;
      } else {
        break;
      }
    }
    return count;
  }

  static ({String text, bool hasAsterisk}) _stripLineAndDetectRevision(
    String rawLine,
  ) {
    var s = rawLine.trim();
    if (s.isEmpty) return (text: '', hasAsterisk: false);
    bool hasAsterisk = false;
    // Strip right-margin shooting-script scene numbers (e.g. "        158." or "      159 *")
    final sceneNumMatch = _trailingSceneNumAndStarRegex.firstMatch(s);
    if (sceneNumMatch != null) {
      if ((sceneNumMatch.group(1) ?? '').isNotEmpty) {
        hasAsterisk = true;
      }
      s = s.substring(0, sceneNumMatch.start).trim();
    }
    // Strip trailing shooting-script revision asterisks ("   *")
    if (_trailingStarRegex.hasMatch(s)) {
      hasAsterisk = true;
      s = s.replaceFirst(_trailingStarRegex, '').trim();
    }
    return (text: s, hasAsterisk: hasAsterisk);
  }

  static String _cleanLine(String rawLine) =>
      _stripLineAndDetectRevision(rawLine).text;

  static bool _isEndOrTransitionLine(String line) {
    final lower = line.toLowerCase();
    if (lower == 'the end' ||
        lower == 'the end.' ||
        lower == 'fade in' ||
        lower == 'fade in:' ||
        lower == 'fade out' ||
        lower == 'fade out.' ||
        lower == 'fade to black' ||
        lower == 'fade to black.') {
      return true;
    }
    return _transitionRegex.hasMatch(line);
  }

  static bool _isShotOrDirectiveLine(String line) =>
      _shotOrDirectivePrefixRegex.hasMatch(line.trimLeft());

  static RegExpMatch? _matchInlineColonDialogue(String line) {
    if (_isShotOrDirectiveLine(line)) return null;
    final match = _colonDialogueRegex.firstMatch(line);
    if (match == null) return null;
    final speaker = match.group(1)!.trim();
    final speech = match.group(2)!.trim();
    final hasLower = RegExp(r'[a-z]');
    if (!hasLower.hasMatch(speaker) &&
        !hasLower.hasMatch(speech) &&
        !speech.startsWith('(') &&
        !RegExp(r'[.!?]$').hasMatch(speech)) {
      return null;
    }
    return match;
  }

  static ({
    int baseIndent,
    bool hasIndentedLayout,
    int dialogueMinIndent,
    int cueMinIndent,
  }) _detectLayoutMargins(
    List<String> lines,
    int startIndex,
  ) {
    final proseCounts = <int, int>{};
    int total = 0;

    for (int i = startIndex; i < lines.length; i++) {
      final raw = lines[i];
      final clean = _cleanLine(raw);
      if (clean.length < 2) continue;
      if (!RegExp(r'[a-z]').hasMatch(clean)) continue;
      if (_isNoiseOrHeaderLine(clean) || _looksLikeOcrGarbage(clean)) continue;
      if (_isSceneHeadingLine(clean) != null) continue;
      if (_isShotOrDirectiveLine(clean)) continue;
      if (clean.startsWith('(') && clean.endsWith(')')) continue;
      final lower = clean.toLowerCase();
      if (lower == 'fade in' ||
          lower == 'fade in:' ||
          lower == 'fade out' ||
          lower == 'fade out:' ||
          lower == 'fade out.' ||
          lower == 'fade to black' ||
          lower == 'fade to black.') {
        continue;
      }
      if (clean.endsWith(':') &&
          RegExp(r'^[A-Za-z ]{2,24}\s+to:$', caseSensitive: false)
              .hasMatch(clean)) {
        continue;
      }

      final indent = _leadingSpaces(raw);
      proseCounts[indent] = (proseCounts[indent] ?? 0) + 1;
      total++;
    }

    if (total == 0) {
      return (
        baseIndent: 0,
        hasIndentedLayout: false,
        dialogueMinIndent: 16,
        cueMinIndent: 22,
      );
    }

    // Smallest indent holding >= 5% of prose lines avoids stray col-0 artifacts
    // pulling the baseline left while still counting short beats in small excerpts.
    final minCount = (total * 0.05).ceil();
    final sortedIndents = proseCounts.keys.toList()..sort();
    int baseIndent = sortedIndents.first;
    for (final ind in sortedIndents) {
      if ((proseCounts[ind] ?? 0) >= minCount) {
        baseIndent = ind;
        break;
      }
    }

    int shiftedCount = 0;
    for (final entry in proseCounts.entries) {
      if (entry.key >= baseIndent + 8 && entry.key <= baseIndent + 32) {
        shiftedCount += entry.value;
      }
    }
    final hasIndentedLayout = shiftedCount >= (total * 0.03).ceil();

    return (
      baseIndent: baseIndent,
      hasIndentedLayout: hasIndentedLayout,
      dialogueMinIndent: hasIndentedLayout ? baseIndent + 8 : 16,
      cueMinIndent: hasIndentedLayout ? baseIndent + 18 : 22,
    );
  }

  static final RegExp _watermarkKeywordRegex = RegExp(
    r'\b(?:watermark|confidential|do\s+not\s+(?:distribute|copy|share|circulate)|not\s+for\s+distribution|property\s+of|unauthorized|proprietary|draft\s+copy|script\s+copy|evaluation\s+copy|internal\s+use\s+only|sample\s+only|all\s+rights\s+reserved)\b|©|\b[\w.+-]+@[\w.-]+\.\w{2,}\b',
    caseSensitive: false,
  );

  static String _stripRepeatedWatermarkLines(String rawText) {
    if (!rawText.contains('\f')) return rawText;
    final pages = rawText
        .split('\f')
        .where((pg) => pg.trim().isNotEmpty)
        .toList();
    if (pages.length < 4) return rawText;

    final pageCounts = <String, int>{};
    for (final page in pages) {
      final seen = <String>{};
      for (final rawLine in page.replaceAll('\r\n', '\n').split('\n')) {
        final norm = rawLine.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();
        if (norm.length < 4 || norm.length > 140) continue;
        seen.add(norm);
      }
      for (final line in seen) {
        pageCounts[line] = (pageCounts[line] ?? 0) + 1;
      }
    }

    final dropLines = <String>{};
    final total = pages.length;
    for (final entry in pageCounts.entries) {
      final line = entry.key;
      final count = entry.value;
      if (count < 3) continue;
      if (_sceneStartRegex.hasMatch(line) ||
          _numberedSceneRegex.hasMatch(line) ||
          _transitionRegex.hasMatch(line)) {
        continue;
      }
      final ratio = count / total;
      final hasKw = _watermarkKeywordRegex.hasMatch(line);
      final looksLikeRunningStamp = total >= 6 &&
          ratio >= 0.80 &&
          (line.length >= 22 ||
              RegExp(r'[\d/\-]').hasMatch(line));
      if ((hasKw && ratio >= 0.45) || looksLikeRunningStamp) {
        dropLines.add(line);
      }
    }

    if (dropLines.isEmpty) return rawText;

    final kept = <String>[];
    for (final rawLine in rawText.replaceAll('\r\n', '\n').split('\n')) {
      final norm = rawLine.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();
      if (dropLines.contains(norm)) continue;
      kept.add(rawLine);
    }
    return kept.join('\n');
  }

  static bool _isNoiseOrHeaderLine(String line) {
    final upper = line.toUpperCase().replaceAll('’', "'");
    if (upper == '(MORE)' ||
        upper == 'MORE' ||
        upper == "(CONT'D)" ||
        upper == '(CONTINUED)' ||
        upper == 'CONTINUED:' ||
        upper == 'CONTINUED') {
      return true;
    }
    if (_pageNumberOnlyRegex.hasMatch(line)) return true;
    if (_runningHeaderRegex.hasMatch(line)) return true;
    if (_revHeaderWithPageRegex.hasMatch(line)) return true;
    if (_revDateParenHeaderRegex.hasMatch(line)) return true;
    if (_revPrefixDateParenHeaderRegex.hasMatch(line)) return true;
    if (_pageXOfYFooterRegex.hasMatch(line)) return true;
    return false;
  }

  static bool _looksLikeOcrGarbage(String line) {
    if (line.length <= 2) return true;
    if (RegExp(r'^[^A-Za-z0-9]+$').hasMatch(line)) return true;
    final upper = line.toUpperCase().replaceAll('’', "'");
    if (line.startsWith('&') && upper.contains("(CONT'D)")) {
      return true;
    }
    return false;
  }

  static bool _looksLikeAllCapsCue(String line) {
    if (line.length > 48) return false;
    if (line.contains(':')) return false;
    if (!RegExp(r'[A-Z]').hasMatch(line)) return false;
    if (RegExp(r'[a-z]').hasMatch(line)) return false;
    if (line.endsWith('.') || line.endsWith('!') || line.endsWith('?')) {
      return false;
    }
    return true;
  }

  static bool _isLikelyCharacterCue(
    String line, {
    required int indent,
    required List<String> lines,
    required int index,
    required bool hasIndentedLayout,
    required int cueMinIndent,
  }) {
    if (!_looksLikeAllCapsCue(line)) return false;
    if (_isShotOrDirectiveLine(line)) return false;
    if (line.startsWith('(') && line.endsWith(')')) return false;
    // Use relative margin offsets on indented PDF layouts so col-0/col-10 scripts
    // (cue at 20) and col-10/col-22 scripts (cue at 36) both parse cleanly.
    if (hasIndentedLayout) {
      if (indent < cueMinIndent) return false;
    } else {
      if (indent > 0 && indent < cueMinIndent) return false;
      if (indent == 0 && line.length > 36) return false;
    }

    final next = _peekNextNonEmpty(lines, index + 1);
    if (next == null) return false;
    if (_isNoiseOrHeaderLine(next.text)) return false;
    if (_isSceneHeadingLine(next.text) != null) return false;
    if (_looksLikeAllCapsCue(next.text) && !next.text.startsWith('(')) {
      return false;
    }
    return true;
  }

  static ({String text, int indent})? _peekNextNonEmpty(
    List<String> lines,
    int startIndex,
  ) {
    for (int j = startIndex; j < lines.length && j < startIndex + 4; j++) {
      final clean = _cleanLine(lines[j]);
      if (clean.isEmpty) continue;
      if (_isNoiseOrHeaderLine(lines[j].trim()) || _isNoiseOrHeaderLine(clean)) {
        continue;
      }
      return (text: clean, indent: _leadingSpaces(lines[j]));
    }
    return null;
  }

  static String _normalizeCharacterCue(String raw) {
    var cue = raw.trim().toUpperCase();
    // Strip redundant (CONT'D) since EighthPage computes continuations dynamically
    cue = cue.replaceFirst(RegExp(r"\s*\(CONT['’]?D\)\s*$"), '').trim();
    return cue;
  }

  static String _joinWrappedLines(List<String> parts) {
    final buf = StringBuffer();
    for (final part in parts) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      if (buf.isEmpty) {
        buf.write(trimmed);
      } else {
        final prev = buf.toString();
        if (prev.endsWith('-') && !prev.endsWith('--')) {
          buf.write(trimmed);
        } else {
          buf.write(' $trimmed');
        }
      }
    }
    return buf.toString();
  }

  static String exportPlainText(ScreenplayDocument doc) {
    final buf = StringBuffer();
    if (doc.titlePage.title.trim().isNotEmpty) {
      buf.writeln(doc.titlePage.title.trim().toUpperCase());
      if (doc.titlePage.author.trim().isNotEmpty) {
        buf.writeln('${doc.titlePage.credit} ${doc.titlePage.author.trim()}');
      }
      buf.writeln();
    }
    for (final el in doc.elements) {
      buf.writeln(el.text);
      if (el.type != ScreenplayElementType.character &&
          el.type != ScreenplayElementType.parenthetical) {
        buf.writeln();
      }
    }
    return '${buf.toString().trimRight()}\n';
  }
}
