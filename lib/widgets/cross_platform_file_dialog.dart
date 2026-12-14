import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../theme/app_theme.dart';

class CrossPlatformFileDialog {
  static Future<String?> pickScreenplayFile(
    BuildContext context, {
    String? initialDirectory,
  }) async {
    final startDir = _resolveStartDirectory(initialDirectory);

    if (Platform.isLinux) {
      final linuxPick = await _pickNativeLinux(startDir);
      if (linuxPick.handled) {
        return linuxPick.path;
      }
    } else {
      try {
        final picked = await FilePicker.pickFiles(
          dialogTitle: 'Open Screenplay (.fountain, .fdx, .pdf, .txt)',
          initialDirectory: startDir,
          type: FileType.custom,
          allowedExtensions: const ['fountain', 'fdx', 'pdf', 'txt'],
        );
        if (picked.isEmpty) return null;
        return picked.single.path;
      } catch (_) {
        // Fall through to built-in browser if native OS picker fails.
      }
    }

    if (!context.mounted) return null;
    return showDialog<String>(
      context: context,
      builder: (ctx) => _InAppFileBrowserDialog(
        initialDirectory: startDir,
        allowedExtensions: const ['.fountain', '.fdx', '.pdf', '.txt'],
      ),
    );
  }

  static Future<String?> saveFile(
    BuildContext context, {
    required String dialogTitle,
    required String fileName,
    required Uint8List bytes,
    String? initialDirectory,
  }) async {
    final startDir = _resolveStartDirectory(initialDirectory);
    final expectedExt = p.extension(fileName);

    if (Platform.isLinux) {
      final linuxSave = await _saveNativeLinux(
        dialogTitle: dialogTitle,
        defaultPath: p.join(startDir, fileName),
        expectedExt: expectedExt,
        bytes: bytes,
      );
      if (linuxSave.handled) {
        return linuxSave.path;
      }
    } else {
      try {
        final savedUri = await FilePicker.saveFile(
          dialogTitle: dialogTitle,
          initialDirectory: startDir,
          fileName: fileName,
          bytes: bytes,
        );
        if (savedUri == null) return null;
        var outPath =
            savedUri.scheme == 'file' ? savedUri.toFilePath() : savedUri.path;
        if (outPath.isEmpty) return null;
        if (expectedExt.isNotEmpty && p.extension(outPath).isEmpty) {
          outPath = '$outPath$expectedExt';
        }
        if (!await File(outPath).exists()) {
          await File(outPath).writeAsBytes(bytes, flush: true);
        }
        return outPath;
      } catch (_) {
        // Fall through to built-in save dialog if native OS picker fails.
      }
    }

    if (!context.mounted) return null;
    final chosenPath = await showDialog<String>(
      context: context,
      builder: (ctx) => _InAppSaveFileDialog(
        dialogTitle: dialogTitle,
        initialDirectory: startDir,
        defaultFileName: fileName,
      ),
    );
    if (chosenPath == null || chosenPath.isEmpty) return null;
    final finalPath = expectedExt.isNotEmpty && p.extension(chosenPath).isEmpty
        ? '$chosenPath$expectedExt'
        : chosenPath;
    await File(finalPath).writeAsBytes(bytes, flush: true);
    return finalPath;
  }

  static String _resolveStartDirectory(String? initialDirectory) {
    if (initialDirectory != null && Directory(initialDirectory).existsSync()) {
      return initialDirectory;
    }
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    final docs = p.join(home, 'Documents');
    if (Directory(docs).existsSync()) return docs;
    return home;
  }

  static Future<({bool handled, String? path})> _pickNativeLinux(
    String startDir,
  ) async {
    if (await _commandExists('kdialog')) {
      final res = await Process.run('kdialog', [
        '--title',
        'Open Screenplay',
        '--getopenfilename',
        startDir,
        'Screenplays (*.fountain *.fdx *.pdf *.txt);;All Files (*)',
      ]);
      if (res.exitCode == 0) {
        final chosen = (res.stdout as String).trim();
        return (handled: true, path: chosen.isEmpty ? null : chosen);
      }
      if (res.exitCode == 1) {
        return (handled: true, path: null);
      }
    }

    if (await _commandExists('zenity')) {
      final res = await Process.run('zenity', [
        '--file-selection',
        '--title=Open Screenplay',
        '--filename=$startDir/',
        '--file-filter=Screenplays (*.fountain *.fdx *.pdf *.txt) | *.fountain *.fdx *.pdf *.txt *.FOUNTAIN *.FDX *.PDF *.TXT',
        '--file-filter=All Files | *',
      ]);
      if (res.exitCode == 0) {
        final chosen = (res.stdout as String).trim();
        return (handled: true, path: chosen.isEmpty ? null : chosen);
      }
      if (res.exitCode == 1) {
        return (handled: true, path: null);
      }
    }

    return (handled: false, path: null);
  }

