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
  });

  final String id;
  final ScreenplayElementType type;
  final String text;
  final String? sceneNumber;
  final bool isDualDialogue;

  ScreenplayElement copyWith({
    String? id,
    ScreenplayElementType? type,
    String? text,
    String? sceneNumber,
    bool clearSceneNumber = false,
    bool? isDualDialogue,
  }) {
    return ScreenplayElement(
      id: id ?? this.id,
      type: type ?? this.type,
      text: text ?? this.text,
      sceneNumber: clearSceneNumber ? null : (sceneNumber ?? this.sceneNumber),
      isDualDialogue: isDualDialogue ?? this.isDualDialogue,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'text': text,
        if (sceneNumber != null) 'sceneNumber': sceneNumber,
        if (isDualDialogue) 'isDualDialogue': isDualDialogue,
      };

  factory ScreenplayElement.fromJson(Map<String, dynamic> json) {
    final rawType = json['type'] as String? ?? ScreenplayElementType.action.name;
    final parsedType = ScreenplayElementType.values.firstWhere(
      (e) => e.name == rawType,
      orElse: () => ScreenplayElementType.action,
    );
    return ScreenplayElement(
      id: json['id'] as String? ?? '',
      type: parsedType,
      text: json['text'] as String? ?? '',
      sceneNumber: json['sceneNumber'] as String?,
      isDualDialogue: json['isDualDialogue'] as bool? ?? false,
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
          isDualDialogue == other.isDualDialogue;

  @override
  int get hashCode => Object.hash(id, type, text, sceneNumber, isDualDialogue);
}
