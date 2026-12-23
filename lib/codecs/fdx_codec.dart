import 'dart:convert';

import 'package:xml/xml.dart';

import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';
import '../models/title_page_metadata.dart';
import '../pagination/wga_paginator.dart';
import '../services/production_tools_service.dart';

class FdxCodec {
  static const String _metaPiTarget = 'eighthpage-state';

  static ScreenplayDocument decode({
    required String id,
    required String rawXml,
    String? filePath,
    DateTime? lastModified,
  }) {
    final xmlDoc = XmlDocument.parse(rawXml);
    final root = xmlDoc.rootElement;

    final titlePage = _parseTitlePage(root);
    final piMeta = _parseStatePi(root);
    final revInfo = _parseRevisionsHeader(root);
    final paperSize = _parsePaperSize(root, piMeta);

    final contentEl = root.getElement('Content');
    final paragraphs = contentEl != null
        ? contentEl.findElements('Paragraph')
        : root.findAllElements('Paragraph');

    final elements = <ScreenplayElement>[];
    int counter = 0;

    for (final p in paragraphs) {
      if (_isInsideTitlePage(p)) continue;

      final fdxType = (p.getAttribute('Type') ?? 'Action').trim();
      final sceneNumber = p.getAttribute('Number')?.trim();
      final dualEl = p.getElement('DualDialogue');
      final text = _extractParagraphText(p);

      if (dualEl != null) {
        int dualCharacterCount = 0;
        for (final subP in dualEl.findElements('Paragraph')) {
          final subType = (subP.getAttribute('Type') ?? 'Action').trim();
          final subText = _extractParagraphText(subP);
          final mapped = _mapFdxType(subType, subText);
          final isSecondSpeaker = mapped == ScreenplayElementType.character &&
              dualCharacterCount > 0;
          if (mapped == ScreenplayElementType.character) {
            dualCharacterCount++;
          }
          final revState = _resolveElementRevision(
            idx: counter,
            type: mapped,
            text: subText,
            paragraph: subP,
            revColorById: revInfo.colorById,
            piMeta: piMeta,
            compactColumn: true,
          );
          elements.add(
            ScreenplayElement(
              id: 'el_${counter++}',
              type: mapped,
              text: subText,
              isDualDialogue: isSecondSpeaker,
              revisionColorKey: revState.colorKey,
              revisedLines: revState.revisedLines,
            ),
          );
        }
        continue;
      }

      final mappedType = _mapFdxType(fdxType, text);
      final revState = _resolveElementRevision(
        idx: counter,
        type: mappedType,
        text: text,
        paragraph: p,
        revColorById: revInfo.colorById,
        piMeta: piMeta,
        compactColumn: false,
      );
      elements.add(
        ScreenplayElement(
          id: 'el_${counter++}',
          type: mappedType,
          text: text,
          sceneNumber: (sceneNumber != null && sceneNumber.isNotEmpty)
              ? sceneNumber
              : null,
          revisionColorKey: revState.colorKey,
          revisedLines: revState.revisedLines,
        ),
      );
    }

    final lockedPageAnchors = <String, String>{};
    if (piMeta != null && elements.isNotEmpty) {
      final rawLocks = piMeta['locks'];
      if (rawLocks is List) {
        for (final item in rawLocks) {
          if (item is! Map) continue;
          final idx = item['idx'];
          final page = item['page'];
          final hash = item['h'];
          if (idx is! int ||
              idx < 0 ||
              idx >= elements.length ||
              page is! String ||
              page.trim().isEmpty ||
              hash is! String) {
            continue;
          }
          if (_elementHash(elements[idx].type, elements[idx].text) == hash) {
            lockedPageAnchors[elements[idx].id] = page.trim();
          }
        }
      }
    }

    String activeRevisionKey = revInfo.activeRevisionKey;
    String revisionDate = revInfo.revisionDate;
    if (!revInfo.hasRevisionsElement && piMeta != null) {
      final piActive = piMeta['activeRevisionKey'];
      final piDate = piMeta['revisionDate'];
      if (piActive is String && piActive.trim().isNotEmpty) {
        activeRevisionKey =
            WgaRevisionColor.fromStorageKey(piActive.trim()).name;
      }
      if (piDate is String) {
        revisionDate = piDate.trim();
      }
    } else if (revisionDate.isEmpty &&
        piMeta != null &&
        piMeta['activeRevisionKey'] == activeRevisionKey &&
        piMeta['revisionDate'] is String) {
      revisionDate = (piMeta['revisionDate'] as String).trim();
    }

    return ScreenplayDocument(
      id: id,
      filePath: filePath,
      titlePage: titlePage,
      elements: elements.isEmpty
          ? const [
              ScreenplayElement(
                id: 'el_0',
                type: ScreenplayElementType.transition,
                text: 'FADE IN:',
              ),
            ]
          : elements,
      isDirty: false,
      lastModified: lastModified,
      lockedPageAnchors: lockedPageAnchors,
      activeRevisionKey: activeRevisionKey,
      revisionDate: revisionDate,
      paperSize: paperSize,
    );
  }

