import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';
import '../pagination/wga_paginator.dart';

class FindMatch {
  const FindMatch({
    required this.elementIndex,
    required this.elementId,
    required this.startOffset,
    required this.endOffset,
  });

  final int elementIndex;
  final String elementId;
  final int startOffset;
  final int endOffset;
}

enum WgaRevisionColor {
  white('White (First Draft)', 0xFFF4F4F5),
  blue('Blue Revision', 0xFF60A5FA),
  pink('Pink Revision', 0xFFF472B6),
  yellow('Yellow Revision', 0xFFFACC15),
  green('Green Revision', 0xFF4ADE80),
  goldenrod('Goldenrod Revision', 0xFFD97706);

  const WgaRevisionColor(this.label, this.swatchHex);
  final String label;
  final int swatchHex;

  static WgaRevisionColor fromStorageKey(String? raw) {
    if (raw == null || raw.trim().isEmpty) return WgaRevisionColor.white;
    final lower = raw.trim().toLowerCase();
    for (final val in WgaRevisionColor.values) {
      if (val.name == lower || val.label.toLowerCase().startsWith(lower)) {
        return val;
      }
    }
    return WgaRevisionColor.white;
  }
}

class CharacterBreakdownEntry {
  const CharacterBreakdownEntry({
    required this.name,
    required this.cueCount,
    required this.wordCount,
    required this.firstPage,
  });

  final String name;
  final int cueCount;
  final int wordCount;
  final int firstPage;
}

class LocationBreakdownEntry {
  const LocationBreakdownEntry({
    required this.location,
    required this.sceneCount,
    required this.firstPage,
  });

  final String location;
  final int sceneCount;
  final int firstPage;
}

class ScriptBreakdownReport {
  const ScriptBreakdownReport({
    required this.characters,
    required this.locations,
  });

  final List<CharacterBreakdownEntry> characters;
  final List<LocationBreakdownEntry> locations;
}

class ProductionToolsService {
  static List<FindMatch> findMatches(
    List<ScreenplayElement> elements,
    String query, {
    bool matchCase = false,
  }) {
    if (query.isEmpty) return const [];
    final needle = matchCase ? query : query.toLowerCase();
    final matches = <FindMatch>[];

    for (int i = 0; i < elements.length; i++) {
      final rawText = elements[i].text;
      if (rawText.isEmpty) continue;
      final haystack = matchCase ? rawText : rawText.toLowerCase();
      int searchFrom = 0;
      while (searchFrom <= haystack.length - needle.length) {
        final idx = haystack.indexOf(needle, searchFrom);
        if (idx < 0) break;
        matches.add(
          FindMatch(
            elementIndex: i,
            elementId: elements[i].id,
            startOffset: idx,
            endOffset: idx + query.length,
          ),
        );
        searchFrom = idx + (query.isEmpty ? 1 : query.length);
      }
    }
    return matches;
  }

  static List<ScreenplayElement> replaceSingle(
    List<ScreenplayElement> elements,
    FindMatch match,
    String replacement,
  ) {
    if (match.elementIndex < 0 || match.elementIndex >= elements.length) {
      return elements;
    }
    final target = elements[match.elementIndex];
    if (match.startOffset < 0 ||
        match.endOffset > target.text.length ||
        match.startOffset > match.endOffset) {
      return elements;
    }
    final nextText = target.text.replaceRange(
      match.startOffset,
      match.endOffset,
      replacement,
    );
    final updated = List<ScreenplayElement>.from(elements);
    updated[match.elementIndex] = target.copyWith(text: nextText);
    return updated;
  }

  static List<ScreenplayElement> replaceAll(
    List<ScreenplayElement> elements,
    String query,
    String replacement, {
    bool matchCase = false,
  }) {
    if (query.isEmpty) return elements;
    final needle = matchCase ? query : query.toLowerCase();
    bool changed = false;
    final updated = <ScreenplayElement>[];

    for (final el in elements) {
      if (el.text.isEmpty) {
        updated.add(el);
        continue;
      }
      final haystack = matchCase ? el.text : el.text.toLowerCase();
      if (!haystack.contains(needle)) {
        updated.add(el);
        continue;
      }

      final buf = StringBuffer();
      int cursor = 0;
      while (cursor <= haystack.length - needle.length) {
        final idx = haystack.indexOf(needle, cursor);
        if (idx < 0) break;
        buf.write(el.text.substring(cursor, idx));
        buf.write(replacement);
        cursor = idx + query.length;
      }
      buf.write(el.text.substring(cursor));
      updated.add(el.copyWith(text: buf.toString()));
      changed = true;
    }

    return changed ? updated : elements;
  }

