import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';

class FountainSerializer {
  static final RegExp _upperAsciiRegex = RegExp(r'[A-Z]');
  static final RegExp _toBlackWhiteTransitionRegex = RegExp(
    r'^(?:[A-Z][A-Z0-9 \-]{0,28}\s+)?TO\s+(?:BLACK|WHITE)[.:]$',
  );
  static final RegExp _standardScenePrefix = RegExp(
    r'^(INT\.\/EXT\.|INT\/EXT\.|I\/E\.|INT\.|EXT\.|EST\.|INT\s|EXT\s|EST\s|I\/E\s)',
    caseSensitive: false,
  );

  static String serialize(ScreenplayDocument doc) {
    final buffer = StringBuffer();
    final frontmatter = doc.titlePage.toFountainFrontmatter();
    if (frontmatter.isNotEmpty) {
      buffer.write(frontmatter);
    }

    final body = serializeElements(doc.elements);
    buffer.write(body);
    final result = buffer.toString();
    return result.endsWith('\n') ? result : '$result\n';
  }

  static String serializeElements(List<ScreenplayElement> elements) {
    if (elements.isEmpty) return 'FADE IN:\n';

    final buffer = StringBuffer();
    for (int i = 0; i < elements.length; i++) {
      final el = elements[i];
      final prev = i > 0 ? elements[i - 1] : null;

      if (prev != null) {
        final tightAfterCue = (prev.type == ScreenplayElementType.character ||
                prev.type == ScreenplayElementType.parenthetical) &&
            (el.type == ScreenplayElementType.dialogue ||
                el.type == ScreenplayElementType.parenthetical);
        buffer.writeln(tightAfterCue ? '' : '\n');
      }

      buffer.write(_formatElement(el));
    }

    return buffer.toString();
  }

  static String _formatElement(ScreenplayElement el) {
    final text = el.text.trimRight();
    switch (el.type) {
      case ScreenplayElementType.sceneHeading:
        final upper = text.toUpperCase();
        final needsDot = upper.isNotEmpty && !_standardScenePrefix.hasMatch(upper);
        final prefix = needsDot ? '.' : '';
        final numSuffix = (el.sceneNumber != null && el.sceneNumber!.trim().isNotEmpty)
            ? ' #${el.sceneNumber!.trim()}#'
            : '';
        return '$prefix$upper$numSuffix';

      case ScreenplayElementType.action:
        if (text.isEmpty) return '';
        final upper = text.toUpperCase();
        final looksLikeScene = _standardScenePrefix.hasMatch(text);
        final looksLikeTransition =
            text == upper && _upperAsciiRegex.hasMatch(text) && upper.endsWith('TO:');
        if (looksLikeScene || looksLikeTransition) {
          return '!$text';
        }
        return text;

      case ScreenplayElementType.character:
        final upper = text.toUpperCase();
        final hasLetters = _upperAsciiRegex.hasMatch(upper);
        final prefix = hasLetters ? '' : '@';
        final dual = el.isDualDialogue ? ' ^' : '';
        return '$prefix$upper$dual';

      case ScreenplayElementType.parenthetical:
        final trimmed = text.trim();
        if (trimmed.startsWith('(') && trimmed.endsWith(')')) {
          return trimmed;
        }
        return '($trimmed)';

      case ScreenplayElementType.dialogue:
        return text;

      case ScreenplayElementType.transition:
        final upper = text.toUpperCase();
        if (upper == 'FADE IN:' ||
            upper == 'FADE OUT.' ||
            upper == 'FADE OUT:' ||
            upper == 'FADE TO BLACK.' ||
            upper.endsWith('TO:') ||
            _toBlackWhiteTransitionRegex.hasMatch(upper)) {
          return upper;
        }
        return '> $upper';

      case ScreenplayElementType.centered:
        return '> ${text.trim()} <';

      case ScreenplayElementType.lyric:
        return '~ ${text.trim()}';

      case ScreenplayElementType.section:
        return text.startsWith('#') ? text : '# $text';

      case ScreenplayElementType.synopsis:
        return '= ${text.trim()}';

      case ScreenplayElementType.pageBreak:
        return '===';
    }
  }
}
