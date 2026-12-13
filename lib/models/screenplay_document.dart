import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'screenplay_element.dart';
import 'title_page_metadata.dart';

@immutable
class ScreenplayDocument {
  const ScreenplayDocument({
    required this.id,
    this.filePath,
    this.titlePage = const TitlePageMetadata(),
    this.elements = const [],
    this.isDirty = false,
    this.lastModified,
  });

  final String id;
  final String? filePath;
  final TitlePageMetadata titlePage;
  final List<ScreenplayElement> elements;
  final bool isDirty;
  final DateTime? lastModified;

  String get displayTitle {
    final metaTitle = titlePage.title.trim();
    if (metaTitle.isNotEmpty) return metaTitle;
    if (filePath != null && filePath!.trim().isNotEmpty) {
      return p.basenameWithoutExtension(filePath!);
    }
    return 'Untitled Screenplay';
  }

  String get fileName {
    if (filePath != null && filePath!.trim().isNotEmpty) {
      return p.basename(filePath!);
    }
    return 'untitled.fountain';
  }

  factory ScreenplayDocument.blank({
    required String id,
    String? filePath,
    String title = '',
  }) {
    return ScreenplayDocument(
      id: id,
      filePath: filePath,
      titlePage: TitlePageMetadata(title: title),
      elements: const [
        ScreenplayElement(
          id: 'el_0',
          type: ScreenplayElementType.transition,
          text: 'FADE IN:',
        ),
      ],
      isDirty: false,
      lastModified: DateTime.now(),
    );
  }

  ScreenplayDocument copyWith({
    String? id,
    String? filePath,
    TitlePageMetadata? titlePage,
    List<ScreenplayElement>? elements,
    bool? isDirty,
    DateTime? lastModified,
  }) {
    return ScreenplayDocument(
      id: id ?? this.id,
      filePath: filePath ?? this.filePath,
      titlePage: titlePage ?? this.titlePage,
      elements: elements ?? this.elements,
      isDirty: isDirty ?? this.isDirty,
      lastModified: lastModified ?? this.lastModified,
    );
  }
}
