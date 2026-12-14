import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';
import '../models/title_page_metadata.dart';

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
    r'^(.+?)\s+(DAY|NIGHT|DAWN|DUSK|CONTINUOUS|LATER|MORNING|EVENING|MOMENTS LATER|SAME TIME)$',
    caseSensitive: false,
  );

  static final RegExp _colonDialogueRegex = RegExp(
    r'^([A-Za-z][A-Za-z0-9 .\-\x27\(\)]{0,34}):\s+(.+)$',
  );

  static final RegExp _leadingParenRegex = RegExp(
    r'^\(([^)]+)\)\s*(.*)$',
  );

  static final RegExp _pageNumberOnlyRegex = RegExp(
    r'^(?:p\.?\s*)?[A-Z]?\d+[A-Z]?\.?$',
    caseSensitive: false,
  );

  static final RegExp _runningHeaderRegex = RegExp(
    r'^(?:.+\s+(?:Rev\.?|Revision|Revised|Draft)\s+[\d/.\-A-Za-z]+\s+[A-Z]?\d+[A-Z]?\.?|\d{1,2}/\d{1,2}/\d{2,4}\s*\([^)]+\)\s*[\dA-Za-z.\s]+)$',
    caseSensitive: false,
  );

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
    final hasFormFeed = rawText.contains('\f');
    final normalized = rawText
        .replaceAll('\f', '\n')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final rawLines = normalized.split('\n');

    final parsedTitle = _extractTitlePageAndStartIndex(
      rawLines,
      fallbackTitle: (fallbackTitle ?? '').trim(),
      hasFormFeed: hasFormFeed,
    );

    final elements = <ScreenplayElement>[];
    int counter = 0;
    String nextId() => 'el_${counter++}';

    bool seenTheEnd = false;
    int elementsAfterEnd = 0;

    int i = parsedTitle.bodyStartIndex;
    while (i < rawLines.length) {
      final rawLine = rawLines[i];
      final indent = _leadingSpaces(rawLine);
      final line = _cleanLine(rawLine);
      if (line.isEmpty) {
        i++;
        continue;
      }

      if (_isNoiseOrHeaderLine(line)) {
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
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.centered,
            text: 'THE END',
          ),
        );
        if (elements.length >= 8) {
          seenTheEnd = true;
        }
        i++;
        continue;
      }

      // Transitions
      if (lower == 'fade in' || lower == 'fade in:') {
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.transition,
            text: 'FADE IN:',
          ),
        );
        i++;
        continue;
      }
      if (lower == 'fade out' || lower == 'fade out.') {
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.transition,
            text: 'FADE OUT.',
          ),
        );
        i++;
        continue;
      }
      if (lower == 'fade to black' || lower == 'fade to black.') {
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.transition,
            text: 'FADE TO BLACK.',
          ),
        );
        i++;
        continue;
      }
      if (RegExp(r'^[A-Z][A-Z ]{1,24}\s+TO:$').hasMatch(line) ||
          (indent >= 38 &&
              RegExp(r'^[A-Za-z ]{2,24}\s+to:?$', caseSensitive: false)
                  .hasMatch(line))) {
        final clean = line.endsWith(':') ? line : '$line:';
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.transition,
            text: clean.toUpperCase(),
          ),
        );
        i++;
        continue;
      }

      // Scene Headings (numbered shooting-script headings & standard headings)
      final sceneInfo = _isSceneHeadingLine(line);
      if (sceneInfo != null) {
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.sceneHeading,
            text: sceneInfo.text,
            sceneNumber: sceneInfo.sceneNumber,
          ),
        );
        i++;
        continue;
      }

      // Inline "CHARACTER: (parenthetical) Dialogue" lines
      final colonMatch = _colonDialogueRegex.firstMatch(line);
      if (colonMatch != null) {
        final speaker = _normalizeCharacterCue(colonMatch.group(1)!);
        final speech = colonMatch.group(2)!.trim();
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.character,
            text: speaker,
          ),
        );
        final parenMatch = _leadingParenRegex.firstMatch(speech);
        if (parenMatch != null) {
          elements.add(
            ScreenplayElement(
              id: nextId(),
              type: ScreenplayElementType.parenthetical,
              text: '(${parenMatch.group(1)!.trim()})',
            ),
          );
          final remainder = parenMatch.group(2)!.trim();
          if (remainder.isNotEmpty) {
            elements.add(
              ScreenplayElement(
                id: nextId(),
                type: ScreenplayElementType.dialogue,
                text: remainder,
              ),
            );
          }
        } else {
          elements.add(
            ScreenplayElement(
              id: nextId(),
              type: ScreenplayElementType.dialogue,
              text: speech,
            ),
          );
        }
        i++;
        continue;
      }

      // Standalone ALL-CAPS Character Cue followed by dialogue / parenthetical
      if (_isLikelyCharacterCue(line, indent: indent, lines: rawLines, index: i)) {
        final speaker = _normalizeCharacterCue(line);
        if (speaker.isNotEmpty) {
          elements.add(
            ScreenplayElement(
              id: nextId(),
              type: ScreenplayElementType.character,
              text: speaker,
            ),
          );
          i++;
          final dialogueParts = <String>[];
          void flushDialogue() {
            if (dialogueParts.isEmpty) return;
            elements.add(
              ScreenplayElement(
                id: nextId(),
                type: ScreenplayElementType.dialogue,
                text: _joinWrappedLines(dialogueParts),
              ),
            );
            dialogueParts.clear();
          }

          while (i < rawLines.length) {
            final nextRaw = rawLines[i];
            final nextIndent = _leadingSpaces(nextRaw);
            final nextLine = _cleanLine(nextRaw);
            if (nextLine.isEmpty) {
              // In pdftotext -layout, a blank line between parenthetical and dialogue or between
              // two dialogue lines of the same indented block can occur across page breaks.
              final peek = _peekNextNonEmpty(rawLines, i + 1);
              if (peek != null &&
                  !_isNoiseOrHeaderLine(peek.text) &&
                  _isSceneHeadingLine(peek.text) == null &&
                  !_looksLikeAllCapsCue(peek.text) &&
                  peek.indent >= 16) {
                flushDialogue();
                i++;
                continue;
              }
              break;
            }
            if (_isNoiseOrHeaderLine(nextLine)) {
              i++;
              continue;
            }
            if (_isSceneHeadingLine(nextLine) != null) {
              break;
            }
            if (_looksLikeAllCapsCue(nextLine) && nextIndent >= 24) {
              break;
            }
            if (nextLine.startsWith('(') && nextLine.endsWith(')')) {
              flushDialogue();
              elements.add(
                ScreenplayElement(
                  id: nextId(),
                  type: ScreenplayElementType.parenthetical,
                  text: nextLine,
                ),
              );
            } else {
              dialogueParts.add(nextLine);
            }
            i++;
          }
          flushDialogue();
          continue;
        }
      }

      // Action paragraph: unwrap contiguous soft-wrapped lines at similar action margin
      final actionParts = <String>[line];
      i++;
      while (i < rawLines.length) {
        final nextRaw = rawLines[i];
        final nextIndent = _leadingSpaces(nextRaw);
        final nextLine = _cleanLine(nextRaw);
        if (nextLine.isEmpty) break;
        if (_isNoiseOrHeaderLine(nextLine)) {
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
        if (_colonDialogueRegex.hasMatch(nextLine)) break;
        if (_isLikelyCharacterCue(
          nextLine,
          indent: nextIndent,
          lines: rawLines,
          index: i,
        )) {
          break;
        }
        if (RegExp(r'^[A-Z][A-Z ]{1,24}\s+TO:$').hasMatch(nextLine)) break;
        actionParts.add(nextLine);
        i++;
      }

      elements.add(
        ScreenplayElement(
          id: nextId(),
          type: ScreenplayElementType.action,
          text: _joinWrappedLines(actionParts),
        ),
      );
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
      isDirty: true,
      lastModified: lastModified,
    );
  }

  static ({TitlePageMetadata metadata, int bodyStartIndex})
      _extractTitlePageAndStartIndex(
    List<String> rawLines, {
    required String fallbackTitle,
    required bool hasFormFeed,
  }) {
    int firstBodyIdx = -1;
    final scanLimit = rawLines.length < 90 ? rawLines.length : 90;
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

    if (firstBodyIdx <= 0) {
      return (
        metadata: TitlePageMetadata(title: fallbackTitle),
        bodyStartIndex: 0,
      );
    }

    final frontLines = <String>[];
    for (int i = 0; i < firstBodyIdx; i++) {
      final clean = _cleanLine(rawLines[i]);
      if (clean.isEmpty || _isNoiseOrHeaderLine(clean)) continue;
      frontLines.add(clean);
    }

    if (frontLines.isEmpty) {
      return (
        metadata: TitlePageMetadata(title: fallbackTitle),
        bodyStartIndex: firstBodyIdx,
      );
    }

    String title = '';
    String credit = 'Written by';
    String author = '';
    String draftDate = '';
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

    for (final line in frontLines) {
      if (copyright.isEmpty &&
          (line.contains('©') ||
              RegExp(r'\bcopyright\b', caseSensitive: false).hasMatch(line))) {
        copyright = line;
      } else if (draftDate.isEmpty &&
          RegExp(r'\b(draft|rev\.?|revised|\d{1,2}/\d{1,2}/\d{2,4}|\b20\d{2}\b)\b',
                  caseSensitive: false)
              .hasMatch(line) &&
          line != title &&
          line != author) {
        draftDate = line;
      }
    }

    return (
      metadata: TitlePageMetadata(
        title: title.isNotEmpty ? title : fallbackTitle,
        credit: credit,
        author: author,
        draftDate: draftDate,
        copyright: copyright,
      ),
      bodyStartIndex: firstBodyIdx,
    );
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
    var rest = sceneMatch.group(2)!.trim().toUpperCase();
    if (rest.isEmpty) return null;

    if (!rest.contains(' - ')) {
      final todMatch = _timeOfDaySuffixRegex.firstMatch(rest);
      if (todMatch != null) {
        rest = '${todMatch.group(1)!.trim()} - ${todMatch.group(2)!.trim()}';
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

  static String _cleanLine(String rawLine) {
    var s = rawLine.trim();
    if (s.isEmpty) return '';
    // Strip right-margin shooting-script scene numbers (e.g. "        158." or "      159 *")
    s = s
        .replaceFirst(
          RegExp(r'\s{4,}[A-Z]?\d+(?:[\.\-]?[A-Z0-9]+)?\.?\s*\**$'),
          '',
        )
        .trim();
    // Strip trailing shooting-script revision asterisks ("   *")
    s = s.replaceFirst(RegExp(r'\s+\*+$'), '').trim();
    return s;
  }

  static bool _isNoiseOrHeaderLine(String line) {
    final upper = line.toUpperCase();
    if (upper == '(MORE)' ||
        upper == 'MORE' ||
        upper == '(CONT\'D)' ||
        upper == '(CONTINUED)' ||
        upper == 'CONTINUED:' ||
        upper == 'CONTINUED') {
      return true;
    }
    if (_pageNumberOnlyRegex.hasMatch(line)) return true;
    if (_runningHeaderRegex.hasMatch(line)) return true;
    return false;
  }

  static bool _looksLikeOcrGarbage(String line) {
    if (line.length <= 2) return true;
    if (RegExp(r'^[^A-Za-z0-9]+$').hasMatch(line)) return true;
    if (line.startsWith('&') && line.toUpperCase().contains('(CONT\'D)')) {
      return true;
    }
    return false;
  }

  static bool _looksLikeAllCapsCue(String line) {
    if (line.length > 48) return false;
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
  }) {
    if (!_looksLikeAllCapsCue(line)) return false;
    if (line.startsWith('(') && line.endsWith(')')) return false;
    // In layout-extracted PDFs, character cues sit well right of the 1.5" action margin (indent >= 22)
    // In plain unindented text files (indent == 0), allow <= 36 chars followed by dialogue
    if (indent > 0 && indent < 22) return false;
    if (indent == 0 && line.length > 36) return false;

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
      if (_isNoiseOrHeaderLine(clean)) continue;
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
