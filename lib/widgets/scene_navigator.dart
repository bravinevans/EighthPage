import 'package:material_ui/material_ui.dart';

import '../models/screenplay_element.dart';
import '../pagination/wga_paginator.dart';
import '../theme/app_theme.dart';

typedef ElementBlock = List<ScreenplayElement>;

class SceneEntry {
  const SceneEntry({
    required this.sceneIndex,
    required this.displayNumber,
    required this.elementId,
    required this.heading,
    required this.startPage,
    required this.startPageLabel,
    required this.elementCount,
  });

  final int sceneIndex;
  final String displayNumber;
  final String elementId;
  final String heading;
  final int startPage;
  final String startPageLabel;
  final int elementCount;
}

class SceneNavigator extends StatelessWidget {
  const SceneNavigator({
    super.key,
    required this.elements,
    required this.pagination,
    required this.focusedElementId,
    required this.onSelectScene,
    required this.onReorderScene,
  });

  final List<ScreenplayElement> elements;
  final PaginationResult pagination;
  final String? focusedElementId;
  final ValueChanged<String> onSelectScene;
  final void Function(int oldSceneIndex, int newSceneIndex) onReorderScene;

  static List<SceneEntry> extractScenes(
    List<ScreenplayElement> elements,
    PaginationResult pagination,
  ) {
    final headingPositions = <int>[];
    for (int i = 0; i < elements.length; i++) {
      if (elements[i].type == ScreenplayElementType.sceneHeading) {
        headingPositions.add(i);
      }
    }

    final scenes = <SceneEntry>[];
    for (int s = 0; s < headingPositions.length; s++) {
      final start = headingPositions[s];
      final end = (s + 1 < headingPositions.length)
          ? headingPositions[s + 1]
          : elements.length;
      final el = elements[start];
      final numLabel =
          (el.sceneNumber != null && el.sceneNumber!.trim().isNotEmpty)
              ? el.sceneNumber!.trim()
              : '${s + 1}';
      final pg = pagination.elementStartPage[el.id] ?? 1;
      final pgLabel = (pg >= 1 && pg <= pagination.pages.length)
          ? pagination.pages[pg - 1].pageLabel
          : '$pg';
      scenes.add(
        SceneEntry(
          sceneIndex: s,
          displayNumber: numLabel,
          elementId: el.id,
          heading: el.text.trim().isEmpty ? 'UNTITLED SCENE' : el.text.trim(),
          startPage: pg,
          startPageLabel: pgLabel,
          elementCount: end - start,
        ),
      );
    }
    return scenes;
  }

  static List<ScreenplayElement> reorderSceneBlock(
    List<ScreenplayElement> elements,
    int oldSceneIndex,
    int newSceneIndex,
  ) {
    final headingPositions = <int>[];
    for (int i = 0; i < elements.length; i++) {
      if (elements[i].type == ScreenplayElementType.sceneHeading) {
        headingPositions.add(i);
      }
    }
    if (headingPositions.length < 2) return elements;

    final targetIndex = newSceneIndex;
    if (oldSceneIndex < 0 ||
        oldSceneIndex >= headingPositions.length ||
        targetIndex < 0 ||
        targetIndex >= headingPositions.length ||
        oldSceneIndex == targetIndex) {
      return elements;
    }

    final preamble = elements.sublist(0, headingPositions.first);
    final blocks = <ElementBlock>[];
    for (int s = 0; s < headingPositions.length; s++) {
      final start = headingPositions[s];
      final end = (s + 1 < headingPositions.length)
          ? headingPositions[s + 1]
          : elements.length;
      blocks.add(elements.sublist(start, end));
    }

    final moved = blocks.removeAt(oldSceneIndex);
    blocks.insert(targetIndex, moved);

    return <ScreenplayElement>[
      ...preamble,
      for (final block in blocks) ...block,
    ];
  }

  String? _activeSceneElementId() {
    if (focusedElementId == null) return null;
    String? currentSceneId;
    for (final el in elements) {
      if (el.type == ScreenplayElementType.sceneHeading) {
        currentSceneId = el.id;
      }
      if (el.id == focusedElementId) {
        return currentSceneId;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scenes = extractScenes(elements, pagination);
    final activeSceneId = _activeSceneElementId();

    return Container(
      width: 248,
      decoration: const BoxDecoration(
        color: EighthPageColors.panelSurface,
        border: Border(
          right: BorderSide(color: EighthPageColors.border, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: EighthPageColors.border, width: 1),
              ),
            ),
            child: Row(
              children: [
                const Text(
                  'SCENES',
                  style: TextStyle(
                    color: EighthPageColors.secondaryText,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.8,
                  ),
                ),
                const Spacer(),
                Text(
                  '${scenes.length}',
                  style: const TextStyle(
                    color: EighthPageColors.mutedText,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: scenes.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Type INT. or EXT. to add a scene heading.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: EighthPageColors.mutedText,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  )
                : ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.fromLTRB(0, 6, 0, 96),
                    itemCount: scenes.length,
                    onReorderItem: onReorderScene,
                    proxyDecorator: (child, _, _) => Material(
                      color: EighthPageColors.elevatedSurface,
                      child: child,
                    ),
                    itemBuilder: (context, index) {
                      final scene = scenes[index];
                      final isActive = scene.elementId == activeSceneId;
                      return Container(
                        key: ValueKey(scene.elementId),
                        margin: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: isActive
                              ? EighthPageColors.elevatedSurface
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: isActive
                                ? EighthPageColors.focusedBorder
                                : Colors.transparent,
                            width: 1,
                          ),
                        ),
                        child: InkWell(
                          onTap: () => onSelectScene(scene.elementId),
                          borderRadius: BorderRadius.circular(4),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 7,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ReorderableDragStartListener(
                                  index: index,
                                  child: const Padding(
                                    padding: EdgeInsets.only(right: 6, top: 1),
                                    child: Text(
                                      '⋮⋮',
                                      style: TextStyle(
                                        color: EighthPageColors.mutedText,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 24,
                                  child: Text(
                                    scene.displayNumber,
                                    style: const TextStyle(
                                      color: EighthPageColors.mutedText,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    scene.heading,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: isActive
                                          ? EighthPageColors.primaryText
                                          : EighthPageColors.secondaryText,
                                      fontSize: 11.5,
                                      fontWeight: isActive
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      height: 1.3,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'p.${scene.startPageLabel}',
                                  style: const TextStyle(
                                    color: EighthPageColors.mutedText,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