  static bool areScenesLocked(List<ScreenplayElement> elements) {
    return elements.any(
      (e) =>
          e.type == ScreenplayElementType.sceneHeading &&
          e.sceneNumber != null &&
          e.sceneNumber!.trim().isNotEmpty,
    );
  }

  /// Locks scene numbers using WGA shooting script conventions:
  /// - If no scenes are locked yet, assigns 1, 2, 3...
  /// - If scenes are already locked, preserves existing numbers and assigns
  ///   A/B/C suffixes (e.g. 2A, 2B) to newly inserted scenes without shifting
  ///   downstream call-sheet numbers.
  static List<ScreenplayElement> lockSceneNumbers(
    List<ScreenplayElement> elements,
  ) {
    final alreadyLocked = areScenesLocked(elements);
    final usedNumbers = <String>{};
    for (final el in elements) {
      if (el.type == ScreenplayElementType.sceneHeading &&
          el.sceneNumber != null &&
          el.sceneNumber!.trim().isNotEmpty) {
        usedNumbers.add(el.sceneNumber!.trim().toUpperCase());
      }
    }

    int lastBaseNumber = 0;
    int preFirstCounter = 0;
    final result = <ScreenplayElement>[];

    for (final el in elements) {
      if (el.type != ScreenplayElementType.sceneHeading) {
        result.add(el);
        continue;
      }

      final existing = el.sceneNumber?.trim();
      if (alreadyLocked && existing != null && existing.isNotEmpty) {
        final digitsMatch = RegExp(r'^(\d+)').firstMatch(existing);
        if (digitsMatch != null) {
          lastBaseNumber = int.parse(digitsMatch.group(1)!);
        }
        result.add(el);
        continue;
      }

      if (!alreadyLocked) {
        lastBaseNumber++;
        final label = '$lastBaseNumber';
        usedNumbers.add(label);
        result.add(el.copyWith(sceneNumber: label));
        continue;
      }

      // Newly inserted scene into an already-locked shooting script
      if (lastBaseNumber == 0) {
        preFirstCounter++;
        var candidate = 'A$preFirstCounter';
        while (usedNumbers.contains(candidate)) {
          preFirstCounter++;
          candidate = 'A$preFirstCounter';
        }
        usedNumbers.add(candidate);
        result.add(el.copyWith(sceneNumber: candidate));
      } else {
        int suffixIdx = 0;
        String candidate;
        do {
          candidate = '$lastBaseNumber${_alphabetSuffix(suffixIdx)}';
          suffixIdx++;
        } while (usedNumbers.contains(candidate));
        usedNumbers.add(candidate);
        result.add(el.copyWith(sceneNumber: candidate));
      }
    }

    return result;
  }

  static List<ScreenplayElement> unlockSceneNumbers(
    List<ScreenplayElement> elements,
  ) {
    return [
      for (final el in elements)
        if (el.type == ScreenplayElementType.sceneHeading)
          ScreenplayElement(
            id: el.id,
            type: el.type,
            text: el.text,
            sceneNumber: null,
            isDualDialogue: el.isDualDialogue,
          )
        else
          el,
    ];
  }

  static String _alphabetSuffix(int index) {
    if (index < 26) {
      return String.fromCharCode(65 + index);
    }
    final first = String.fromCharCode(65 + (index ~/ 26) - 1);
    final second = String.fromCharCode(65 + (index % 26));
    return '$first$second';
  }

