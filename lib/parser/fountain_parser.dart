import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';
import '../models/title_page_metadata.dart';

class FountainParseResult {
  const FountainParseResult({
    required this.titlePage,
    required this.elements,
  });

  final TitlePageMetadata titlePage;
  final List<ScreenplayElement> elements;
}

class FountainParser {
  static final RegExp _pageBreakRegex = RegExp(r'^={3,}$');
  static final RegExp _upperAsciiRegex = RegExp(r'[A-Z]');
  static final RegExp _lowerAsciiRegex = RegExp(r'[a-z]');
  static final RegExp _titleKeyRegex = RegExp(
    r'^(Title|Credit|Author|Authors|Source|Draft date|Date|Contact|Copyright|Notes)\s*:\s*(.*)$',
    caseSensitive: false,
  );

  static final RegExp _scenePrefixRegex = RegExp(
    r'^(INT\.\/EXT\.|INT\/EXT\.|I\/E\.|INT\.|EXT\.|EST\.|INT\s|EXT\s|EST\s|I\/E\s)',
    caseSensitive: false,
  );

  static final RegExp _sceneNumberRegex = RegExp(r'\s+#([^#]+)#\s*$');

  static ScreenplayDocument parseDocument({
    required String id,
    required String rawText,
    String? filePath,
    DateTime? lastModified,
  }) {
    final parsed = parse(rawText);
    return ScreenplayDocument(
      id: id,
      filePath: filePath,
      titlePage: parsed.titlePage,
      elements: parsed.elements,
      isDirty: false,
      lastModified: lastModified,
    );
  }

  static FountainParseResult parse(String rawText) {
    final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final allLines = normalized.split('\n');

    final frontmatter = _extractTitlePage(allLines);
    final bodyLines = allLines.sublist(frontmatter.bodyStartIndex);
    final elements = _parseBody(bodyLines);

    return FountainParseResult(
      titlePage: frontmatter.metadata,
      elements: elements,
    );
  }

  static _FrontmatterExtraction _extractTitlePage(List<String> lines) {
    int idx = 0;
    while (idx < lines.length && lines[idx].trim().isEmpty) {
      idx++;
    }
    if (idx >= lines.length || !_titleKeyRegex.hasMatch(lines[idx])) {
      return _FrontmatterExtraction(
        metadata: const TitlePageMetadata(),
        bodyStartIndex: idx,
      );
    }

    final fields = <String, List<String>>{};
    String? currentKey;

    while (idx < lines.length) {
      final line = lines[idx];
      if (line.trim().isEmpty) {
        idx++;
        break;
      }
      final match = _titleKeyRegex.firstMatch(line);
      if (match != null) {
        currentKey = _canonicalKey(match.group(1)!);
        final inlineVal = match.group(2)!.trim();
        fields.putIfAbsent(currentKey, () => <String>[]);
        if (inlineVal.isNotEmpty) {
          fields[currentKey]!.add(inlineVal);
        }
        idx++;
      } else if (currentKey != null &&
          (line.startsWith('   ') || line.startsWith('\t'))) {
        fields[currentKey]!.add(line.trim());
        idx++;
      } else {
        break;
      }
    }

    String joinField(String key) => (fields[key] ?? const []).join('\n').trim();

    final metadata = TitlePageMetadata(
      title: joinField('title'),
      credit: joinField('credit').isEmpty ? 'Written by' : joinField('credit'),
      author: joinField('author'),
      source: joinField('source'),
      draftDate: joinField('draftDate'),
      contact: joinField('contact'),
      copyright: joinField('copyright'),
      notes: joinField('notes'),
    );

    return _FrontmatterExtraction(
      metadata: metadata,
      bodyStartIndex: idx,
    );
  }

  static String _canonicalKey(String rawKey) {
    switch (rawKey.trim().toLowerCase()) {
      case 'title':
        return 'title';
      case 'credit':
        return 'credit';
      case 'author':
      case 'authors':
        return 'author';
      case 'source':
        return 'source';
      case 'draft date':
      case 'date':
        return 'draftDate';
      case 'contact':
        return 'contact';
      case 'copyright':
        return 'copyright';
      case 'notes':
        return 'notes';
      default:
        return rawKey.trim().toLowerCase();
    }
  }

  static List<ScreenplayElement> _parseBody(List<String> lines) {
    final elements = <ScreenplayElement>[];
    int counter = 0;
    String nextId() => 'el_${counter++}';

    bool prevBlank = true;
    bool inDialogueBlock = false;
    final actionBuffer = <String>[];

    void flushAction() {
      if (actionBuffer.isEmpty) return;
      elements.add(
        ScreenplayElement(
          id: nextId(),
          type: ScreenplayElementType.action,
          text: actionBuffer.join('\n'),
        ),
      );
      actionBuffer.clear();
    }

    for (int i = 0; i < lines.length; i++) {
      final rawLine = lines[i];
      final trimmed = rawLine.trim();

      if (trimmed.isEmpty) {
        flushAction();
        prevBlank = true;
        inDialogueBlock = false;
        continue;
      }

      // Strip boneyard /* ... */ single-line comments if isolated
      if (trimmed.startsWith('/*') && trimmed.endsWith('*/')) {
        continue;
      }

      if (inDialogueBlock) {
        if (trimmed.startsWith('(') && trimmed.endsWith(')')) {
          elements.add(
            ScreenplayElement(
              id: nextId(),
              type: ScreenplayElementType.parenthetical,
              text: trimmed,
            ),
          );
        } else {
          elements.add(
            ScreenplayElement(
              id: nextId(),
              type: ScreenplayElementType.dialogue,
              text: trimmed,
            ),
          );
        }
        prevBlank = false;
        continue;
      }

      // Page break ===
      if (_pageBreakRegex.hasMatch(trimmed)) {
        flushAction();
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.pageBreak,
            text: '===',
          ),
        );
        prevBlank = false;
        continue;
      }

