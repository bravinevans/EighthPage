import 'package:material_ui/material_ui.dart';

import '../models/screenplay_element.dart';
import '../theme/app_theme.dart';

class ScreenplayAutocompleteExtractor {
  static final RegExp _extStripRegex = RegExp(
    r'\s*\((V\.O\.|O\.S\.|O\.C\.|CONT.?D|PRE-LAP|FILTERED)\)\s*$',
    caseSensitive: false,
  );

  static final RegExp _scenePrefixRegex = RegExp(
    r'^(INT\.\/EXT\.|INT\/EXT\.|I\/E\.|INT\.|EXT\.|EST\.)\s*',
    caseSensitive: false,
  );

  static String normalizeCharacterName(String raw) {
    return raw.replaceAll(_extStripRegex, '').trim().toUpperCase();
  }

  static List<String> extractCharacters(List<ScreenplayElement> elements) {
    final counts = <String, int>{};
    for (final el in elements) {
      if (el.type != ScreenplayElementType.character) continue;
      final name = normalizeCharacterName(el.text);
      if (name.isEmpty) continue;
      counts[name] = (counts[name] ?? 0) + 1;
    }
    final sorted = counts.keys.toList()
      ..sort((a, b) {
        final cmp = (counts[b] ?? 0).compareTo(counts[a] ?? 0);
        return cmp != 0 ? cmp : a.compareTo(b);
      });
    return sorted;
  }

  static List<String> extractLocations(List<ScreenplayElement> elements) {
    final seen = <String>{};
    for (final el in elements) {
      if (el.type != ScreenplayElementType.sceneHeading) continue;
      var body = el.text.trim().toUpperCase();
      body = body.replaceFirst(_scenePrefixRegex, '').trim();
      final dashIdx = body.lastIndexOf(' - ');
      if (dashIdx > 0) {
        body = body.substring(0, dashIdx).trim();
      }
      if (body.isNotEmpty) {
        seen.add(body);
      }
    }
    return seen.toList()..sort();
  }

  static List<String> suggestionsFor({
    required ScreenplayElementType elementType,
    required String currentText,
    required List<ScreenplayElement> allElements,
  }) {
    final query = currentText.trim().toUpperCase();

    if (elementType == ScreenplayElementType.character) {
      final chars = extractCharacters(allElements);
      if (query.isEmpty) return chars.take(8).toList();
      return chars
          .where((c) => c.startsWith(query) && c != query)
          .take(8)
          .toList();
    }

    if (elementType == ScreenplayElementType.sceneHeading) {
      const prefixes = ['INT. ', 'EXT. ', 'INT./EXT. ', 'EST. '];
      if (query.isEmpty) return prefixes;

      final matchingPrefix = prefixes
          .where((p) => p.startsWith(query) && p.trim() != query)
          .toList();
      if (matchingPrefix.isNotEmpty && !query.contains(' ')) {
        return matchingPrefix;
      }

      if (query.contains(' -')) {
        final base = query.substring(0, query.indexOf(' -')).trim();
        const times = ['DAY', 'NIGHT', 'CONTINUOUS', 'LATER', 'DAWN', 'DUSK'];
        return times
            .map((t) => '$base - $t')
            .where((s) => s.startsWith(query) && s != query)
            .toList();
      }

      final prefixMatch = _scenePrefixRegex.firstMatch(query);
      if (prefixMatch != null) {
        final prefix = '${prefixMatch.group(1)!.toUpperCase()} ';
        final locQuery = query.substring(prefixMatch.end).trim();
        final locations = extractLocations(allElements);
        return locations
            .where((loc) => locQuery.isEmpty || loc.startsWith(locQuery))
            .map((loc) => '$prefix$loc')
            .where((s) => s != query)
            .take(8)
            .toList();
      }
    }

    return const [];
  }
}

class ElementAutocompletePopup extends StatelessWidget {
  const ElementAutocompletePopup({
    super.key,
    required this.suggestions,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<String> suggestions;
  final int selectedIndex;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    if (suggestions.isEmpty) return const SizedBox.shrink();

    return Container(
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 320, maxHeight: 196),
      decoration: BoxDecoration(
        color: EighthPageColors.elevatedSurface,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: EighthPageColors.border, width: 1),
      ),
      child: ListView.builder(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: suggestions.length,
        itemBuilder: (context, index) {
          final item = suggestions[index];
          final isSelected = index == selectedIndex;
          return InkWell(
            onTap: () => onSelect(item),
            child: Container(
              color: isSelected
                  ? EighthPageColors.focusedBorder
                  : Colors.transparent,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Text(
                item,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: EighthPageTheme.screenplayFontFamily,
                  fontSize: 12,
                  color: isSelected
                      ? EighthPageColors.primaryText
                      : EighthPageColors.secondaryText,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