  static String encode(ScreenplayDocument doc) {
    final activeColor = WgaRevisionColor.fromStorageKey(doc.activeRevisionKey);
    final revDate = doc.revisionDate.trim();

    final usedColors = <WgaRevisionColor>{};
    if (activeColor != WgaRevisionColor.white) {
      usedColors.add(activeColor);
    }
    for (final el in doc.elements) {
      if (el.hasRevisions) {
        final c = WgaRevisionColor.fromStorageKey(el.revisionColorKey);
        if (c != WgaRevisionColor.white) {
          usedColors.add(c);
        }
      }
    }
    final orderedColors = usedColors.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    final revIdByColor = <WgaRevisionColor, String>{};
    for (int r = 0; r < orderedColors.length; r++) {
      revIdByColor[orderedColors[r]] = '${r + 1}';
    }

    final lockEntries = <Object>[];
    final lineEntries = <Object>[];
    for (int idx = 0; idx < doc.elements.length; idx++) {
      final el = doc.elements[idx];
      final lockedLabel = doc.lockedPageAnchors[el.id];
      if (lockedLabel != null && lockedLabel.trim().isNotEmpty) {
        lockEntries.add({
          'idx': idx,
          'page': lockedLabel.trim(),
          'h': _elementHash(el.type, el.text),
        });
      }
      if (el.hasRevisions) {
        final sortedLines = el.revisedLines.toList()..sort();
        lineEntries.add({
          'idx': idx,
          'color': WgaRevisionColor.fromStorageKey(el.revisionColorKey).name,
          'l': sortedLines,
          'h': _elementHash(el.type, el.text),
        });
      }
    }

    final shouldWriteStatePi = lockEntries.isNotEmpty ||
        lineEntries.isNotEmpty ||
        activeColor != WgaRevisionColor.white ||
        revDate.isNotEmpty ||
        doc.paperSize != ScreenplayPaperSize.usLetter;

    final builder = XmlBuilder();
    builder.processing('xml', 'version="1.0" encoding="UTF-8" standalone="no"');
    builder.element(
      'FinalDraft',
      attributes: const {
        'DocumentType': 'Script',
        'Template': 'No',
        'Version': '5',
      },
      nest: () {
        builder.element(
          'Content',
          nest: () {
            int blockEnd(int charIdx) {
              int end = charIdx + 1;
              while (end < doc.elements.length &&
                  (doc.elements[end].type == ScreenplayElementType.dialogue ||
                      doc.elements[end].type ==
                          ScreenplayElementType.parenthetical)) {
                end++;
              }
              return end;
            }

            void writeParagraph(ScreenplayElement el) {
              final attrs = <String, String>{
                'Type': _toFdxType(el.type),
              };
              if (el.type == ScreenplayElementType.sceneHeading &&
                  el.sceneNumber != null &&
                  el.sceneNumber!.trim().isNotEmpty) {
                attrs['Number'] = el.sceneNumber!.trim();
              }
              if (el.type == ScreenplayElementType.centered) {
                attrs['Alignment'] = 'Center';
              }
              final revId = el.hasRevisions
                  ? revIdByColor[
                      WgaRevisionColor.fromStorageKey(el.revisionColorKey)]
                  : null;
              final textAttrs = <String, String>{};
              if (revId != null) {
                textAttrs['RevisionID'] = revId;
              }
              builder.element(
                'Paragraph',
                attributes: attrs,
                nest: () {
                  builder.element(
                    'Text',
                    attributes: textAttrs,
                    nest: () {
                      builder.text(el.text);
                    },
                  );
                },
              );
            }

            int i = 0;
            while (i < doc.elements.length) {
              final el = doc.elements[i];
              if (el.type == ScreenplayElementType.character &&
                  !el.isDualDialogue) {
                final leftEnd = blockEnd(i);
                if (leftEnd < doc.elements.length &&
                    doc.elements[leftEnd].type ==
                        ScreenplayElementType.character &&
                    doc.elements[leftEnd].isDualDialogue) {
                  final rightEnd = blockEnd(leftEnd);
                  builder.element(
                    'Paragraph',
                    nest: () {
                      builder.element(
                        'DualDialogue',
                        nest: () {
                          for (int k = i; k < rightEnd; k++) {
                            writeParagraph(doc.elements[k]);
                          }
                        },
                      );
                    },
                  );
                  i = rightEnd;
                  continue;
                }
              }
              writeParagraph(el);
              i++;
            }
          },
        );

        if (orderedColors.isNotEmpty) {
          final activeSetId = activeColor != WgaRevisionColor.white
              ? (revIdByColor[activeColor] ?? '1')
              : '1';
          builder.element(
            'Revisions',
            attributes: {
              'ActiveSet': activeSetId,
              'Location': '7.75',
              'RevisionMode':
                  activeColor != WgaRevisionColor.white ? 'Yes' : 'No',
              'RevisionsShown': 'All',
              'ShowAllMarks': 'Yes',
              'ShowAllSets': 'Yes',
              'ShowPageColor': 'No',
            },
            nest: () {
              for (final color in orderedColors) {
                final isActive = color == activeColor &&
                    activeColor != WgaRevisionColor.white;
                builder.element(
                  'Revision',
                  attributes: {
                    'Color': _toFdxColor(color.swatchHex),
                    'Full': 'No',
                    'ID': revIdByColor[color]!,
                    'Mark': '*',
                    'Name': _formatFdxRevisionName(
                      color,
                      isActive ? revDate : '',
                    ),
                    'PageLength': '60',
                    'Style': '',
                  },
                );
              }
            },
          );
        }

        builder.element(
          'PageLayout',
          attributes: {
            'BackgroundColor': '#FFFFFFFFFFFF',
            'BottomMargin': doc.paperSize.bottomMarginPt.round().toString(),
            'BreakDialogueAndActionAtSentences': 'Yes',
            'DocumentLeading': 'Normal',
            'FooterMargin': '36',
            'ForegroundColor': '#000000000000',
            'HeaderMargin': '36',
            'InvisiblesColor': '#A0A0A0A0A0A0',
            'TopMargin': '72',
            'UsesSmartQuotes': 'Yes',
          },
          nest: () {
            builder.element(
              'PageSize',
              attributes: {
                'Height': doc.paperSize.fdxHeightIn,
                'Width': doc.paperSize.fdxWidthIn,
              },
            );
          },
        );

        if (shouldWriteStatePi) {
          final payload = <String, dynamic>{
            'v': 1,
            'activeRevisionKey': activeColor.name,
            if (revDate.isNotEmpty) 'revisionDate': revDate,
            if (lockEntries.isNotEmpty) 'locks': lockEntries,
            if (lineEntries.isNotEmpty) 'lines': lineEntries,
            if (doc.paperSize != ScreenplayPaperSize.usLetter)
              'paperSize': doc.paperSize.storageKey,
          };
          builder.processing(
            _metaPiTarget,
            base64Url.encode(utf8.encode(jsonEncode(payload))),
          );
        }

        if (doc.titlePage.hasAnyContent) {
          builder.element(
            'TitlePage',
            nest: () {
              builder.element(
                'Content',
                nest: () {
                  void addTitleLine(String text, {String align = 'Center'}) {
                    if (text.trim().isEmpty) return;
                    builder.element(
                      'Paragraph',
                      attributes: {'Alignment': align},
                      nest: () {
                        builder.element('Text', nest: () => builder.text(text));
                      },
                    );
                  }

                  addTitleLine(doc.titlePage.title.toUpperCase());
                  addTitleLine(doc.titlePage.credit);
                  addTitleLine(doc.titlePage.author);
                  addTitleLine(doc.titlePage.source);
                  addTitleLine(doc.titlePage.draftDate, align: 'Left');
                  addTitleLine(doc.titlePage.contact, align: 'Left');
                  addTitleLine(doc.titlePage.copyright, align: 'Left');
                },
              );
            },
          );
        }
      },
    );

    return '${builder.buildDocument().toXmlString(pretty: true)}\n';
  }

