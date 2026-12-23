import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/recent_project.dart';
import '../models/screenplay_document.dart';
import '../storage/recent_projects_store.dart';
import '../theme/app_theme.dart';
import 'cross_platform_file_dialog.dart';

String slugifyScreenplayTitle(String title) {
  final cleaned = title
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return cleaned.isEmpty ? 'untitled_screenplay' : cleaned;
}

String abbreviateScreenplayPath(String path) {
  final home = Platform.environment['HOME'] ??
      Platform.environment['USERPROFILE'] ??
      '';
  if (home.isNotEmpty && path.startsWith(home)) {
    return '~${path.substring(home.length)}';
  }
  return path;
}

class NewScreenplayDialogResult {
  const NewScreenplayDialogResult({
    required this.title,
    required this.chooseCustomPath,
  });

  final String title;
  final bool chooseCustomPath;
}

class NewScreenplayDialog extends StatefulWidget {
  const NewScreenplayDialog({
    super.key,
    required this.defaultDirectoryLabel,
  });

  final String defaultDirectoryLabel;

  @override
  State<NewScreenplayDialog> createState() => _NewScreenplayDialogState();
}

class _NewScreenplayDialogState extends State<NewScreenplayDialog> {
  final TextEditingController _titleController = TextEditingController();

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  void _submit({required bool chooseCustomPath}) {
    Navigator.of(context).pop(
      NewScreenplayDialogResult(
        title: _titleController.text.trim(),
        chooseCustomPath: chooseCustomPath,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(
        'New Screenplay',
        style: TextStyle(
          color: EighthPageColors.primaryText,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Working Title (optional)',
              style: TextStyle(
                color: EighthPageColors.secondaryText,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _titleController,
              autofocus: true,
              style: const TextStyle(
                color: EighthPageColors.primaryText,
                fontSize: 13,
              ),
              decoration: const InputDecoration(
                hintText: 'Untitled Screenplay',
              ),
              onSubmitted: (_) => _submit(chooseCustomPath: false),
            ),
            const SizedBox(height: 12),
            Text(
              'Default directory: ${widget.defaultDirectoryLabel}',
              style: const TextStyle(
                color: EighthPageColors.mutedText,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            'Cancel',
            style: TextStyle(color: EighthPageColors.secondaryText),
          ),
        ),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: EighthPageColors.border),
            foregroundColor: EighthPageColors.primaryText,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          onPressed: () => _submit(chooseCustomPath: true),
          child: const Text('Choose Location...'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: EighthPageColors.primaryText,
            foregroundColor: EighthPageColors.deskVoid,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          onPressed: () => _submit(chooseCustomPath: false),
          child: const Text('Create Script'),
        ),
      ],
    );
  }
}

Future<({ScreenplayDocument doc, List<RecentProject> recents})?>
    showAndCreateNewScreenplay(
  BuildContext context, {
  required RecentProjectsStore recentProjectsStore,
  String? defaultDirectory,
}) async {
  final String startDir;
  if (defaultDirectory != null && defaultDirectory.trim().isNotEmpty) {
    startDir = defaultDirectory;
  } else {
    startDir = (await recentProjectsStore.defaultProjectsDirectory()).path;
  }
  if (!context.mounted) return null;

  final result = await showDialog<NewScreenplayDialogResult>(
    context: context,
    builder: (_) => NewScreenplayDialog(
      defaultDirectoryLabel: abbreviateScreenplayPath(startDir),
    ),
  );
  if (result == null || !context.mounted) return null;

  final slug = slugifyScreenplayTitle(result.title);
  final docPreview = ScreenplayDocument.blank(
    id: 'preview',
    title: result.title,
  );
  final initialContent =
      '${docPreview.titlePage.toFountainFrontmatter()}FADE IN:\n\n';

  try {
    final String targetPath;
    bool needsWrite = true;
    if (result.chooseCustomPath) {
      final chosenPath = await CrossPlatformFileDialog.saveFile(
        context,
        dialogTitle: 'Create New Screenplay',
        fileName: '$slug.fountain',
        initialDirectory: startDir,
        bytes: Uint8List.fromList(utf8.encode(initialContent)),
      );
      if (chosenPath == null || chosenPath.trim().isEmpty) return null;
      targetPath = chosenPath.toLowerCase().endsWith('.fountain')
          ? chosenPath
          : '$chosenPath.fountain';
      needsWrite = chosenPath != targetPath;
    } else {
      final dir = await recentProjectsStore.defaultProjectsDirectory();
      var candidate = p.join(dir.path, '$slug.fountain');
      int counter = 2;
      while (await File(candidate).exists()) {
        candidate = p.join(dir.path, '${slug}_$counter.fountain');
        counter++;
      }
      targetPath = candidate;
    }

    if (needsWrite || !await File(targetPath).exists()) {
      await Directory(p.dirname(targetPath)).create(recursive: true);
      await File(targetPath).writeAsString(initialContent, flush: true);
    }

    final doc = ScreenplayDocument.blank(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      filePath: targetPath,
      title: result.title,
    );

    final updatedRecents = await recentProjectsStore.upsert(
      RecentProject(
        filePath: targetPath,
        title: doc.displayTitle,
        lastOpenedAt: DateTime.now(),
        pageCount: 1,
      ),
    );
    return (doc: doc, recents: updatedRecents);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not create screenplay: $e')),
      );
    }
    return null;
  }
}
