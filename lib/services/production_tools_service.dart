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
  white('White (First Draft)', 'WHITE DRAFT', 0xFFF4F4F5, 0xFFFFFFFF),
  blue('Blue Revision', 'BLUE REV.', 0xFF60A5FA, 0xFFE8F2FF),
  pink('Pink Revision', 'PINK REV.', 0xFFF472B6, 0xFFFCE8F3),
  yellow('Yellow Revision', 'YELLOW REV.', 0xFFFACC15, 0xFFFEF9DB),
  green('Green Revision', 'GREEN REV.', 0xFF4ADE80, 0xFFE6FAEE),
  goldenrod('Goldenrod Revision', 'GOLDENROD REV.', 0xFFD97706, 0xFFFAEDD6),
  buff('Buff Revision', 'BUFF REV.', 0xFFE7C697, 0xFFF8EFE0),
  salmon('Salmon Revision', 'SALMON REV.', 0xFFFB7185, 0xFFFEE8EC),
  cherry('Cherry Revision', 'CHERRY REV.', 0xFFE11D48, 0xFFFCE3E8),
  tan('Tan Revision', 'TAN REV.', 0xFFD2B48C, 0xFFF5EDE1),
  secondBlue('2nd Blue Revision', '2ND BLUE REV.', 0xFF3B82F6, 0xFFE0ECFF),
  secondPink('2nd Pink Revision', '2ND PINK REV.', 0xFFEC4899, 0xFFFBE0EE),
  secondYellow('2nd Yellow Revision', '2ND YELLOW REV.', 0xFFEAB308, 0xFFFCF5CE),
  secondGreen('2nd Green Revision', '2ND GREEN REV.', 0xFF22C55E, 0xFFDCFCE7),
  secondGoldenrod('2nd Goldenrod Revision', '2ND GOLDENROD REV.', 0xFFB45309, 0xFFF7E5C8);

  const WgaRevisionColor(
    this.label,
    this.headerTag,
    this.swatchHex,
    this.paperTintHex,
  );

  final String label;
  final String headerTag;
  final int swatchHex;
  final int paperTintHex;

  static WgaRevisionColor fromStorageKey(String? raw) {
    if (raw == null || raw.trim().isEmpty) return WgaRevisionColor.white;
    final lower = raw.trim().toLowerCase();
    final compact = lower.replaceAll(RegExp(r'[\s_\-]+'), '');
    const aliases = <String, WgaRevisionColor>{
      '2ndblue': WgaRevisionColor.secondBlue,
      '2ndbluerev': WgaRevisionColor.secondBlue,
      '2ndpink': WgaRevisionColor.secondPink,
      '2ndpinkrev': WgaRevisionColor.secondPink,
      '2ndyellow': WgaRevisionColor.secondYellow,
      '2ndyellowrev': WgaRevisionColor.secondYellow,
      '2ndgreen': WgaRevisionColor.secondGreen,
      '2ndgreenrev': WgaRevisionColor.secondGreen,
      '2ndgold': WgaRevisionColor.secondGoldenrod,
      '2ndgoldenrod': WgaRevisionColor.secondGoldenrod,
      '2ndgoldenrodrev': WgaRevisionColor.secondGoldenrod,
    };
    final aliased = aliases[compact];
    if (aliased != null) return aliased;

    for (final val in WgaRevisionColor.values) {
      final tagCompact =
          val.headerTag.toLowerCase().replaceAll(RegExp(r'[\s._\-]+'), '');
      if (val.name.toLowerCase() == lower ||
          val.headerTag.toLowerCase() == lower ||
          tagCompact == compact ||
          val.label.toLowerCase().startsWith(lower)) {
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
    this.sceneCount = 0,
  });

  final String name;
  final int cueCount;
  final int wordCount;
  final int firstPage;
  final int sceneCount;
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

class SceneBreakdownEntry {
  const SceneBreakdownEntry({
    required this.sceneNumber,
    required this.heading,
    required this.intExt,
    required this.location,
    required this.timeOfDay,
    required this.startPage,
    required this.endPage,
    required this.lineCount,
    required this.lengthEighths,
    required this.cast,
    required this.dialogueCues,
    required this.dialogueWords,
  });

  final String sceneNumber;
  final String heading;
  final String intExt;
  final String location;
  final String timeOfDay;
  final String startPage;
  final String endPage;
  final int lineCount;
  final int lengthEighths;
  final List<String> cast;
  final int dialogueCues;
  final int dialogueWords;
}

class ProductionToolsService {
  static List<FindMatch> findMatches(
    List<ScreenplayElement> elements,
    String query, {
    bool matchCase = false,
  }) {
    if (query.isEmpty) return const [];
    final needle = matchCase ? query : query.toLowerCase();
    if (needle.isEmpty) return const [];
    final matches = <FindMatch>[];
    RegExp? fallbackRegex;

    for (int i = 0; i < elements.length; i++) {
      final rawText = elements[i].text;
      if (rawText.isEmpty) continue;
      final haystack = matchCase ? rawText : rawText.toLowerCase();
      if (!matchCase &&
          (haystack.length != rawText.length ||
              needle.length != query.length)) {
        fallbackRegex ??= RegExp(RegExp.escape(query), caseSensitive: false);
        for (final m in fallbackRegex.allMatches(rawText)) {
          if (m.end <= m.start) continue;
          matches.add(
            FindMatch(
              elementIndex: i,
              elementId: elements[i].id,
              startOffset: m.start,
              endOffset: m.end,
            ),
          );
        }
        continue;
      }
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
        searchFrom = idx + needle.length;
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

    final charScenes = <String, Set<int>>{};
    final locCounts = <String, int>{};
    final locFirstPage = <String, int>{};

    int currentSceneIndex = -1;
    String? activeCharacter;

    for (final el in elements) {
      final page = pagination.elementStartPage[el.id] ?? 1;

      if (el.type == ScreenplayElementType.sceneHeading) {
        currentSceneIndex++;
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
          if (currentSceneIndex >= 0) {
            charScenes.putIfAbsent(cleaned, () => <int>{}).add(currentSceneIndex);
          }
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
          sceneCount: charScenes[entry.key]?.length ?? 0,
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

  static String formatEighths(int totalEighths) {
    final safe = totalEighths < 0 ? 0 : totalEighths;
    final full = safe ~/ 8;
    final rem = safe % 8;
    if (full == 0) return '$rem/8';
    if (rem == 0) return '$full';
    return '$full $rem/8';
  }

  static List<SceneBreakdownEntry> generateSceneBreakdowns(
    List<ScreenplayElement> elements,
    PaginationResult pagination,
  ) {
    final elementToScene = <String, int>{};
    final headings = <ScreenplayElement>[];
    final casts = <List<String>>[];
    final castSets = <Set<String>>[];
    final cues = <int>[];
    final words = <int>[];
    final startPages = <String>[];
    final endPages = <String>[];
    final lineCounts = <int>[];

    int currentScene = -1;
    String? activeCharacter;

    for (final el in elements) {
      if (el.type == ScreenplayElementType.sceneHeading) {
        currentScene = headings.length;
        activeCharacter = null;
        headings.add(el);
        casts.add(<String>[]);
        castSets.add(<String>{});
        cues.add(0);
        words.add(0);
        final pageLabel =
            pagination.labelForPageNumber(pagination.elementStartPage[el.id] ?? 1);
        startPages.add(pageLabel);
        endPages.add(pageLabel);
        lineCounts.add(0);
        elementToScene[el.id] = currentScene;
        continue;
      }

      if (currentScene < 0) continue;
      elementToScene[el.id] = currentScene;

      if (el.type == ScreenplayElementType.character) {
        final cleaned = el.text
            .replaceAll(RegExp(r'\s*\([^)]*\)\s*'), ' ')
            .trim()
            .toUpperCase();
        if (cleaned.isNotEmpty) {
          activeCharacter = cleaned;
          cues[currentScene]++;
          if (castSets[currentScene].add(cleaned)) {
            casts[currentScene].add(cleaned);
          }
        }
        continue;
      }

      if (el.type == ScreenplayElementType.dialogue &&
          activeCharacter != null) {
        final trimmed = el.text.trim();
        if (trimmed.isNotEmpty) {
          words[currentScene] += trimmed.split(RegExp(r'\s+')).length;
        }
        continue;
      }

      if (el.type != ScreenplayElementType.parenthetical) {
        activeCharacter = null;
      }
    }

    if (headings.isEmpty) return const [];

    for (final page in pagination.pages) {
      final owners = List<int?>.filled(page.lines.length, null);
      for (var k = 0; k < page.lines.length; k++) {
        final line = page.lines[k];
        if (line.isContinuationMarker || line.elementId == null) continue;
        owners[k] = elementToScene[line.elementId!];
      }
      for (var k = 0; k < page.lines.length; k++) {
        if (owners[k] != null) continue;
        final line = page.lines[k];
        if (line.isContinuationMarker || line.elementId != null) continue;
        int? prev;
        for (var p = k - 1; p >= 0; p--) {
          if (owners[p] != null) {
            prev = owners[p];
            break;
          }
        }
        if (prev == null) continue;
        int? next;
        for (var n = k + 1; n < owners.length; n++) {
          if (owners[n] != null) {
            next = owners[n];
            break;
          }
        }
        if (next == prev) {
          owners[k] = prev;
        }
      }
      for (final owner in owners) {
        if (owner == null) continue;
        lineCounts[owner]++;
        endPages[owner] = page.pageLabel;
      }
    }

    final result = <SceneBreakdownEntry>[];
    for (var s = 0; s < headings.length; s++) {
      final el = headings[s];
      final rawHeading = el.text.trim().toUpperCase();
      final parsed = _parseSceneHeading(rawHeading);
      final lockedNum = el.sceneNumber?.trim();
      final numLabel = (lockedNum != null && lockedNum.isNotEmpty)
          ? lockedNum
          : '${s + 1}';
      final lines = lineCounts[s];
      final pageLines = pagination.linesPerPage > 0
          ? pagination.linesPerPage
          : WgaPaginator.linesPerPage;
      final roundedEighths = ((lines * 8) / pageLines).round();
      final eighths = roundedEighths < 1 ? 1 : roundedEighths;

      result.add(
        SceneBreakdownEntry(
          sceneNumber: numLabel,
          heading: rawHeading,
          intExt: parsed.intExt,
          location: parsed.location,
          timeOfDay: parsed.timeOfDay,
          startPage: startPages[s],
          endPage: endPages[s],
          lineCount: lines,
          lengthEighths: eighths,
          cast: casts[s],
          dialogueCues: cues[s],
          dialogueWords: words[s],
        ),
      );
    }
    return result;
  }

  static String formatBreakdownCsv(
    ScreenplayDocument doc,
    PaginationResult pagination,
  ) {
    final scenes = generateSceneBreakdowns(doc.elements, pagination);
    final rows = <List<String>>[
      const [
        'Scene',
        'INT/EXT',
        'Location',
        'Time of Day',
        'Start Page',
        'End Page',
        'Length (Eighths)',
        'Eighths (Numeric)',
        'Line Count',
        'Cast Count',
        'Cast',
        'Dialogue Cues',
        'Dialogue Words',
        'Heading',
      ],
      for (final s in scenes)
        [
          s.sceneNumber,
          s.intExt,
          s.location,
          s.timeOfDay,
          s.startPage,
          s.endPage,
          formatEighths(s.lengthEighths),
          '${s.lengthEighths}',
          '${s.lineCount}',
          '${s.cast.length}',
          s.cast.join('; '),
          '${s.dialogueCues}',
          '${s.dialogueWords}',
          s.heading,
        ],
    ];
    return '${rows.map((r) => r.map(_escapeCsvCell).join(',')).join('\r\n')}\r\n';
  }

  static String formatCastSummaryCsv(
    ScreenplayDocument doc,
    PaginationResult pagination,
  ) {
    final report = generateBreakdown(doc.elements, pagination);
    final rows = <List<String>>[
      const [
        'Character',
        'Scenes',
        'Dialogue Cues',
        'Dialogue Words',
        'First Page',
      ],
      for (final c in report.characters)
        [
          c.name,
          '${c.sceneCount}',
          '${c.cueCount}',
          '${c.wordCount}',
          pagination.labelForPageNumber(c.firstPage),
        ],
    ];
    return '${rows.map((r) => r.map(_escapeCsvCell).join(',')).join('\r\n')}\r\n';
  }

  static String formatLocationSummaryCsv(
    ScreenplayDocument doc,
    PaginationResult pagination,
  ) {
    final report = generateBreakdown(doc.elements, pagination);
    final rows = <List<String>>[
      const [
        'Heading',
        'INT/EXT',
        'Location',
        'Time of Day',
        'Scene Count',
        'First Page',
      ],
      for (final l in report.locations)
        () {
          final parsed = _parseSceneHeading(l.location);
          return <String>[
            l.location,
            parsed.intExt,
            parsed.location,
            parsed.timeOfDay,
            '${l.sceneCount}',
            pagination.labelForPageNumber(l.firstPage),
          ];
        }(),
    ];
    return '${rows.map((r) => r.map(_escapeCsvCell).join(',')).join('\r\n')}\r\n';
  }

  static final RegExp _leadingDashHeadingRegex = RegExp(
    r'^(?:INT\.?\s*/\s*EXT\.?|EXT\.?\s*/\s*INT\.?|I\s*/\s*E\.?|INT\.?|EXT\.?|EST\.?)\s+[-–—]+',
  );
  static final RegExp _embeddedIntExtRegex = RegExp(r'\s(?:INT|EXT|EST)\.');
  static final RegExp _alphaWordRegex = RegExp(r'[A-Z]+');
  static final RegExp _trailingNumberRegex = RegExp(r'\s+#?\d+$');
  static final RegExp _nameSuffixRegex = RegExp(
    r'\s+(?:JR\.?|SR\.?|II|III|IV)$',
  );
  static const List<String> _shotKeywords = [
    'ANGLE',
    'INSERT',
    'INTERCUT',
    'MONTAGE',
    'FLASHBACK',
    'CONTINUOUS',
  ];
  static const Set<String> _typoSkipWords = {'ANGEL', 'ANGELS'};
  static const Set<String> _genericCastPrefixes = {
    'YOUNG',
    'OLD',
    'OLDER',
    'LITTLE',
    'BIG',
    'ELDER',
    'DR',
    'MR',
    'MRS',
    'MS',
    'OFFICER',
    'DETECTIVE',
    'INSPECTOR',
    'CAPTAIN',
    'SERGEANT',
    'GUARD',
    'COP',
    'MAN',
    'WOMAN',
    'BOY',
    'GIRL',
    'KID',
    'VOICE',
    'NEWS',
    'RADIO',
    'SECURITY',
    'AGENT',
  };

  static int _damerauLevenshtein(String a, String b) {
    final m = a.length;
    final n = b.length;
    if (m == 0) return n;
    if (n == 0) return m;
    final dp = List<List<int>>.generate(
      m + 1,
      (_) => List<int>.filled(n + 1, 0),
    );
    for (var i = 0; i <= m; i++) {
      dp[i][0] = i;
    }
    for (var j = 0; j <= n; j++) {
      dp[0][j] = j;
    }
    for (var i = 1; i <= m; i++) {
      for (var j = 1; j <= n; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        var best = dp[i - 1][j] + 1;
        final ins = dp[i][j - 1] + 1;
        if (ins < best) best = ins;
        final sub = dp[i - 1][j - 1] + cost;
        if (sub < best) best = sub;
        if (i > 1 &&
            j > 1 &&
            a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
            a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1)) {
          final trans = dp[i - 2][j - 2] + 1;
          if (trans < best) best = trans;
        }
        dp[i][j] = best;
      }
    }
    return dp[m][n];
  }

  static List<ScriptHealthIssue> auditScriptHealth(
    List<ScreenplayElement> elements,
    PaginationResult pagination, {
    ScriptBreakdownReport? breakdown,
  }) {
    final issues = <ScriptHealthIssue>[];

    for (var i = 0; i < elements.length; i++) {
      final el = elements[i];
      if (el.type != ScreenplayElementType.sceneHeading) continue;

      final heading = el.text.trim().toUpperCase();
      if (heading.isEmpty) continue;
      final page = pagination.elementStartPage[el.id] ?? 1;

      if (_leadingDashHeadingRegex.hasMatch(heading)) {
        issues.add(
          ScriptHealthIssue(
            kind: ScriptHealthKind.headingDash,
            page: page,
            message: 'Stray dash after INT./EXT. prefix',
            detail: heading,
          ),
        );
      }

      final parsed = _parseSceneHeading(heading);
      if (parsed.intExt.isEmpty) {
        String? typoWord;
        String? typoTarget;
        for (final match in _alphaWordRegex.allMatches(heading)) {
          final word = match.group(0)!;
          if (word.length < 4 || _typoSkipWords.contains(word)) continue;
          for (final kw in _shotKeywords) {
            if (word == kw || word == '${kw}S') continue;
            if (_damerauLevenshtein(word, kw) == 1) {
              typoWord = word;
              typoTarget = kw;
              break;
            }
          }
          if (typoWord != null) break;
        }

        if (typoWord != null && typoTarget != null) {
          issues.add(
            ScriptHealthIssue(
              kind: ScriptHealthKind.headingTypo,
              page: page,
              message: 'Possible heading typo: "$typoWord" -> "$typoTarget"',
              detail: heading,
            ),
          );
        } else if (_embeddedIntExtRegex.hasMatch(heading)) {
          issues.add(
            ScriptHealthIssue(
              kind: ScriptHealthKind.headingTypo,
              page: page,
              message: 'Misplaced INT./EXT. inside heading',
              detail: heading,
            ),
          );
        }
      }

      var hasBody = false;
      for (var j = i + 1; j < elements.length; j++) {
        final next = elements[j];
        if (next.type == ScreenplayElementType.sceneHeading) break;
        if (next.text.trim().isNotEmpty) {
          hasBody = true;
          break;
        }
      }
      if (!hasBody) {
        issues.add(
          ScriptHealthIssue(
            kind: ScriptHealthKind.emptyScene,
            page: page,
            message: 'Empty scene (heading only)',
            detail: heading,
          ),
        );
      }
    }

    final report = breakdown ?? generateBreakdown(elements, pagination);
    final cast = report.characters;
    for (var i = 0; i < cast.length; i++) {
      final a = cast[i].name.trim().toUpperCase();
      if (a.isEmpty) continue;
      for (var j = i + 1; j < cast.length; j++) {
        final b = cast[j].name.trim().toUpperCase();
        if (b.isEmpty || a == b) continue;

        final baseA = a.replaceFirst(_trailingNumberRegex, '').trim();
        final baseB = b.replaceFirst(_trailingNumberRegex, '').trim();
        if (baseA == baseB) continue;

        final shorter = a.length <= b.length ? a : b;
        final longer = a.length <= b.length ? b : a;
        if (longer.startsWith("$shorter'S ") ||
            longer.startsWith('$shorter\u2019S ')) {
          continue;
        }
        if (_nameSuffixRegex.hasMatch(longer) &&
            longer.replaceFirst(_nameSuffixRegex, '').trim() == shorter) {
          continue;
        }

        final hasNum = _trailingNumberRegex.hasMatch(shorter) ||
            _trailingNumberRegex.hasMatch(longer);
        final dist = _damerauLevenshtein(shorter, longer);
        final isTypo = !hasNum &&
            shorter.length >= 5 &&
            (dist == 1 || (longer.length >= 7 && dist == 2));
        final isPrefixSplit = !hasNum &&
            !shorter.contains(' ') &&
            shorter.length >= 4 &&
            !_genericCastPrefixes.contains(shorter) &&
            longer.startsWith('$shorter ');

        if (isTypo || isPrefixSplit) {
          final firstPg = cast[i].firstPage <= cast[j].firstPage
              ? cast[i].firstPage
              : cast[j].firstPage;
          issues.add(
            ScriptHealthIssue(
              kind: ScriptHealthKind.castSimilarity,
              page: firstPg,
              message: 'Check cast names: "$shorter" / "$longer"',
            ),
          );
        }
      }
    }

    return issues;
  }

  static final RegExp _timeOfDayRegex = RegExp(
    r"^(?:(?:EARLY|LATE|NEXT|FOLLOWING|THE\s+NEXT|THAT\s+SAME|SAME|LATER\s+THAT|MOMENTS?|SECONDS?|MINUTES?|HOURS?|HALF\s+AN\s+HOUR|AN\s+HOUR|A\s+(?:MOMENT|FEW\s+(?:SECONDS?|MINUTES?|HOURS?|DAYS?|WEEKS?|MONTHS?|YEARS?))|(?:ONE|TWO|THREE|FOUR|FIVE|SIX|SEVEN|EIGHT|NINE|TEN|ELEVEN|TWELVE|\d+)\s+(?:SECONDS?|MINUTES?|HOURS?|DAYS?|WEEKS?|MONTHS?|YEARS?))\s+){0,2}"
    r"(?:DAY|NIGHT|DAYTIME|NIGHTTIME|MORNING|AFTERNOON|EVENING|DAWN|DUSK|MIDNIGHT|NOON|HIGH\s+NOON|SUNRISE|SUNSET|TWILIGHT|MAGIC\s+HOUR|PRE[\s\-]?DAWN|CONTINUOUS|CONT(?:'|\u2019)?D|LATER|EARLIER|SAME(?:\s+TIME)?|SIMULTANEOUS(?:LY)?|FLASHBACK|FLASH[\s\-]?FORWARD|PRESENT|NOW|THEN|DREAM(?:\s+SEQUENCE)?|UNSPECIFIED|UNKNOWN)"
    r"(?:\s*/\s*(?:DAY|NIGHT|DAWN|DUSK|MORNING|AFTERNOON|EVENING|CONTINUOUS|LATER|SAME(?:\s+TIME)?))*"
    r"(?:\s*\([^)]*\))?$",
  );

  static final RegExp _shotHeadingRegex = RegExp(
    r'^(?:(?:A\s+)?(?:NEW|ANOTHER|WIDE|TIGHT|HIGH|LOW|REVERSE|ALT(?:ERNATE)?|DIFFERENT|SAME)\s+ANGLE|ANGLE(?:\s+ON)?|CLOSE(?:\s*[-–—]?\s*UP|\s+ON)?|EXTREME\s+CLOSE(?:\s*[-–—]?\s*UP)?|E\.?C\.?U\.?|C\.?U\.?|M\.?S\.?|L\.?S\.?|W\.?S\.?|O\.?T\.?S\.?|OVER\s+THE\s+SHOULDER|P\.?O\.?V\.?|INSERT(?:\s+CUT)?|CUTAWAY|FAVORING|TRACKING(?:\s+SHOT)?|PULL\s+BACK|PUSH\s+IN|PAN\s+(?:TO|ACROSS|UP|DOWN)|TILT\s+(?:UP|DOWN)|CRANE\s+(?:UP|DOWN)|ZOOM\s+(?:IN|OUT)|REVEAL|ESTABLISHING|BACK\s+TO(?:\s+SCENE)?|RESUME|END\s+MONTAGE|END\s+FLASHBACK|END\s+DREAM|INTERCUT(?:\s+WITH)?|SERIES\s+OF\s+SHOTS|MONTAGE)(?:\s|[-–—:]|$)',
  );

  static ({String intExt, String location, String timeOfDay}) _parseSceneHeading(
    String rawHeading,
  ) {
    var body = rawHeading.trim().toUpperCase();
    body = body.replaceAll(RegExp(r'\s*#[^#]+#\s*$'), '').trim();

    var intExt = '';
    final prefixMatch = RegExp(
      r'^(INT\.?\s*/\s*EXT\.?|EXT\.?\s*/\s*INT\.?|I\s*/\s*E\.?|INT\.?|EXT\.?|EST\.?)\s+',
    ).firstMatch(body);
    if (prefixMatch != null) {
      final rawPrefix = prefixMatch.group(1)!.replaceAll(RegExp(r'\s+'), '');
      intExt = switch (rawPrefix) {
        'INT' || 'INT.' => 'INT.',
        'EXT' || 'EXT.' => 'EXT.',
        'EST' || 'EST.' => 'EST.',
        'INT/EXT' ||
        'INT./EXT' ||
        'INT/EXT.' ||
        'INT./EXT.' ||
        'I/E' ||
        'I/E.' =>
          'INT./EXT.',
        'EXT/INT' || 'EXT./INT' || 'EXT/INT.' || 'EXT./INT.' => 'EXT./INT.',
        _ => rawPrefix,
      };
      body = body
          .substring(prefixMatch.end)
          .replaceFirst(RegExp(r'^[-–—]+\s*'), '')
          .trim();
    }

    var timeOfDay = '';
    var location = body;
    final dashMatch = RegExp(r'\s+[-–—]\s+([^–—\-]+)$').firstMatch(body);
    if (dashMatch != null) {
      final candidate = dashMatch
          .group(1)!
          .replaceFirst(RegExp(r'[.:]+$'), '')
          .trim();
      if (_timeOfDayRegex.hasMatch(candidate)) {
        timeOfDay = candidate;
        location = body.substring(0, dashMatch.start).trim();
      }
    }

    if (intExt.isEmpty) {
      final normalizedLoc =
          location.replaceFirst(RegExp(r'[.:]+$'), '').trim();
      if (_shotHeadingRegex.hasMatch(normalizedLoc)) {
        location = '';
      } else if (timeOfDay.isEmpty &&
          _timeOfDayRegex.hasMatch(normalizedLoc)) {
        timeOfDay = normalizedLoc;
        location = '';
      }
    }

    return (intExt: intExt, location: location, timeOfDay: timeOfDay);
  }

  static String _escapeCsvCell(String raw) {
    if (raw.contains(',') ||
        raw.contains('"') ||
        raw.contains('\n') ||
        raw.contains('\r')) {
      return '"${raw.replaceAll('"', '""')}"';
    }
    return raw;
  }

  static String formatTodayShortDate([DateTime? now]) {
    final dt = now ?? DateTime.now();
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final yy = (dt.year % 100).toString().padLeft(2, '0');
    return '$mm/$dd/$yy';
  }

  static List<ScreenplayElement> clearRevisionMarks(
    List<ScreenplayElement> elements,
  ) {
    return [
      for (final el in elements)
        el.hasRevisions || el.revisionColorKey != null
            ? el.copyWith(clearRevision: true)
            : el,
    ];
  }

  static Set<int> computeRevisedLineIndices({
    required String oldText,
    required String newText,
    required int maxChars,
    Set<int> existingRevised = const <int>{},
  }) {
    final oldLines = WgaPaginator.wrapText(oldText, maxChars);
    final newLines = WgaPaginator.wrapText(newText, maxChars);
    if (newLines.isEmpty) return const <int>{};

    int prefix = 0;
    while (prefix < oldLines.length &&
        prefix < newLines.length &&
        oldLines[prefix] == newLines[prefix]) {
      prefix++;
    }

    int oldSuffix = oldLines.length - 1;
    int newSuffix = newLines.length - 1;
    while (oldSuffix >= prefix &&
        newSuffix >= prefix &&
        oldLines[oldSuffix] == newLines[newSuffix]) {
      oldSuffix--;
      newSuffix--;
    }

    final result = <int>{};
    for (final idx in existingRevised) {
      if (idx >= 0 && idx < prefix) {
        result.add(idx);
      } else if (idx > oldSuffix) {
        final shifted = idx + (newLines.length - oldLines.length);
        if (shifted >= 0 && shifted < newLines.length) {
          result.add(shifted);
        }
      }
    }

    if (prefix <= newSuffix) {
      for (int i = prefix; i <= newSuffix; i++) {
        result.add(i);
      }
    } else if (oldLines.length != newLines.length) {
      final anchor = prefix.clamp(0, newLines.length - 1);
      result.add(anchor);
    }

    return result;
  }

  static Map<String, String> buildLockedPageAnchors(
    PaginationResult pagination,
  ) {
    final anchors = <String, String>{};
    for (final page in pagination.pages) {
      for (final line in page.lines) {
        final id = line.elementId;
        if (id != null && id.isNotEmpty && !line.isContinuationMarker) {
          anchors.putIfAbsent(id, () => page.pageLabel);
          break;
        }
      }
    }
    return anchors;
  }
}

enum ScriptHealthKind {
  headingTypo,
  headingDash,
  emptyScene,
  castSimilarity,
}

class ScriptHealthIssue {
  const ScriptHealthIssue({
    required this.kind,
    required this.page,
    required this.message,
    this.detail,
  });

  final ScriptHealthKind kind;
  final int page;
  final String message;
  final String? detail;
}
