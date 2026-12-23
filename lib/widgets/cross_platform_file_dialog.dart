import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../theme/app_theme.dart';

class InAppDialogSelection {
  const InAppDialogSelection({
    this.path,
    this.useSystemPicker = false,
  });

  final String? path;
  final bool useSystemPicker;
}

class CrossPlatformFileDialog {
  static const Map<String, String> _zenityEnv = {
    'GSK_RENDERER': 'cairo',
    'NO_AT_BRIDGE': '1',
    'GTK_A11Y': 'none',
  };

  static const List<String> _defaultOpenExtensions = [
    '.fountain',
    '.fdx',
    '.pdf',
    '.txt',
  ];

  static Future<String?> pickScreenplayFile(
    BuildContext context, {
    String? initialDirectory,
  }) async {
    final startDir = _resolveStartDirectory(initialDirectory);

    if (Platform.isLinux) {
      final selection = await showDialog<InAppDialogSelection>(
        context: context,
        builder: (ctx) => InAppOpenFileDialog(
          initialDirectory: startDir,
          allowedExtensions: _defaultOpenExtensions,
          showSystemPickerButton: true,
        ),
      );
      if (selection == null) return null;
      if (selection.useSystemPicker) {
        final linuxPick = await _pickNativeLinux(startDir);
        if (linuxPick.handled) return linuxPick.path;
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No system file picker (kdialog/zenity) available.'),
            ),
          );
        }
        return null;
      }
      return selection.path;
    }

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

    if (!context.mounted) return null;
    final selection = await showDialog<InAppDialogSelection>(
      context: context,
      builder: (ctx) => InAppOpenFileDialog(
        initialDirectory: startDir,
        allowedExtensions: _defaultOpenExtensions,
      ),
    );
    return selection?.path;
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
      final selection = await showDialog<InAppDialogSelection>(
        context: context,
        builder: (ctx) => InAppSaveFileDialog(
          dialogTitle: dialogTitle,
          initialDirectory: startDir,
          defaultFileName: fileName,
          expectedExt: expectedExt,
          showSystemPickerButton: true,
        ),
      );
      if (selection == null) return null;
      if (selection.useSystemPicker) {
        final linuxSave = await _saveNativeLinux(
          dialogTitle: dialogTitle,
          defaultPath: p.join(startDir, fileName),
          expectedExt: expectedExt,
          bytes: bytes,
        );
        if (linuxSave.handled) return linuxSave.path;
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No system file picker (kdialog/zenity) available.'),
            ),
          );
        }
        return null;
      }
      final chosenPath = selection.path;
      if (chosenPath == null || chosenPath.isEmpty) return null;
      return _writeSaveBytes(chosenPath, expectedExt, bytes);
    }

    try {
      final savedUri = await FilePicker.saveFile(
        dialogTitle: dialogTitle,
        initialDirectory: startDir,
        fileName: fileName,
        bytes: bytes,
      );
      if (savedUri == null) return null;
      final outPath =
          savedUri.scheme == 'file' ? savedUri.toFilePath() : savedUri.path;
      if (outPath.isEmpty) return null;
      return await _writeSaveBytes(outPath, expectedExt, bytes);
    } catch (_) {
      // Fall through to built-in save dialog if native OS picker fails.
    }

    if (!context.mounted) return null;
    final selection = await showDialog<InAppDialogSelection>(
      context: context,
      builder: (ctx) => InAppSaveFileDialog(
        dialogTitle: dialogTitle,
        initialDirectory: startDir,
        defaultFileName: fileName,
        expectedExt: expectedExt,
      ),
    );
    final chosenPath = selection?.path;
    if (chosenPath == null || chosenPath.isEmpty) return null;
    return _writeSaveBytes(chosenPath, expectedExt, bytes);
  }

  static Future<String> _writeSaveBytes(
    String rawPath,
    String expectedExt,
    Uint8List bytes,
  ) async {
    final finalPath = _ensureExpectedExtension(rawPath, expectedExt);
    await Directory(p.dirname(finalPath)).create(recursive: true);
    await File(finalPath).writeAsBytes(bytes, flush: true);
    return finalPath;
  }

  static String _ensureExpectedExtension(String rawPath, String expectedExt) {
    if (expectedExt.isNotEmpty &&
        !rawPath.toLowerCase().endsWith(expectedExt.toLowerCase())) {
      return '$rawPath$expectedExt';
    }
    return rawPath;
  }

  static String _resolveStartDirectory(String? initialDirectory) {
    if (initialDirectory != null &&
        initialDirectory.isNotEmpty &&
        Directory(initialDirectory).existsSync()) {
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
    try {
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
    } catch (_) {
      // Fall through to zenity or unavailable notice.
    }

    try {
      if (await _commandExists('zenity')) {
        final dirPrefix = startDir.endsWith('/') ? startDir : '$startDir/';
        final res = await Process.run(
          'zenity',
          [
            '--file-selection',
            '--title=Open Screenplay',
            '--filename=$dirPrefix',
            '--file-filter=Screenplays (*.fountain *.fdx *.pdf *.txt) | *.fountain *.fdx *.pdf *.txt *.FOUNTAIN *.FDX *.PDF *.TXT',
            '--file-filter=All Files | *',
          ],
          environment: _zenityEnv,
        );
        if (res.exitCode == 0) {
          final chosen = (res.stdout as String).trim();
          return (handled: true, path: chosen.isEmpty ? null : chosen);
        }
        if (res.exitCode == 1) {
          return (handled: true, path: null);
        }
      }
    } catch (_) {
      // Fall through to unavailable notice.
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
    try {
      if (await _commandExists('kdialog')) {
        final res = await Process.run('kdialog', [
          '--title',
          dialogTitle,
          '--getsavefilename',
          defaultPath,
        ]);
        if (res.exitCode == 1) return (handled: true, path: null);
        if (res.exitCode != 0) return (handled: false, path: null);
        chosen = (res.stdout as String).trim();
      } else if (await _commandExists('zenity')) {
        final res = await Process.run(
          'zenity',
          [
            '--file-selection',
            '--save',
            '--confirm-overwrite',
            '--title=$dialogTitle',
            '--filename=$defaultPath',
          ],
          environment: _zenityEnv,
        );
        if (res.exitCode == 1) return (handled: true, path: null);
        if (res.exitCode != 0) return (handled: false, path: null);
        chosen = (res.stdout as String).trim();
      } else {
        return (handled: false, path: null);
      }
    } catch (_) {
      return (handled: false, path: null);
    }

    if (chosen.isEmpty) {
      return (handled: true, path: null);
    }
    final outPath = await _writeSaveBytes(chosen, expectedExt, bytes);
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

List<FileSystemEntity> _listDirectoryEntries(
  Directory dir, {
  required List<String> allowedExtensions,
}) {
  final raw = dir.listSync(followLinks: false);
  final dirs = <Directory>[];
  final files = <File>[];
  final lowerExts = allowedExtensions.map((e) => e.toLowerCase()).toSet();

  for (final entity in raw) {
    final name = p.basename(entity.path);
    if (name.startsWith('.')) continue;
    if (entity is Directory) {
      dirs.add(entity);
    } else if (entity is File) {
      final ext = p.extension(name).toLowerCase();
      if (lowerExts.isEmpty || lowerExts.contains(ext)) {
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

  return [...dirs, ...files];
}

Widget _buildQuickFolderBar({
  required String homeDir,
  required ValueChanged<Directory> onSelectDirectory,
}) {
  final candidates = <(String, String)>[
    ('Home', homeDir),
    ('Documents', p.join(homeDir, 'Documents')),
    ('EighthPage', p.join(homeDir, 'Documents', 'EighthPage')),
    ('Downloads', p.join(homeDir, 'Downloads')),
    ('Desktop', p.join(homeDir, 'Desktop')),
  ];

  return Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final (label, targetPath) in candidates)
        if (Directory(targetPath).existsSync())
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: EighthPageColors.border),
              foregroundColor: EighthPageColors.primaryText,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            onPressed: () => onSelectDirectory(Directory(targetPath)),
            child: Text(label, style: const TextStyle(fontSize: 12)),
          ),
    ],
  );
}

Widget _buildEntryBadge(FileSystemEntity entity) {
  final isDir = entity is Directory;
  final rawExt = p.extension(entity.path).replaceFirst('.', '').toUpperCase();
  final label = isDir ? 'DIR' : (rawExt.isEmpty ? 'FILE' : rawExt);
  return Container(
    width: 46,
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: isDir ? const Color(0xFF27272A) : EighthPageColors.elevatedSurface,
      border: Border.all(color: const Color(0xFF3F3F46)),
      borderRadius: BorderRadius.circular(3),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.clip,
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

class InAppSaveFileDialog extends StatefulWidget {
  const InAppSaveFileDialog({
    super.key,
    required this.dialogTitle,
    required this.initialDirectory,
    required this.defaultFileName,
    this.expectedExt = '',
    this.showSystemPickerButton = false,
  });

  final String dialogTitle;
  final String initialDirectory;
  final String defaultFileName;
  final String expectedExt;
  final bool showSystemPickerButton;

  @override
  State<InAppSaveFileDialog> createState() => _InAppSaveFileDialogState();
}

class _InAppSaveFileDialogState extends State<InAppSaveFileDialog> {
  late Directory _currentDir;
  late TextEditingController _pathController;
  late TextEditingController _nameController;
  late String _homeDir;
  List<FileSystemEntity> _entries = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _homeDir = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    final startPath = Directory(widget.initialDirectory).existsSync()
        ? widget.initialDirectory
        : _homeDir;
    _currentDir = Directory(startPath);
    _pathController = TextEditingController(text: _currentDir.path);

    final ext = p.extension(widget.defaultFileName);
    final stemEnd = ext.isNotEmpty
        ? widget.defaultFileName.length - ext.length
        : widget.defaultFileName.length;
    _nameController = TextEditingController.fromValue(
      TextEditingValue(
        text: widget.defaultFileName,
        selection: TextSelection(
          baseOffset: 0,
          extentOffset: stemEnd > 0 ? stemEnd : widget.defaultFileName.length,
        ),
      ),
    );
    _loadDirectory(_currentDir);
  }

  @override
  void dispose() {
    _pathController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _loadDirectory(Directory dir) {
    try {
      final exts = widget.expectedExt.trim().isEmpty
          ? const <String>[]
          : <String>[widget.expectedExt.trim()];
      final entries = _listDirectoryEntries(dir, allowedExtensions: exts);
      setState(() {
        _currentDir = dir;
        _pathController.text = dir.path;
        _entries = entries;
        _error = null;
      });
    } catch (e) {
      setState(() => _error = 'Cannot open folder: $e');
    }
  }

  void _navigateToPathBar() {
    final raw = _pathController.text.trim();
    if (raw.isEmpty) return;
    if (Directory(raw).existsSync()) {
      _loadDirectory(Directory(raw));
    } else {
      setState(() => _error = 'Folder does not exist: $raw');
    }
  }

  Future<void> _confirm() async {
    final dir = _pathController.text.trim();
    final name = _nameController.text.trim();
    if (dir.isEmpty || !Directory(dir).existsSync()) {
      setState(() => _error = 'Folder does not exist');
      return;
    }
    if (name.isEmpty) {
      setState(() => _error = 'Enter a file name');
      return;
    }

    final joined = p.join(dir, name);
    final resolvedPath = CrossPlatformFileDialog._ensureExpectedExtension(
      joined,
      widget.expectedExt,
    );

    if (File(resolvedPath).existsSync()) {
      final overwrite = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text(
            'Replace Existing File?',
            style: TextStyle(
              color: EighthPageColors.primaryText,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: Text(
            '"${p.basename(resolvedPath)}" already exists in this folder. Replace it?',
            style: const TextStyle(
              color: EighthPageColors.secondaryText,
              fontSize: 12.5,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text(
                'Cancel',
                style: TextStyle(color: EighthPageColors.secondaryText),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: EighthPageColors.primaryText,
                foregroundColor: EighthPageColors.deskVoid,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (overwrite != true || !mounted) return;
    }

    if (!mounted) return;
    Navigator.of(context).pop(InAppDialogSelection(path: resolvedPath));
  }

  @override
  Widget build(BuildContext context) {
    final emptyLabel = widget.expectedExt.trim().isEmpty
        ? 'No files in this folder'
        : 'No matching ${widget.expectedExt.trim()} files in this folder';

    return Dialog(
      backgroundColor: EighthPageColors.elevatedSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: const BorderSide(color: Color(0xFF27272A)),
      ),
      child: SizedBox(
        width: 640,
        height: 520,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.dialogTitle,
                      style: const TextStyle(
                        color: EighthPageColors.primaryText,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: EighthPageColors.border),
                      foregroundColor: EighthPageColors.primaryText,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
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
              _buildQuickFolderBar(
                homeDir: _homeDir,
                onSelectDirectory: _loadDirectory,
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
                      onSubmitted: (_) => _navigateToPathBar(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: EighthPageColors.border),
                      foregroundColor: EighthPageColors.primaryText,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    onPressed: _navigateToPathBar,
                    child: const Text('Go'),
                  ),
                ],
              ),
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
                      ? Center(
                          child: Text(
                            emptyLabel,
                            style: const TextStyle(
                              color: EighthPageColors.secondaryText,
                              fontSize: 12.5,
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
                              leading: _buildEntryBadge(entity),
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
                                  setState(() {
                                    _nameController.text = name;
                                    _error = null;
                                  });
                                }
                              },
                            );
                          },
                        ),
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
                autofocus: true,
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
                const SizedBox(height: 6),
                Text(
                  _error!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  if (widget.showSystemPickerButton)
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(
                        const InAppDialogSelection(useSystemPicker: true),
                      ),
                      child: const Text(
                        'System Picker...',
                        style: TextStyle(
                          color: EighthPageColors.mutedText,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(color: EighthPageColors.secondaryText),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: EighthPageColors.primaryText,
                      foregroundColor: EighthPageColors.deskVoid,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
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

class InAppOpenFileDialog extends StatefulWidget {
  const InAppOpenFileDialog({
    super.key,
    required this.allowedExtensions,
    this.initialDirectory,
    this.showSystemPickerButton = false,
  });

  final String? initialDirectory;
  final List<String> allowedExtensions;
  final bool showSystemPickerButton;

  @override
  State<InAppOpenFileDialog> createState() => _InAppOpenFileDialogState();
}

class _InAppOpenFileDialogState extends State<InAppOpenFileDialog> {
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
      final entries = _listDirectoryEntries(
        dir,
        allowedExtensions: widget.allowedExtensions,
      );
      setState(() {
        _currentDir = dir;
        _pathController.text = dir.path;
        _entries = entries;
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
      Navigator.of(context).pop(InAppDialogSelection(path: raw));
    } else {
      setState(() => _errorText = 'Path does not exist: $raw');
    }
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
                      side: const BorderSide(color: EighthPageColors.border),
                      foregroundColor: EighthPageColors.primaryText,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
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
              _buildQuickFolderBar(
                homeDir: _homeDir,
                onSelectDirectory: _loadDirectory,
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
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: EighthPageColors.border),
                      foregroundColor: EighthPageColors.primaryText,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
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
                              leading: _buildEntryBadge(entity),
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
                                  Navigator.of(context).pop(
                                    InAppDialogSelection(path: entity.path),
                                  );
                                }
                              },
                            );
                          },
                        ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  if (widget.showSystemPickerButton)
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(
                        const InAppDialogSelection(useSystemPicker: true),
                      ),
                      child: const Text(
                        'System Picker...',
                        style: TextStyle(
                          color: EighthPageColors.mutedText,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(color: EighthPageColors.secondaryText),
                    ),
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
