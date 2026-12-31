import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/screenplay_document.dart';
import '../models/screenplay_element.dart';
import '../pagination/wga_paginator.dart';
import '../services/production_tools_service.dart';

class WgaPdfExportOptions {
  const WgaPdfExportOptions({
    this.includeTitlePage = true,
    this.showSceneNumbers = false,
    this.watermarkText,
    this.onlyRevisedPages = false,
    this.tintRevisionPages = false,
    this.paperSize,
  });

  final bool includeTitlePage;
  final bool showSceneNumbers;
  final String? watermarkText;
  final bool onlyRevisedPages;
  final bool tintRevisionPages;
  final ScreenplayPaperSize? paperSize;
}

class WgaPdfExporter {
  static Future<pw.ThemeData> _loadCourierPrimeTheme() async {
    try {
      final regular = pw.Font.ttf(
        await rootBundle.load('assets/fonts/CourierPrime-Regular.ttf'),
      );
      final bold = pw.Font.ttf(
        await rootBundle.load('assets/fonts/CourierPrime-Bold.ttf'),
      );
      final italic = pw.Font.ttf(
        await rootBundle.load('assets/fonts/CourierPrime-Italic.ttf'),
      );
      final boldItalic = pw.Font.ttf(
        await rootBundle.load('assets/fonts/CourierPrime-BoldItalic.ttf'),
      );
      return pw.ThemeData.withFont(
        base: regular,
        bold: bold,
        italic: italic,
        boldItalic: boldItalic,
      );
    } catch (_) {
      return pw.ThemeData.withFont(
        base: pw.Font.courier(),
        bold: pw.Font.courierBold(),
        italic: pw.Font.courierOblique(),
        boldItalic: pw.Font.courierBoldOblique(),
      );
    }
  }

