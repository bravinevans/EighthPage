import 'package:flutter/foundation.dart';

@immutable
class TitlePageMetadata {
  const TitlePageMetadata({
    this.title = '',
    this.credit = 'Written by',
    this.author = '',
    this.source = '',
    this.draftDate = '',
    this.contact = '',
    this.copyright = '',
    this.notes = '',
  });

  final String title;
  final String credit;
  final String author;
  final String source;
  final String draftDate;
  final String contact;
  final String copyright;
  final String notes;

  bool get hasAnyContent =>
      title.trim().isNotEmpty ||
      author.trim().isNotEmpty ||
      source.trim().isNotEmpty ||
      draftDate.trim().isNotEmpty ||
      contact.trim().isNotEmpty ||
      copyright.trim().isNotEmpty ||
      notes.trim().isNotEmpty;

  TitlePageMetadata copyWith({
    String? title,
    String? credit,
    String? author,
    String? source,
    String? draftDate,
    String? contact,
    String? copyright,
    String? notes,
  }) {
    return TitlePageMetadata(
      title: title ?? this.title,
      credit: credit ?? this.credit,
      author: author ?? this.author,
      source: source ?? this.source,
      draftDate: draftDate ?? this.draftDate,
      contact: contact ?? this.contact,
      copyright: copyright ?? this.copyright,
      notes: notes ?? this.notes,
    );
  }

  String toFountainFrontmatter() {
    if (!hasAnyContent) return '';
    final buffer = StringBuffer();
    void writeField(String key, String value) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return;
      if (trimmed.contains('\n')) {
        buffer.writeln('$key:');
        for (final line in trimmed.split('\n')) {
          buffer.writeln('   $line');
        }
      } else {
        buffer.writeln('$key: $trimmed');
      }
    }

    writeField('Title', title);
    if (title.trim().isNotEmpty || author.trim().isNotEmpty) {
      writeField('Credit', credit.trim().isEmpty ? 'Written by' : credit);
    }
    writeField('Author', author);
    writeField('Source', source);
    writeField('Draft date', draftDate);
    writeField('Contact', contact);
    writeField('Copyright', copyright);
    writeField('Notes', notes);
    buffer.writeln();
    return buffer.toString();
  }

  Map<String, dynamic> toJson() => {
        'title': title,
        'credit': credit,
        'author': author,
        'source': source,
        'draftDate': draftDate,
        'contact': contact,
        'copyright': copyright,
        'notes': notes,
      };

  factory TitlePageMetadata.fromJson(Map<String, dynamic> json) {
    return TitlePageMetadata(
      title: json['title'] as String? ?? '',
      credit: json['credit'] as String? ?? 'Written by',
      author: json['author'] as String? ?? '',
      source: json['source'] as String? ?? '',
      draftDate: json['draftDate'] as String? ?? '',
      contact: json['contact'] as String? ?? '',
      copyright: json['copyright'] as String? ?? '',
      notes: json['notes'] as String? ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TitlePageMetadata &&
          runtimeType == other.runtimeType &&
          title == other.title &&
          credit == other.credit &&
          author == other.author &&
          source == other.source &&
          draftDate == other.draftDate &&
          contact == other.contact &&
          copyright == other.copyright &&
          notes == other.notes;

  @override
  int get hashCode => Object.hash(
        title,
        credit,
        author,
        source,
        draftDate,
        contact,
        copyright,
        notes,
      );
}
