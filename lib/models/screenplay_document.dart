import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'screenplay_element.dart';
import 'title_page_metadata.dart';

enum ScreenplayPaperSize {
  usLetter(
    storageKey: 'letter',
    label: 'US Letter',
    pdfSubtitle: 'US Letter • 12pt Courier Prime',
    pageWidthPt: 612.0,
    pageHeightPt: 792.0,
    linesPerPage: 55,
    bottomMarginPt: 60.0,
    rightMarginDeltaPt: 0.0,
    editorRightSceneNumberPt: 36.0,
    editorRevisionMarkPt: 54.0,
    pdfRightSceneNumberPt: 36.0,
    pdfRevisionMarkPt: 20.0,
    fdxWidthIn: '8.50',
    fdxHeightIn: '11.00',
  ),
  a4(
    storageKey: 'a4',
    label: 'A4',
    pdfSubtitle: 'A4 (210×297 mm) • 12pt Courier Prime',
    pageWidthPt: 595.28,
    pageHeightPt: 841.89,
    linesPerPage: 58,
    bottomMarginPt: 72.0,
    rightMarginDeltaPt: 16.72,
    editorRightSceneNumberPt: 20.0,
    editorRevisionMarkPt: 8.0,
    pdfRightSceneNumberPt: 20.0,
    pdfRevisionMarkPt: 8.0,
    fdxWidthIn: '8.27',
    fdxHeightIn: '11.69',
  );

  const ScreenplayPaperSize({
    required this.storageKey,
    required this.label,
    required this.pdfSubtitle,
    required this.pageWidthPt,
    required this.pageHeightPt,
    required this.linesPerPage,
    required this.bottomMarginPt,
    required this.rightMarginDeltaPt,
    required this.editorRightSceneNumberPt,
    required this.editorRevisionMarkPt,
    required this.pdfRightSceneNumberPt,
    required this.pdfRevisionMarkPt,
    required this.fdxWidthIn,
    required this.fdxHeightIn,
  });

  final String storageKey;
  final String label;
  final String pdfSubtitle;
  final double pageWidthPt;
  final double pageHeightPt;
  final int linesPerPage;
  final double bottomMarginPt;
  final double rightMarginDeltaPt;
  final double editorRightSceneNumberPt;
  final double editorRevisionMarkPt;
  final double pdfRightSceneNumberPt;
  final double pdfRevisionMarkPt;
  final String fdxWidthIn;
  final String fdxHeightIn;

  double get rightMarginDeltaIn => rightMarginDeltaPt / 72.0;
  double get rightMarginPt => 72.0 - rightMarginDeltaPt;

  static ScreenplayPaperSize fromStorageKey(String? raw) {
    final clean = raw?.trim().toLowerCase() ?? '';
    if (clean == 'a4' || clean == 'iso_a4' || clean == 'iso-a4') {
      return ScreenplayPaperSize.a4;
    }
    return ScreenplayPaperSize.usLetter;
  }

  static ScreenplayPaperSize fromFdxDimensions({
    required String? widthIn,
    required String? heightIn,
  }) {
    final w = double.tryParse(widthIn?.trim() ?? '');
    final h = double.tryParse(heightIn?.trim() ?? '');
    if (w != null && h != null && w <= 8.4 && h >= 11.3) {
      return ScreenplayPaperSize.a4;
    }
    return ScreenplayPaperSize.usLetter;
  }
}

@immutable
class ScreenplayDocument {
  const ScreenplayDocument({
    required this.id,
    this.filePath,
    this.titlePage = const TitlePageMetadata(),
    this.elements = const [],
    this.isDirty = false,
    this.lastModified,
    this.lockedPageAnchors = const <String, String>{},
    this.activeRevisionKey = 'white',
    this.revisionDate = '',
    this.paperSize = ScreenplayPaperSize.usLetter,
  });

  final String id;
  final String? filePath;
  final TitlePageMetadata titlePage;
  final List<ScreenplayElement> elements;
  final bool isDirty;
  final DateTime? lastModified;

  /// Maps element ID -> locked page label (e.g. "14") when page locking is on.
  final Map<String, String> lockedPageAnchors;

  /// Active WgaRevisionColor enum key (e.g. "white", "blue", "pink").
  final String activeRevisionKey;

  /// Active revision issue date (e.g. "12/15/26").
  final String revisionDate;

  /// Page layout format (US Letter default for Hollywood/WGA, A4 optional).
  final ScreenplayPaperSize paperSize;

  bool get hasLockedPages => lockedPageAnchors.isNotEmpty;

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
    Map<String, String>? lockedPageAnchors,
    String? activeRevisionKey,
    String? revisionDate,
    ScreenplayPaperSize? paperSize,
  }) {
    return ScreenplayDocument(
      id: id ?? this.id,
      filePath: filePath ?? this.filePath,
      titlePage: titlePage ?? this.titlePage,
      elements: elements ?? this.elements,
      isDirty: isDirty ?? this.isDirty,
      lastModified: lastModified ?? this.lastModified,
      lockedPageAnchors: lockedPageAnchors ?? this.lockedPageAnchors,
      activeRevisionKey: activeRevisionKey ?? this.activeRevisionKey,
      revisionDate: revisionDate ?? this.revisionDate,
      paperSize: paperSize ?? this.paperSize,
    );
  }
}