  static ScriptBreakdownReport generateBreakdown(
    List<ScreenplayElement> elements,
    PaginationResult pagination,
  ) {
    final charCues = <String, int>{};
    final charWords = <String, int>{};
    final charFirstPage = <String, int>{};

    final locCounts = <String, int>{};
    final locFirstPage = <String, int>{};

    String? activeCharacter;

    for (final el in elements) {
      final page = pagination.elementStartPage[el.id] ?? 1;

      if (el.type == ScreenplayElementType.sceneHeading) {
        activeCharacter = null;
        final heading = el.text.trim().toUpperCase();
        if (heading.isNotEmpty) {
          locCounts[heading] = (locCounts[heading] ?? 0) + 1;
          locFirstPage.putIfAbsent(heading, () => page);
        }
        continue;
      }

      if (el.type == ScreenplayElementType.character) {
        final cleaned = el.text
            .replaceAll(RegExp(r'\s*\([^)]*\)\s*'), ' ')
            .trim()
            .toUpperCase();
        if (cleaned.isNotEmpty) {
          activeCharacter = cleaned;
          charCues[cleaned] = (charCues[cleaned] ?? 0) + 1;
          charWords.putIfAbsent(cleaned, () => 0);
          charFirstPage.putIfAbsent(cleaned, () => page);
        }
        continue;
      }

      if (el.type == ScreenplayElementType.dialogue &&
          activeCharacter != null) {
        final trimmed = el.text.trim();
        if (trimmed.isNotEmpty) {
          final words = trimmed.split(RegExp(r'\s+')).length;
          charWords[activeCharacter] = (charWords[activeCharacter] ?? 0) + words;
        }
        continue;
      }

      if (el.type != ScreenplayElementType.parenthetical) {
        activeCharacter = null;
      }
    }

    final characters = <CharacterBreakdownEntry>[
      for (final entry in charCues.entries)
        CharacterBreakdownEntry(
          name: entry.key,
          cueCount: entry.value,
          wordCount: charWords[entry.key] ?? 0,
          firstPage: charFirstPage[entry.key] ?? 1,
        ),
    ]..sort((a, b) {
        final byCues = b.cueCount.compareTo(a.cueCount);
        return byCues != 0 ? byCues : b.wordCount.compareTo(a.wordCount);
      });

    final locations = <LocationBreakdownEntry>[
      for (final entry in locCounts.entries)
        LocationBreakdownEntry(
          location: entry.key,
          sceneCount: entry.value,
          firstPage: locFirstPage[entry.key] ?? 1,
        ),
    ]..sort((a, b) => b.sceneCount.compareTo(a.sceneCount));

    return ScriptBreakdownReport(
      characters: characters,
      locations: locations,
    );
  }

  static String formatBreakdownText(
    ScreenplayDocument doc,
    PaginationResult pagination,
  ) {
    final report = generateBreakdown(doc.elements, pagination);
    final buf = StringBuffer()
      ..writeln('${doc.displayTitle.toUpperCase()} — PRODUCTION BREAKDOWN')
      ..writeln(
        'Pages: ${pagination.eighthPagesLabel} (${pagination.totalPages} pg) | '
        'Scenes: ${report.locations.fold<int>(0, (s, l) => s + l.sceneCount)} | '
        'Speaking Roles: ${report.characters.length}',
      )
      ..writeln('=' * 60)
      ..writeln()
      ..writeln('SPEAKING CHARACTERS')
      ..writeln('-' * 60);

    if (report.characters.isEmpty) {
      buf.writeln('No speaking characters detected.');
    } else {
      for (final c in report.characters) {
        buf.writeln(
          '${c.name.padRight(28)} Cues: ${c.cueCount.toString().padRight(5)} '
          'Words: ${c.wordCount.toString().padRight(6)} First: p.${c.firstPage}',
        );
      }
    }

    buf
      ..writeln()
      ..writeln('SCENE LOCATIONS')
      ..writeln('-' * 60);

    if (report.locations.isEmpty) {
      buf.writeln('No scene headings detected.');
    } else {
      for (final l in report.locations) {
        buf.writeln(
          '${l.location.padRight(42)} Scenes: ${l.sceneCount} (First: p.${l.firstPage})',
        );
      }
    }

    return '${buf.toString().trimRight()}\n';
  }
}