  static ({
    bool hasRevisionsElement,
    String activeRevisionKey,
    String revisionDate,
    Map<String, WgaRevisionColor> colorById,
  }) _parseRevisionsHeader(XmlElement root) {
    final revEl = root.getElement('Revisions');
    if (revEl == null) {
      return (
        hasRevisionsElement: false,
        activeRevisionKey: 'white',
        revisionDate: '',
        colorById: const <String, WgaRevisionColor>{},
      );
    }

    final colorById = <String, WgaRevisionColor>{};
    final nameById = <String, String>{};
    for (final item in revEl.findElements('Revision')) {
      final revId = item.getAttribute('ID')?.trim() ?? '';
      if (revId.isEmpty) continue;
      final rawName = item.getAttribute('Name')?.trim() ?? '';
      final rawColor = item.getAttribute('Color')?.trim() ?? '';
      nameById[revId] = rawName;
      colorById[revId] = _matchRevisionColor(rawName, rawColor);
    }

    final revMode = (revEl.getAttribute('RevisionMode') ?? '').trim().toLowerCase();
    final activeSet = (revEl.getAttribute('ActiveSet') ?? '').trim();
    if (revMode == 'no' || activeSet.isEmpty) {
      return (
        hasRevisionsElement: true,
        activeRevisionKey: 'white',
        revisionDate: '',
        colorById: colorById,
      );
    }

    final activeColor = colorById[activeSet] ?? WgaRevisionColor.white;
    final activeName = nameById[activeSet] ?? '';
    final dateMatch = RegExp(r'\(([^()]+)\)').firstMatch(activeName);
    final revisionDate = dateMatch?.group(1)?.trim() ?? '';

    return (
      hasRevisionsElement: true,
      activeRevisionKey: activeColor.name,
      revisionDate: revisionDate,
      colorById: colorById,
    );
  }