  static Future<({bool handled, String? path})> _saveNativeLinux({
    required String dialogTitle,
    required String defaultPath,
    required String expectedExt,
    required Uint8List bytes,
  }) async {
    String? chosen;
    if (await _commandExists('kdialog')) {
      final res = await Process.run('kdialog', [
        '--title',
        dialogTitle,
        '--getsavefilename',
        defaultPath,
      ]);
      if (res.exitCode == 1) return (handled: true, path: null);
      if (res.exitCode == 0) {
        chosen = (res.stdout as String).trim();
      }
    } else if (await _commandExists('zenity')) {
      final res = await Process.run('zenity', [
        '--file-selection',
        '--save',
        '--confirm-overwrite',
        '--title=$dialogTitle',
        '--filename=$defaultPath',
      ]);
      if (res.exitCode == 1) return (handled: true, path: null);
      if (res.exitCode == 0) {
        chosen = (res.stdout as String).trim();
      }
    } else {
      return (handled: false, path: null);
    }

    if (chosen == null || chosen.isEmpty) {
      return (handled: true, path: null);
    }
    final outPath = expectedExt.isNotEmpty && p.extension(chosen).isEmpty
        ? '$chosen$expectedExt'
        : chosen;
    await File(outPath).writeAsBytes(bytes, flush: true);
    return (handled: true, path: outPath);
  }

  static Future<bool> _commandExists(String binary) async {
    try {
      final res = await Process.run('which', [binary]);
      return res.exitCode == 0 && (res.stdout as String).trim().isNotEmpty;
    } catch (_) {
      return false;
    }
  }
}

class _InAppSaveFileDialog extends StatefulWidget {
  const _InAppSaveFileDialog({
    required this.dialogTitle,
    required this.initialDirectory,
    required this.defaultFileName,
  });

  final String dialogTitle;
  final String initialDirectory;
  final String defaultFileName;

  @override
  State<_InAppSaveFileDialog> createState() => _InAppSaveFileDialogState();
}

class _InAppSaveFileDialogState extends State<_InAppSaveFileDialog> {
  late TextEditingController _dirController;
  late TextEditingController _nameController;
  String? _error;

  @override
  void initState() {
    super.initState();
    _dirController = TextEditingController(text: widget.initialDirectory);
    _nameController = TextEditingController(text: widget.defaultFileName);
  }

