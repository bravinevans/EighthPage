import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';
import '../models/title_page_metadata.dart';

class SmartTextImporter {
  static final RegExp _sceneStartRegex = RegExp(
    r'^(INT\.\/EXT\.|INT\/EXT|I\/E\.?|INT\.?|EXT\.?|EST\.?)\s+(.+)$',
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

  static ScreenplayDocument importPlainText({
    required String id,
    required String rawText,
    String? filePath,
    String? fallbackTitle,
    DateTime? lastModified,
  }) {
    final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    final elements = <ScreenplayElement>[];
    int counter = 0;
    String nextId() => 'el_${counter++}';

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;

      final lower = line.toLowerCase();

      // Transitions
      if (lower == 'fade in' || lower == 'fade in:') {
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.transition,
            text: 'FADE IN:',
          ),
        );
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
        continue;
      }
      if (RegExp(r'^[A-Za-z ]{2,24}\s+to:?$', caseSensitive: false)
          .hasMatch(line)) {
        final clean = line.endsWith(':') ? line : '$line:';
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.transition,
            text: clean.toUpperCase(),
          ),
        );
        continue;
      }

      // Scene Headings (e.g., "int harbor terminal night" -> "INT. HARBOR TERMINAL - NIGHT")
      final sceneMatch = _sceneStartRegex.firstMatch(line);
      if (sceneMatch != null) {
        final rawPrefix = sceneMatch.group(1)!.toUpperCase();
        final prefix = rawPrefix.endsWith('.') ? rawPrefix : '$rawPrefix.';
        var rest = sceneMatch.group(2)!.trim().toUpperCase();
        if (!rest.contains(' - ')) {
          final todMatch = _timeOfDaySuffixRegex.firstMatch(rest);
          if (todMatch != null) {
            rest = '${todMatch.group(1)!.trim()} - ${todMatch.group(2)!.trim()}';
          }
        }
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.sceneHeading,
            text: '$prefix $rest',
          ),
        );
        continue;
      }

      // Inline "CHARACTER: (parenthetical) Dialogue" lines
      final colonMatch = _colonDialogueRegex.firstMatch(line);
      if (colonMatch != null) {
        final speaker = colonMatch.group(1)!.trim().toUpperCase();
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
        continue;
      }

      // Standalone ALL-CAPS character cue followed by non-empty line
      final hasNext = (i + 1 < lines.length) && lines[i + 1].trim().isNotEmpty;
      final isAllCaps = RegExp(r'[A-Z]').hasMatch(line) &&
          !RegExp(r'[a-z]').hasMatch(line) &&
          line.length <= 36;
      if (hasNext && isAllCaps) {
        elements.add(
          ScreenplayElement(
            id: nextId(),
            type: ScreenplayElementType.character,
            text: line,
          ),
        );
        while (i + 1 < lines.length && lines[i + 1].trim().isNotEmpty) {
          i++;
          final nextLine = lines[i].trim();
          if (nextLine.startsWith('(') && nextLine.endsWith(')')) {
            elements.add(
              ScreenplayElement(
                id: nextId(),
                type: ScreenplayElementType.parenthetical,
                text: nextLine,
              ),
            );
          } else {
            elements.add(
              ScreenplayElement(
                id: nextId(),
                type: ScreenplayElementType.dialogue,
                text: nextLine,
              ),
            );
          }
        }
        continue;
      }

      // Default Action paragraph
      elements.add(
        ScreenplayElement(
          id: nextId(),
          type: ScreenplayElementType.action,
          text: line,
        ),
      );
    }

    return ScreenplayDocument(
      id: id,
      filePath: filePath,
      titlePage: TitlePageMetadata(title: (fallbackTitle ?? '').trim()),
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
