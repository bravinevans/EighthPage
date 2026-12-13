import 'package:xml/xml.dart';

import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';
import '../models/title_page_metadata.dart';

class FdxCodec {
  static ScreenplayDocument decode({
    required String id,
    required String rawXml,
    String? filePath,
    DateTime? lastModified,
  }) {
    final xmlDoc = XmlDocument.parse(rawXml);
    final root = xmlDoc.rootElement;

    final titlePage = _parseTitlePage(root);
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
        for (final subP in dualEl.findElements('Paragraph')) {
          final subType = (subP.getAttribute('Type') ?? 'Action').trim();
          final subText = _extractParagraphText(subP);
          final mapped = _mapFdxType(subType, subText);
          elements.add(
            ScreenplayElement(
              id: 'el_${counter++}',
              type: mapped,
              text: subText,
              isDualDialogue: mapped == ScreenplayElementType.character,
            ),
          );
        }
        continue;
      }

      final mappedType = _mapFdxType(fdxType, text);
      elements.add(
        ScreenplayElement(
          id: 'el_${counter++}',
          type: mappedType,
          text: text,
          sceneNumber: (sceneNumber != null && sceneNumber.isNotEmpty)
              ? sceneNumber
              : null,
        ),
      );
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
    );
  }

  static String encode(ScreenplayDocument doc) {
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
            for (final el in doc.elements) {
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
              builder.element(
                'Paragraph',
                attributes: attrs,
                nest: () {
                  builder.element(
                    'Text',
                    nest: () {
                      builder.text(el.text);
                    },
                  );
                },
              );
            }
          },
        );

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

    return TitlePageMetadata(
      title: lines.isNotEmpty ? lines[0] : '',
      credit: lines.length > 1 ? lines[1] : 'Written by',
      author: lines.length > 2 ? lines[2] : '',
      draftDate: lines.length > 3 ? lines[3] : '',
      contact: lines.length > 4 ? lines.sublist(4).join('\n') : '',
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