  static ({String? colorKey, Set<int> revisedLines}) _resolveElementRevision({
    required int idx,
    required ScreenplayElementType type,
    required String text,
    required XmlElement paragraph,
    required Map<String, WgaRevisionColor> revColorById,
    required Map<String, dynamic>? piMeta,
    required bool compactColumn,
  }) {
    final hash = _elementHash(type, text);
    if (piMeta != null && piMeta['lines'] is List) {
      for (final item in piMeta['lines'] as List) {
        if (item is! Map) continue;
        if (item['idx'] == idx && item['h'] == hash) {
          final rawColor = item['color'];
          final rawLines = item['l'];
          if (rawColor is String && rawLines is List) {
            final color = WgaRevisionColor.fromStorageKey(rawColor);
            final lines =
                rawLines.whereType<num>().map((n) => n.toInt()).toSet();
            if (color != WgaRevisionColor.white && lines.isNotEmpty) {
              return (colorKey: color.name, revisedLines: lines);
            }
          }
        }
      }
    }

    final revId = _extractParagraphRevisionId(paragraph);
    if (revId == null) {
      return (colorKey: null, revisedLines: const <int>{});
    }
    final color = revColorById[revId];
    if (color == null || color == WgaRevisionColor.white) {
      return (colorKey: null, revisedLines: const <int>{});
    }
    final maxChars = WgaPaginator.maxCharsForType(
      type,
      compactColumn: compactColumn,
      text: text,
    );
    final wrappedCount = WgaPaginator.wrapText(text, maxChars).length;
    final lineCount = wrappedCount < 1 ? 1 : wrappedCount;
    return (
      colorKey: color.name,
      revisedLines: {for (int li = 0; li < lineCount; li++) li},
    );
  }

  static String? _extractParagraphRevisionId(XmlElement p) {
    String? bestId;
    int? bestNum;
    for (final t in p.findElements('Text')) {
      final candidate = t.getAttribute('RevisionID')?.trim() ?? '';
      if (candidate.isEmpty || candidate == '0') continue;
      final parsed = int.tryParse(candidate);
      if (bestId == null) {
        bestId = candidate;
        bestNum = parsed;
      } else if (parsed != null && (bestNum == null || parsed > bestNum)) {
        bestId = candidate;
        bestNum = parsed;
      } else if (bestNum == null && parsed == null) {
        bestId = candidate;
      }
    }
    if (bestId != null) return bestId;
    final pAttr = p.getAttribute('RevisionID')?.trim() ?? '';
    return (pAttr.isNotEmpty && pAttr != '0') ? pAttr : null;
  }

