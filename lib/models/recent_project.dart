import 'package:flutter/foundation.dart';

@immutable
class RecentProject {
  const RecentProject({
    required this.filePath,
    required this.title,
    required this.lastOpenedAt,
    this.pageCount = 1,
  });

  final String filePath;
  final String title;
  final DateTime lastOpenedAt;
  final int pageCount;

  RecentProject copyWith({
    String? filePath,
    String? title,
    DateTime? lastOpenedAt,
    int? pageCount,
  }) {
    return RecentProject(
      filePath: filePath ?? this.filePath,
      title: title ?? this.title,
      lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
      pageCount: pageCount ?? this.pageCount,
    );
  }

  Map<String, dynamic> toJson() => {
        'filePath': filePath,
        'title': title,
        'lastOpenedAt': lastOpenedAt.toIso8601String(),
        'pageCount': pageCount,
      };

  factory RecentProject.fromJson(Map<String, dynamic> json) {
    return RecentProject(
      filePath: json['filePath'] as String? ?? '',
      title: json['title'] as String? ?? 'Untitled Screenplay',
      lastOpenedAt: DateTime.tryParse(json['lastOpenedAt'] as String? ?? '') ??
          DateTime.now(),
      pageCount: (json['pageCount'] as num?)?.toInt() ?? 1,
    );
  }
}