  @override
  void dispose() {
    _dirController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _confirm() {
    final dir = _dirController.text.trim();
    final name = _nameController.text.trim();
    if (dir.isEmpty || !Directory(dir).existsSync()) {
      setState(() => _error = 'Folder does not exist');
      return;
    }
    if (name.isEmpty) {
      setState(() => _error = 'Enter a file name');
      return;
    }
    Navigator.of(context).pop(p.join(dir, name));
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: EighthPageColors.elevatedSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: const BorderSide(color: Color(0xFF27272A)),
      ),
      child: SizedBox(
        width: 480,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.dialogTitle,
                style: const TextStyle(
                  color: EighthPageColors.primaryText,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Folder',
                style: TextStyle(
                  color: EighthPageColors.secondaryText,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 4),
              TextField(
                controller: _dirController,
                style: const TextStyle(
                  color: EighthPageColors.primaryText,
                  fontSize: 13,
                ),
                decoration: const InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: EighthPageColors.deskVoid,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'File Name',
                style: TextStyle(
                  color: EighthPageColors.secondaryText,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 4),
              TextField(
                controller: _nameController,
                style: const TextStyle(
                  color: EighthPageColors.primaryText,
                  fontSize: 13,
                ),
                decoration: const InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: EighthPageColors.deskVoid,
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _confirm(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _confirm,
                    child: const Text('Save'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InAppFileBrowserDialog extends StatefulWidget {
  const _InAppFileBrowserDialog({
    required this.allowedExtensions,
    this.initialDirectory,
  });

  final String? initialDirectory;
  final List<String> allowedExtensions;

  @override
  State<_InAppFileBrowserDialog> createState() =>
      _InAppFileBrowserDialogState();
}

class _InAppFileBrowserDialogState extends State<_InAppFileBrowserDialog> {
  late Directory _currentDir;
  late TextEditingController _pathController;
  late String _homeDir;
  List<FileSystemEntity> _entries = const [];
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _homeDir = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    final startPath = widget.initialDirectory != null &&
            Directory(widget.initialDirectory!).existsSync()
        ? widget.initialDirectory!
        : _homeDir;
    _currentDir = Directory(startPath);
    _pathController = TextEditingController(text: _currentDir.path);
    _loadDirectory(_currentDir);
  }

  @override
  void dispose() {
    _pathController.dispose();
    super.dispose();
  }

  void _loadDirectory(Directory dir) {
    try {
      final raw = dir.listSync(followLinks: false);
      final dirs = <Directory>[];
      final files = <File>[];

      for (final entity in raw) {
        final name = p.basename(entity.path);
        if (name.startsWith('.')) continue;
        if (entity is Directory) {
          dirs.add(entity);
        } else if (entity is File) {
          final ext = p.extension(name).toLowerCase();
          if (widget.allowedExtensions.contains(ext)) {
            files.add(entity);
          }
        }
      }

      dirs.sort((a, b) => p
          .basename(a.path)
          .toLowerCase()
          .compareTo(p.basename(b.path).toLowerCase()));
      files.sort((a, b) => p
          .basename(a.path)
          .toLowerCase()
          .compareTo(p.basename(b.path).toLowerCase()));

      setState(() {
        _currentDir = dir;
        _pathController.text = dir.path;
        _entries = [...dirs, ...files];
        _errorText = null;
      });
    } catch (e) {
      setState(() => _errorText = 'Cannot open folder: $e');
    }
  }

  void _submitManualPath() {
    final raw = _pathController.text.trim();
    if (raw.isEmpty) return;
    if (FileSystemEntity.isDirectorySync(raw)) {
      _loadDirectory(Directory(raw));
    } else if (FileSystemEntity.isFileSync(raw)) {
      Navigator.of(context).pop(raw);
    } else {
      setState(() => _errorText = 'Path does not exist: $raw');
    }
  }

  Widget _quickFolderButton(String label, String targetPath) {
    if (!Directory(targetPath).existsSync()) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: () => _loadDirectory(Directory(targetPath)),
        child: Text(label, style: const TextStyle(fontSize: 12)),
      ),
    );
  }

  Widget _entryBadge(FileSystemEntity entity) {
    final isDir = entity is Directory;
    final label = isDir
        ? 'DIR'
        : p.extension(entity.path).replaceFirst('.', '').toUpperCase();
    return Container(
      width: 42,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isDir
            ? const Color(0xFF27272A)
            : EighthPageColors.elevatedSurface,
        border: Border.all(color: const Color(0xFF3F3F46)),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: isDir
              ? EighthPageColors.primaryText
              : EighthPageColors.secondaryText,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: EighthPageColors.elevatedSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: const BorderSide(color: Color(0xFF27272A)),
      ),
      child: SizedBox(
        width: 640,
        height: 480,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Open Screenplay (.fountain, .fdx, .pdf, .txt)',
                      style: TextStyle(
                        color: EighthPageColors.primaryText,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () {
                      final parent = _currentDir.parent;
                      if (parent.path != _currentDir.path) {
                        _loadDirectory(parent);
                      }
                    },
                    child: const Text('Up', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _quickFolderButton('Home', _homeDir),
                  _quickFolderButton('Documents', p.join(_homeDir, 'Documents')),
                  _quickFolderButton('Downloads', p.join(_homeDir, 'Downloads')),
                  _quickFolderButton('Desktop', p.join(_homeDir, 'Desktop')),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _pathController,
                      style: const TextStyle(
                        color: EighthPageColors.primaryText,
                        fontSize: 13,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: EighthPageColors.deskVoid,
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _submitManualPath(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _submitManualPath,
                    child: const Text('Go'),
                  ),
                ],
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorText!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ],
              const SizedBox(height: 10),
              Expanded(
                child: Material(
                  color: EighthPageColors.deskVoid,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                    side: const BorderSide(color: Color(0xFF27272A)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _entries.isEmpty
                      ? const Center(
                          child: Text(
                            'No matching screenplay files in this folder',
                            style: TextStyle(
                              color: EighthPageColors.secondaryText,
                              fontSize: 13,
                            ),
                          ),
                        )
                      : ListView.builder(
                          itemCount: _entries.length,
                          itemBuilder: (context, index) {
                            final entity = _entries[index];
                            final isDir = entity is Directory;
                            final name = p.basename(entity.path);
                            return ListTile(
                              dense: true,
                              leading: _entryBadge(entity),
                              title: Text(
                                name,
                                style: const TextStyle(
                                  color: EighthPageColors.primaryText,
                                  fontSize: 13,
                                ),
                              ),
                              onTap: () {
                                if (isDir) {
                                  _loadDirectory(entity);
                                } else {
                                  Navigator.of(context).pop(entity.path);
                                }
                              },
                            );
                          },
                        ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