  static ScreenplayPaperSize _parsePaperSize(
    XmlElement root,
    Map<String, dynamic>? piMeta,
  ) {
    final pageLayout = root.getElement('PageLayout');
    final pageSizeEl = pageLayout?.getElement('PageSize');
    if (pageSizeEl != null) {
      return ScreenplayPaperSize.fromFdxDimensions(
        widthIn: pageSizeEl.getAttribute('Width'),
        heightIn: pageSizeEl.getAttribute('Height'),
      );
    }
    final piSize = piMeta?['paperSize'];
    if (piSize is String && piSize.trim().isNotEmpty) {
      return ScreenplayPaperSize.fromStorageKey(piSize);
    }
    return ScreenplayPaperSize.usLetter;
  }

  static Map<String, dynamic>? _parseStatePi(XmlElement root) {
    for (final node in root.children) {
      if (node is XmlProcessing && node.target == _metaPiTarget) {
        try {
          final decoded = utf8.decode(base64Url.decode(node.value.trim()));
          final parsed = jsonDecode(decoded);
          if (parsed is Map<String, dynamic>) return parsed;
        } catch (_) {
          return null;
        }
      }
    }
    return null;
  }

  static String _formatFdxRevisionName(WgaRevisionColor color, String revDate) {
    final shortName = color.label.replaceFirst(RegExp(r'\s+Revision$'), ' Rev.');
    if (revDate.isEmpty) return color.label;
    return '$shortName ($revDate)';
  }

  static String _toFdxColor(int argb) {
    String ch(int shift) =>
        (((argb >> shift) & 0xFF) * 0x101)
            .toRadixString(16)
            .padLeft(4, '0')
            .toUpperCase();
    return '#${ch(16)}${ch(8)}${ch(0)}';
  }

  static WgaRevisionColor _matchRevisionColor(String rawName, String rawHex) {
    final byName = _matchColorByName(rawName);
    if (byName != null) return byName;
    final byHex = _matchColorByHex(rawHex);
    if (byHex != null) return byHex;
    return WgaRevisionColor.white;
  }

  static WgaRevisionColor? _matchColorByName(String rawName) {
    if (rawName.trim().isEmpty) return null;
    var cleaned = rawName
        .replaceAll(RegExp(r'\([^()]*\)'), ' ')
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
    if (cleaned.isEmpty) return null;

    bool isSecond = false;
    final secondPrefix = RegExp(r'^(?:2nd|second|double)[\s\-]+');
    if (secondPrefix.hasMatch(cleaned)) {
      isSecond = true;
      cleaned = cleaned.replaceFirst(secondPrefix, '').trim();
    }

    if (isSecond) {
      return switch (cleaned) {
        'blue' => WgaRevisionColor.secondBlue,
        'pink' => WgaRevisionColor.secondPink,
        'yellow' => WgaRevisionColor.secondYellow,
        'green' => WgaRevisionColor.secondGreen,
        'goldenrod' => WgaRevisionColor.secondGoldenrod,
        _ => null,
      };
    }

    for (final c in WgaRevisionColor.values) {
      if (c.name.toLowerCase() == cleaned) return c;
    }
    return null;
  }

  static WgaRevisionColor? _matchColorByHex(String rawHex) {
    final clean = rawHex.trim().replaceFirst('#', '');
    int r;
    int g;
    int b;
    try {
      if (clean.length == 12) {
        r = int.parse(clean.substring(0, 2), radix: 16);
        g = int.parse(clean.substring(4, 6), radix: 16);
        b = int.parse(clean.substring(8, 10), radix: 16);
      } else if (clean.length == 6) {
        r = int.parse(clean.substring(0, 2), radix: 16);
        g = int.parse(clean.substring(2, 4), radix: 16);
        b = int.parse(clean.substring(4, 6), radix: 16);
      } else {
        return null;
      }
    } catch (_) {
      return null;
    }

    final whiteDist = (r - 255) * (r - 255) + (g - 255) * (g - 255) + (b - 255) * (b - 255);
    if (whiteDist < 900) return WgaRevisionColor.white;

    WgaRevisionColor? best;
    int bestDist = 1 << 30;
    for (final c in WgaRevisionColor.values) {
      if (c == WgaRevisionColor.white || c.name.startsWith('second')) continue;
      final cr = (c.swatchHex >> 16) & 0xFF;
      final cg = (c.swatchHex >> 8) & 0xFF;
      final cb = c.swatchHex & 0xFF;
      final dist = (r - cr) * (r - cr) + (g - cg) * (g - cg) + (b - cb) * (b - cb);
      if (dist < bestDist) {
        bestDist = dist;
        best = c;
      }
    }
    return best;
  }