  static Future<Uint8List> buildPdfBytes(
    ScreenplayDocument doc, {
    WgaPdfExportOptions options = const WgaPdfExportOptions(),
  }) async {
    final theme = await _loadCourierPrimeTheme();
    final paperSize = options.paperSize ?? doc.paperSize;
    final pageFormat = paperSize == ScreenplayPaperSize.a4
        ? PdfPageFormat.a4
        : PdfPageFormat.letter;
    final pdf = pw.Document(
      title: doc.displayTitle,
      author: doc.titlePage.author,
      creator: 'EighthPage',
      theme: theme,
    );

    final watermark = options.watermarkText?.trim();
    final hasWatermark = watermark != null && watermark.isNotEmpty;
    final watermarkLayer = hasWatermark
        ? await _buildWatermarkLayer(watermark, pageFormat)
        : null;
    final docRevColor = WgaRevisionColor.fromStorageKey(doc.activeRevisionKey);
    final revDate = doc.revisionDate.trim();

    pw.Widget wrapPageDecorations(
      pw.Widget child, {
      PdfColor? paperTint,
    }) {
      pw.Widget current = child;
      if (watermarkLayer != null) {
        current = pw.Stack(
          children: [
            pw.Positioned.fill(
              child: pw.Center(child: watermarkLayer),
            ),
            current,
          ],
        );
      }
      if (paperTint != null) {
        current = pw.Container(
          color: paperTint,
          child: current,
        );
      }
      return current;
    }

    // 1. Optional unnumbered WGA Title Page
    if (!options.onlyRevisedPages &&
        options.includeTitlePage &&
        doc.titlePage.hasAnyContent) {
      final tp = doc.titlePage;
      final bottomLeftLines = <String>[
        if (tp.draftDate.trim().isNotEmpty) tp.draftDate.trim(),
        if (tp.contact.trim().isNotEmpty) tp.contact.trim(),
        if (tp.copyright.trim().isNotEmpty) tp.copyright.trim(),
      ];

      pdf.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: pw.EdgeInsets.zero,
          build: (_) => wrapPageDecorations(
            pw.Padding(
              padding: pw.EdgeInsets.fromLTRB(108, 72, paperSize.rightMarginPt, 72),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  pw.Spacer(flex: 4),
                  if (tp.title.trim().isNotEmpty)
                    pw.Text(
                      tp.title.trim().toUpperCase(),
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  if (tp.credit.trim().isNotEmpty) ...[
                    pw.SizedBox(height: 24),
                    pw.Text(
                      tp.credit.trim(),
                      textAlign: pw.TextAlign.center,
                      style: const pw.TextStyle(fontSize: 12),
                    ),
                  ],
                  if (tp.author.trim().isNotEmpty) ...[
                    pw.SizedBox(height: 12),
                    pw.Text(
                      tp.author.trim(),
                      textAlign: pw.TextAlign.center,
                      style: const pw.TextStyle(fontSize: 12),
                    ),
                  ],
                  if (tp.source.trim().isNotEmpty) ...[
                    pw.SizedBox(height: 24),
                    pw.Text(
                      tp.source.trim(),
                      textAlign: pw.TextAlign.center,
                      style: const pw.TextStyle(fontSize: 12),
                    ),
                  ],
                  pw.Spacer(flex: 5),
                  if (bottomLeftLines.isNotEmpty)
                    pw.Text(
                      bottomLeftLines.join('\n'),
                      textAlign: pw.TextAlign.left,
                      style: const pw.TextStyle(fontSize: 12, lineSpacing: 2),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // 2. Paginated Body (US Letter 55 lines/page or A4 58 lines/page, 12pt Courier Prime)
    final pagination = WgaPaginator.paginate(
      doc.elements,
      lockedPageAnchors: doc.lockedPageAnchors,
      paperSize: paperSize,
    );
    int sceneCounter = 0;

    final pagesToRender = options.onlyRevisedPages
        ? pagination.pages.where((p) => p.hasRevisions).toList()
        : pagination.pages;
    final effectivePages =
        pagesToRender.isEmpty ? pagination.pages : pagesToRender;

    for (final page in effectivePages) {
      // Keep scene numbers accurate across skipped pages when exporting collated revisions
      if (options.onlyRevisedPages) {
        sceneCounter = _countScenesBeforePage(pagination.pages, page.pageNumber);
      }

      final pageRevKey = page.dominantRevisionKey;
      final pageRevColor = pageRevKey != null
          ? WgaRevisionColor.fromStorageKey(pageRevKey)
          : (page.hasRevisions ? docRevColor : WgaRevisionColor.white);
      final isRevisedPage =
          page.hasRevisions && pageRevColor != WgaRevisionColor.white;

      final PdfColor? paperTint =
          (options.tintRevisionPages && isRevisedPage)
              ? PdfColor.fromInt(pageRevColor.paperTintHex)
              : null;

      final headerPrefix = isRevisedPage
          ? (revDate.isNotEmpty
              ? '${pageRevColor.headerTag} ($revDate)   '
              : '${pageRevColor.headerTag}   ')
          : '';
      final showHeader = page.pageNumber >= 2 || isRevisedPage;
      final headerText = '$headerPrefix${page.pageLabel}.';

      pdf.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: pw.EdgeInsets.zero,
          build: (_) {
            final lineWidgets = <pw.Widget>[];
            for (final line in page.lines) {
              String? sceneNumLabel;
              if (line.type == ScreenplayElementType.sceneHeading &&
                  line.text.trim().isNotEmpty) {
                sceneCounter++;
                if (options.showSceneNumbers) {
                  sceneNumLabel = (line.sceneNumber != null &&
                          line.sceneNumber!.trim().isNotEmpty)
                      ? line.sceneNumber!.trim()
                      : '$sceneCounter';
                }
              }

              final align = switch (line.align) {
                PaginatedLineAlign.right => pw.TextAlign.right,
                PaginatedLineAlign.center => pw.TextAlign.center,
                PaginatedLineAlign.left => pw.TextAlign.left,
              };

              final style = pw.TextStyle(
                fontSize: 12,
                fontWeight:
                    line.bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                fontStyle:
                    line.italic ? pw.FontStyle.italic : pw.FontStyle.normal,
              );

              final rightCol = line.dualRightLine;
              final lineHasRevision =
                  line.isRevised || (rightCol?.isRevised ?? false);

              pw.Widget contentWidget;
              if (rightCol != null) {
                final rightAlign = switch (rightCol.align) {
                  PaginatedLineAlign.right => pw.TextAlign.right,
                  PaginatedLineAlign.center => pw.TextAlign.center,
                  PaginatedLineAlign.left => pw.TextAlign.left,
                };
                final rightStyle = pw.TextStyle(
                  fontSize: 12,
                  fontWeight: rightCol.bold
                      ? pw.FontWeight.bold
                      : pw.FontWeight.normal,
                  fontStyle: rightCol.italic
                      ? pw.FontStyle.italic
                      : pw.FontStyle.normal,
                );
                contentWidget = pw.Stack(
                  children: [
                    pw.Padding(
                      padding: pw.EdgeInsets.only(
                        left: line.leftMarginIn * 72.0,
                        right: line.rightMarginIn * 72.0,
                      ),
                      child: pw.SizedBox(
                        width: double.infinity,
                        child: pw.Text(
                          line.text,
                          textAlign: align,
                          maxLines: 1,
                          style: style,
                        ),
                      ),
                    ),
                    pw.Padding(
                      padding: pw.EdgeInsets.only(
                        left: rightCol.leftMarginIn * 72.0,
                        right: rightCol.rightMarginIn * 72.0,
                      ),
                      child: pw.SizedBox(
                        width: double.infinity,
                        child: pw.Text(
                          rightCol.text,
                          textAlign: rightAlign,
                          maxLines: 1,
                          style: rightStyle,
                        ),
                      ),
                    ),
                  ],
                );
              } else {
                contentWidget = pw.Padding(
                  padding: pw.EdgeInsets.only(
                    left: line.leftMarginIn * 72.0,
                    right: line.rightMarginIn * 72.0,
                  ),
                  child: pw.SizedBox(
                    width: double.infinity,
                    child: pw.Text(
                      line.text,
                      textAlign: align,
                      maxLines: 1,
                      style: style,
                    ),
                  ),
                );
              }

              lineWidgets.add(
                pw.SizedBox(
                  height: 12.0,
                  child: pw.Stack(
                    children: [
                      if (sceneNumLabel != null)
                        pw.Positioned(
                          left: 54.0,
                          top: 0,
                          child: pw.Text(sceneNumLabel, style: style),
                        ),
                      if (sceneNumLabel != null)
                        pw.Positioned(
                          right: paperSize.pdfRightSceneNumberPt,
                          top: 0,
                          child: pw.Text(sceneNumLabel, style: style),
                        ),
                      if (lineHasRevision)
                        pw.Positioned(
                          right: paperSize.pdfRevisionMarkPt,
                          top: 0,
                          child: pw.Text(
                            '*',
                            style: pw.TextStyle(
                              fontSize: 12,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                      contentWidget,
                    ],
                  ),
                ),
              );
            }

            return wrapPageDecorations(
              pw.Stack(
                children: [
                  if (showHeader)
                    pw.Positioned(
                      top: 36.0,
                      right: paperSize.rightMarginPt,
                      child: pw.Text(
                        headerText,
                        style: const pw.TextStyle(fontSize: 12),
                      ),
                    ),
                  pw.Padding(
                    padding: pw.EdgeInsets.only(top: 72.0, bottom: paperSize.bottomMarginPt),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                      children: lineWidgets,
                    ),
                  ),
                ],
              ),
              paperTint: paperTint,
            );
          },
        ),
      );
    }

    return pdf.save();
  }

  static const String _watermarkFontFamily = '__EighthPageWatermarkFont';
  static bool _watermarkFontReady = false;

  static Future<bool> _ensureWatermarkFont() async {
    if (_watermarkFontReady) return true;
    try {
      final data = await rootBundle.load('assets/fonts/CourierPrime-Regular.ttf');
      await ui.loadFontFromList(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        fontFamily: _watermarkFontFamily,
      );
      _watermarkFontReady = true;
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<pw.Widget> _buildWatermarkLayer(
    String rawWatermark,
    PdfPageFormat pageFormat,
  ) async {
    final text = rawWatermark.toUpperCase();
    const angle = 0.65;
    final maxBoxW = pageFormat.width * 0.86;
    final maxBoxH = pageFormat.height * 0.86;
    final cosA = math.cos(angle).abs();
    final sinA = math.sin(angle).abs();

    try {
      final hasCustomFont = await _ensureWatermarkFont();
      double fontSize = 44.0;
      TextPainter makePainter(double size) => TextPainter(
            text: TextSpan(
              text: text,
              style: TextStyle(
                fontFamily: hasCustomFont ? _watermarkFontFamily : null,
                fontSize: size,
                fontWeight: FontWeight.normal,
                color: const Color(0x1C000000),
              ),
            ),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
          );

      var painter = makePainter(fontSize)..layout();
      var rotW = painter.width * cosA + painter.height * sinA;
      var rotH = painter.width * sinA + painter.height * cosA;
      if (rotW > maxBoxW || rotH > maxBoxH) {
        final factor = math.min(maxBoxW / rotW, maxBoxH / rotH);
        fontSize = (fontSize * factor).clamp(16.0, 44.0);
        painter.dispose();
        painter = makePainter(fontSize)..layout(maxWidth: pageFormat.width * 0.92);
        rotW = painter.width * cosA + painter.height * sinA;
        rotH = painter.width * sinA + painter.height * cosA;
        if (rotW > maxBoxW || rotH > maxBoxH) {
          final f2 = math.min(maxBoxW / rotW, maxBoxH / rotH);
          fontSize = (fontSize * f2).clamp(10.0, 44.0);
          painter.dispose();
          painter = makePainter(fontSize)..layout(maxWidth: pageFormat.width * 0.92);
          rotW = painter.width * cosA + painter.height * sinA;
          rotH = painter.width * sinA + painter.height * cosA;
        }
      }

      const pad = 12.0;
      final logicalW = rotW + pad * 2;
      final logicalH = rotH + pad * 2;
      const pixelScale = 2.0;
      final pxW = (logicalW * pixelScale).ceil().clamp(16, 2048);
      final pxH = (logicalH * pixelScale).ceil().clamp(16, 2048);

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(
        recorder,
        Rect.fromLTWH(0, 0, pxW.toDouble(), pxH.toDouble()),
      );
      canvas.scale(pixelScale);
      canvas.translate(logicalW / 2.0, logicalH / 2.0);
      canvas.rotate(-angle);
      painter.paint(canvas, Offset(-painter.width / 2.0, -painter.height / 2.0));
      painter.dispose();

      final picture = recorder.endRecording();
      final image = await picture.toImage(pxW, pxH);
      try {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData != null) {
          final pngBytes = byteData.buffer.asUint8List();
          return pw.Image(
            pw.MemoryImage(pngBytes),
            width: logicalW,
            height: logicalH,
            fit: pw.BoxFit.contain,
          );
        }
      } finally {
        image.dispose();
        picture.dispose();
      }
    } catch (_) {
      // Fallback only when rasterization is unavailable in headless environments.
    }

    final fallbackSize = text.length > 28 ? 28.0 : 44.0;
    return pw.Opacity(
      opacity: 0.11,
      child: pw.Transform.rotate(
        angle: angle,
        child: pw.Text(
          text,
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            fontSize: fallbackSize,
            fontWeight: pw.FontWeight.normal,
            color: PdfColors.black,
          ),
        ),
      ),
    );
  }

  static int _countScenesBeforePage(
    List<PaginatedPage> allPages,
    int targetPageNumber,
  ) {
    int count = 0;
    for (final p in allPages) {
      if (p.pageNumber >= targetPageNumber) break;
      for (final line in p.lines) {
        if (line.type == ScreenplayElementType.sceneHeading &&
            line.text.trim().isNotEmpty) {
          count++;
        }
      }
    }
    return count;
  }

  static Future<File> exportToFile(
    ScreenplayDocument doc,
    String outputPath, {
    WgaPdfExportOptions options = const WgaPdfExportOptions(),
  }) async {
    final bytes = await buildPdfBytes(doc, options: options);
    final file = File(outputPath);
    final tmp = File('$outputPath.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    return tmp.rename(file.path);
  }
}