      // Centered > text <
      if (trimmed.startsWith('>') &&
          trimmed.endsWith('<') &&
          trimmed.length >= 2) {
        flushAction();
        final inner = trimmed.substring(1, trimmed.length - 1).trim();
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.centered,
            text: inner,
          ),
        );
        prevBlank = false;
        continue;
      }

      // Forced Scene Heading (.HEADING) or standard Scene Heading
      if (prevBlank && _isSceneHeading(trimmed)) {
        flushAction();
        var headingText =
            trimmed.startsWith('.') ? trimmed.substring(1).trim() : trimmed;
        String? sceneNum;
        final numMatch = _sceneNumberRegex.firstMatch(headingText);
        if (numMatch != null) {
          sceneNum = numMatch.group(1)?.trim();
          headingText = headingText.substring(0, numMatch.start).trim();
        }
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.sceneHeading,
            text: headingText.toUpperCase(),
            sceneNumber: sceneNum,
          ),
        );
        prevBlank = false;
        continue;
      }

      // Forced Transition (> TRANSITION) or standard Transition
      if (prevBlank && _isTransition(trimmed)) {
        flushAction();
        final transText =
            trimmed.startsWith('>') ? trimmed.substring(1).trim() : trimmed;
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.transition,
            text: transText.toUpperCase(),
          ),
        );
        prevBlank = false;
        continue;
      }

      // Section (#) or Synopsis (=)
      if (prevBlank && trimmed.startsWith('#')) {
        flushAction();
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.section,
            text: trimmed,
          ),
        );
        prevBlank = false;
        continue;
      }
      if (prevBlank && trimmed.startsWith('=')) {
        flushAction();
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.synopsis,
            text: trimmed.substring(1).trim(),
          ),
        );
        prevBlank = false;
        continue;
      }

      // Lyric (~)
      if (trimmed.startsWith('~')) {
        flushAction();
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.lyric,
            text: trimmed.substring(1).trim(),
          ),
        );
        prevBlank = false;
        continue;
      }

      // Character cue (preceded by blank line, followed by non-blank dialogue/parenthetical)
      final hasNextDialogueLine =
          (i + 1 < lines.length) && lines[i + 1].trim().isNotEmpty;
      if (prevBlank && hasNextDialogueLine && _isCharacterCue(trimmed)) {
        flushAction();
        var cue =
            trimmed.startsWith('@') ? trimmed.substring(1).trim() : trimmed;
        bool dual = false;
        if (cue.endsWith('^')) {
          dual = true;
          cue = cue.substring(0, cue.length - 1).trim();
        }
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.character,
            text: cue.toUpperCase(),
            isDualDialogue: dual,
          ),
        );
        inDialogueBlock = true;
        prevBlank = false;
        continue;
      }

      // Forced Action (!) or standard Action
      final actionLine =
          trimmed.startsWith('!') ? trimmed.substring(1) : rawLine.trimRight();
      actionBuffer.add(actionLine);
      prevBlank = false;
    }

    flushAction();
    return elements;
  }

  static bool _isSceneHeading(String line) {
    if (line.startsWith('.') && !line.startsWith('..') && line.length > 1) {
      return true;
    }
    return _scenePrefixRegex.hasMatch(line);
  }

  static final RegExp _toBlackWhiteTransitionRegex = RegExp(
    r'^(?:[A-Z][A-Z0-9 \-]{0,28}\s+)?TO\s+(?:BLACK|WHITE)[.:]$',
  );

  static bool _isTransition(String line) {
    if (line.startsWith('>') && !line.endsWith('<')) return true;
    final upper = line.toUpperCase();
    if (upper == 'FADE IN:' ||
        upper == 'FADE OUT.' ||
        upper == 'FADE OUT:' ||
        upper == 'FADE TO BLACK.') {
      return true;
    }
    if (line != upper || !_upperAsciiRegex.hasMatch(line)) return false;
    return upper.endsWith('TO:') || _toBlackWhiteTransitionRegex.hasMatch(upper);
  }

  static bool _isCharacterCue(String line) {
    if (line.startsWith('@') && line.length > 1) return true;
    if (line.startsWith('!') || line.startsWith('.') || line.startsWith('>')) {
      return false;
    }
    final withoutDual =
        line.endsWith('^') ? line.substring(0, line.length - 1).trim() : line;
    if (withoutDual.isEmpty || withoutDual.length > 48) return false;
    if (withoutDual.contains(':')) return false;
    final hasUpper = _upperAsciiRegex.hasMatch(withoutDual);
    final hasLower = _lowerAsciiRegex.hasMatch(withoutDual);
    return hasUpper && !hasLower;
  }
}

class _FrontmatterExtraction {
  const _FrontmatterExtraction({
    required this.metadata,
    required this.bodyStartIndex,
  });

  final TitlePageMetadata metadata;
  final int bodyStartIndex;
}
