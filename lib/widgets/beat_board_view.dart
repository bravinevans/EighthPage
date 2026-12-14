import 'package:material_ui/material_ui.dart';

import '../models/screenplay_element.dart';
import '../pagination/wga_paginator.dart';
import '../theme/app_theme.dart';
import 'scene_navigator.dart';

class BeatBoardView extends StatelessWidget {
  const BeatBoardView({
    super.key,
    required this.elements,
    required this.pagination,
    required this.focusedElementId,
    required this.onSelectScene,
  });

  final List<ScreenplayElement> elements;
  final PaginationResult pagination;
  final String? focusedElementId;
  final ValueChanged<String> onSelectScene;

  String _sceneSynopsis(int startIdx, int count) {
    final buf = StringBuffer();
    for (int i = startIdx + 1; i < startIdx + count && i < elements.length; i++) {
      final t = elements[i].text.trim();
      if (t.isEmpty) continue;
      if (buf.isNotEmpty) buf.write(' ');
      buf.write(t);
      if (buf.length >= 160) break;
    }
    return buf.isEmpty ? 'Empty scene — click to write.' : buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final scenes = SceneNavigator.extractScenes(elements, pagination);
    final headingPositions = <int>[];
    for (int i = 0; i < elements.length; i++) {
      if (elements[i].type == ScreenplayElementType.sceneHeading) {
        headingPositions.add(i);
      }
    }

    if (scenes.isEmpty) {
      return const Center(
        child: Text(
          'No scenes yet. Press Ctrl+B to return to the script and add INT. or EXT. headings.',
          style: TextStyle(color: EighthPageColors.secondaryText, fontSize: 13),
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 120),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 310,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: 1.48,
      ),
      itemCount: scenes.length,
      itemBuilder: (context, idx) {
        final scene = scenes[idx];
        final startIdx = headingPositions[idx];
        final preview = _sceneSynopsis(startIdx, scene.elementCount);

        return InkWell(
          onTap: () => onSelectScene(scene.elementId),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: EighthPageColors.panelSurface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: EighthPageColors.border, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: EighthPageColors.elevatedSurface,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(color: EighthPageColors.border),
                      ),
                      child: Text(
                        'SC ${scene.displayNumber}',
                        style: const TextStyle(
                          color: EighthPageColors.primaryText,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'p.${scene.startPage}',
                      style: const TextStyle(
                        color: EighthPageColors.mutedText,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  scene.heading,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: EighthPageTheme.screenplayFontFamily,
                    color: EighthPageColors.primaryText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Text(
                    preview,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: EighthPageColors.secondaryText,
                      fontSize: 11.5,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
