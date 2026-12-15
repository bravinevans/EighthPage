import 'package:flutter/foundation.dart';

enum ScreenplayElementType {
  sceneHeading,
  action,
  character,
  parenthetical,
  dialogue,
  transition,
  centered,
  lyric,
  section,
  synopsis,
  pageBreak,
}

@immutable
class ScreenplayElement {
  const ScreenplayElement({
    required this.id,
    required this.type,
    required this.text,
    this.sceneNumber,
    this.isDualDialogue = false,
    this.revisionColorKey,
    this.revisedLines = const <int>{},
  });

  final String id;
  final ScreenplayElementType type;
  final String text;
  final String? sceneNumber;
  final bool isDualDialogue;
  final String? revisionColorKey;
  final Set<int> revisedLines;

  bool get hasRevisions =>
      revisedLines.isNotEmpty &&
      revisionColorKey != null &&
      revisionColorKey!.isNotEmpty &&
      revisionColorKey != 'white';

  ScreenplayElement copyWith({
    String? id,
    ScreenplayElementType? type,
    String? text,
    String? sceneNumber,
    bool clearSceneNumber = false,
    bool? isDualDialogue,
    String? revisionColorKey,
    bool clearRevision = false,
    Set<int>? revisedLines,
  }) {
    return ScreenplayElement(
      id: id ?? this.id,
      type: type ?? this.type,
      text: text ?? this.text,
      sceneNumber: clearSceneNumber ? null : (sceneNumber ?? this.sceneNumber),
      isDualDialogue: isDualDialogue ?? this.isDualDialogue,
      revisionColorKey:
          clearRevision ? null : (revisionColorKey ?? this.revisionColorKey),
      revisedLines: clearRevision
          ? const <int>{}
          : (revisedLines ?? this.revisedLines),
    );
  }

  Map<String, dynamic> toJson() {
    final sortedLines = revisedLines.toList()..sort();
    return {
      'id': id,
      'type': type.name,
      'text': text,
      if (sceneNumber != null) 'sceneNumber': sceneNumber,
      if (isDualDialogue) 'isDualDialogue': isDualDialogue,
      if (revisionColorKey != null && revisionColorKey!.isNotEmpty)
        'revisionColorKey': revisionColorKey,
      if (sortedLines.isNotEmpty) 'revisedLines': sortedLines,
    };
  }

  factory ScreenplayElement.fromJson(Map<String, dynamic> json) {
    final rawType = json['type'] as String? ?? ScreenplayElementType.action.name;
    final parsedType = ScreenplayElementType.values.firstWhere(
      (e) => e.name == rawType,
      orElse: () => ScreenplayElementType.action,
    );
    final rawLines = json['revisedLines'] as List<dynamic>?;
    final parsedLines = rawLines == null
        ? const <int>{}
        : rawLines.whereType<num>().map((n) => n.toInt()).toSet();

    return ScreenplayElement(
      id: json['id'] as String? ?? '',
      type: parsedType,
      text: json['text'] as String? ?? '',
      sceneNumber: json['sceneNumber'] as String?,
      isDualDialogue: json['isDualDialogue'] as bool? ?? false,
      revisionColorKey: json['revisionColorKey'] as String?,
      revisedLines: parsedLines,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScreenplayElement &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          type == other.type &&
          text == other.text &&
          sceneNumber == other.sceneNumber &&
          isDualDialogue == other.isDualDialogue &&
          revisionColorKey == other.revisionColorKey &&
          setEquals(other.revisedLines, revisedLines);

  @override
  int get hashCode {
    final sortedLines = revisedLines.toList()..sort();
    return Object.hash(
      id,
      type,
      text,
      sceneNumber,
      isDualDialogue,
      revisionColorKey,
      Object.hashAll(sortedLines),
    );
  }
}
