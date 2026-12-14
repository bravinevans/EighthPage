import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/screenplay_document.dart';
import 'smart_text_importer.dart';

class PdfTextImporter {
  static Future<ScreenplayDocument> importPdfFile({
    required String id,
    required String filePath,
    String? fallbackTitle,
    DateTime? lastModified,
  }) async {
    final extracted = await extractTextFromFile(filePath);
    if (extracted.trim().isEmpty) {
      throw const FormatException(
        'No extractable text found in PDF (it may be a scanned image).',
      );
    }

    return SmartTextImporter.importPlainText(
      id: id,
      rawText: extracted,
      filePath: filePath,
      fallbackTitle: fallbackTitle,
      lastModified: lastModified,
    );
  }

  static Future<String> extractTextFromFile(String filePath) async {
    if (!Platform.isWindows) {
      try {
        final result = await Process.run(
          'pdftotext',
          ['-layout', filePath, '-'],
        );
        if (result.exitCode == 0 && result.stdout is String) {
          final text = result.stdout as String;
          if (text.trim().isNotEmpty) {
            return text;
          }
        }
      } on ProcessException {
        // Fall through to built-in parser when pdftotext is unavailable.
      }
    }

    final bytes = await File(filePath).readAsBytes();
    return extractTextFromBytes(bytes);
  }

  static String extractTextFromBytes(Uint8List bytes) {
    final latin = latin1.decode(bytes, allowInvalid: true);
    final buffer = StringBuffer();

    // Extract text inside PDF text objects (BT ... ET)
    final btEtRegex = RegExp(r'BT\b([\s\S]*?)\bET\b');
    final literalParenRegex = RegExp(r'\(([^()\\]*(?:\\.[^()\\]*)*)\)');

    for (final blockMatch in btEtRegex.allMatches(latin)) {
      final block = blockMatch.group(1) ?? '';
      for (final strMatch in literalParenRegex.allMatches(block)) {
        final raw = strMatch.group(1) ?? '';
        buffer.write(_unescapePdfLiteral(raw));
      }
      buffer.writeln();
    }

    final text = buffer.toString();
    if (text.trim().isNotEmpty) {
      return text;
    }

    // Fallback: extract printable ASCII runs if streams aren't standard BT/ET
    final runs = RegExp(r'[A-Za-z0-9 ,.!?\x27":;()\-/]{4,}')
        .allMatches(latin)
        .map((m) => m.group(0)!)
        .where((s) => !s.startsWith('PDF-') && !s.contains('obj') && !s.contains('endobj'));
    return runs.join('\n');
  }

  static String _unescapePdfLiteral(String input) {
    final out = StringBuffer();
    for (int i = 0; i < input.length; i++) {
      final ch = input[i];
      if (ch == '\\' && i + 1 < input.length) {
        final next = input[++i];
        switch (next) {
          case 'n':
            out.write('\n');
            break;
          case 'r':
            out.write('\r');
            break;
          case 't':
            out.write('\t');
            break;
          case 'b':
            out.write('\b');
            break;
          case 'f':
            out.write('\f');
            break;
          case '(':
          case ')':
          case '\\':
            out.write(next);
            break;
          default:
            if (RegExp(r'[0-7]').hasMatch(next)) {
              var oct = next;
              for (int j = 0; j < 2 && i + 1 < input.length; j++) {
                if (RegExp(r'[0-7]').hasMatch(input[i + 1])) {
                  oct += input[++i];
                } else {
                  break;
                }
              }
              out.writeCharCode(int.parse(oct, radix: 8));
            } else {
              out.write(next);
            }
        }
      } else {
        out.write(ch);
      }
    }
    return out.toString();
  }
}
