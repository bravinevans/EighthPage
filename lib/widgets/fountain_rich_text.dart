import 'package:material_ui/material_ui.dart';

class FountainRichTextBuilder {
  static final RegExp _tokenRegex = RegExp(
    r'(\\\*|\\_|\\\||\[\[.*?\]\]|\*\*\*(.+?)\*\*\*|\*\*(.+?)\*\*|\*(.+?)\*|_(.+?)_)',
  );

  static TextSpan buildSpan({
    required String text,
    required TextStyle baseStyle,
  }) {
    if (text.isEmpty) {
      return TextSpan(text: '', style: baseStyle);
    }

    final spans = <InlineSpan>[];
    int cursor = 0;

    for (final match in _tokenRegex.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(
            text: text.substring(cursor, match.start),
            style: baseStyle,
          ),
        );
      }

      final full = match.group(0)!;
      if (full == r'\*' || full == r'\_' || full == r'\|') {
        spans.add(TextSpan(text: full.substring(1), style: baseStyle));
      } else if (full.startsWith('[[') && full.endsWith(']]')) {
        spans.add(
          TextSpan(
            text: full,
            style: baseStyle.copyWith(
              color: baseStyle.color?.withValues(alpha: 0.45),
              fontStyle: FontStyle.italic,
            ),
          ),
        );
      } else if (match.group(2) != null) {
        // ***bold italic***
        spans.add(
          TextSpan(
            text: match.group(2),
            style: baseStyle.copyWith(
              fontWeight: FontWeight.w700,
              fontStyle: FontStyle.italic,
            ),
          ),
        );
      } else if (match.group(3) != null) {
        // **bold**
        spans.add(
          TextSpan(
            text: match.group(3),
            style: baseStyle.copyWith(fontWeight: FontWeight.w700),
          ),
        );
      } else if (match.group(4) != null) {
        // *italic*
        spans.add(
          TextSpan(
            text: match.group(4),
            style: baseStyle.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      } else if (match.group(5) != null) {
        // _underline_
        spans.add(
          TextSpan(
            text: match.group(5),
            style: baseStyle.copyWith(decoration: TextDecoration.underline),
          ),
        );
      }

      cursor = match.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: baseStyle));
    }

    return TextSpan(children: spans, style: baseStyle);
  }
}