  static String _elementHash(ScreenplayElementType type, String text) {
    final input = '${type.name}|$text';
    int hash = 0x811c9dc5;
    for (final unit in utf8.encode(input)) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  static bool _isInsideTitlePage(XmlElement node) {
    XmlNode? curr = node.parent;
    while (curr != null) {
      if (curr is XmlElement && curr.name.local == 'TitlePage') {
        return true;
      }
      curr = curr.parent;
    }
    return false;
  }

  static String _extractParagraphText(XmlElement p) {
    final texts = p.findElements('Text').map((t) => t.innerText).join('');
    if (texts.isNotEmpty) return texts;
    return p.innerText.trim();
  }

  static TitlePageMetadata _parseTitlePage(XmlElement root) {
    final tp = root.getElement('TitlePage');
    if (tp == null) return const TitlePageMetadata();
    final lines = tp
        .findAllElements('Paragraph')
        .map(_extractParagraphText)
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (lines.isEmpty) return const TitlePageMetadata();

    String source = '';
    String draftDate = '';
    String copyright = '';
    final contactLines = <String>[];

    for (final line in lines.skip(3)) {
      final lower = line.toLowerCase();
      final isCopyright = line.contains('©') || lower.contains('copyright');
      final isDraft = RegExp(
        r'\b(?:draft|rev\.?|revision|revised)\b|\d{1,2}/\d{1,2}/\d{2,4}|\b20\d{2}\b',
        caseSensitive: false,
      ).hasMatch(line);
      final isContact = line.contains('@') ||
          RegExp(r'\+?\d[\d\s\-\(\)]{6,}\d').hasMatch(line) ||
          RegExp(r'\b(?:email|tel|phone|cell|fax|street|ave|road|box)\b', caseSensitive: false).hasMatch(line);

      if (copyright.isEmpty && isCopyright) {
        copyright = line;
      } else if (draftDate.isEmpty && isDraft && !isContact) {
        draftDate = line;
      } else if (isContact) {
        contactLines.add(line);
      } else if (source.isEmpty && draftDate.isEmpty && copyright.isEmpty && contactLines.isEmpty) {
        source = line;
      } else {
        contactLines.add(line);
      }
    }

    return TitlePageMetadata(
      title: lines.isNotEmpty ? lines[0] : '',
      credit: lines.length > 1 ? lines[1] : 'Written by',
      author: lines.length > 2 ? lines[2] : '',
      source: source,
      draftDate: draftDate,
      contact: contactLines.join('\n'),
      copyright: copyright,
    );
  }

  static ScreenplayElementType _mapFdxType(String fdxType, String text) {
    switch (fdxType.toLowerCase()) {
      case 'scene heading':
      case 'shot':
        return ScreenplayElementType.sceneHeading;
      case 'character':
        return ScreenplayElementType.character;
      case 'parenthetical':
        return ScreenplayElementType.parenthetical;
      case 'dialogue':
        return ScreenplayElementType.dialogue;
      case 'transition':
        return ScreenplayElementType.transition;
      case 'lyrics':
      case 'lyric':
        return ScreenplayElementType.lyric;
      case 'general':
        if (text.trim().toUpperCase() == 'FADE IN:') {
          return ScreenplayElementType.transition;
        }
        return ScreenplayElementType.action;
      case 'action':
      default:
        return ScreenplayElementType.action;
    }
  }

  static String _toFdxType(ScreenplayElementType type) {
    switch (type) {
      case ScreenplayElementType.sceneHeading:
        return 'Scene Heading';
      case ScreenplayElementType.action:
        return 'Action';
      case ScreenplayElementType.character:
        return 'Character';
      case ScreenplayElementType.parenthetical:
        return 'Parenthetical';
      case ScreenplayElementType.dialogue:
        return 'Dialogue';
      case ScreenplayElementType.transition:
        return 'Transition';
      case ScreenplayElementType.lyric:
        return 'Lyrics';
      case ScreenplayElementType.centered:
      case ScreenplayElementType.section:
      case ScreenplayElementType.synopsis:
      case ScreenplayElementType.pageBreak:
        return 'General';
    }
  }
}
