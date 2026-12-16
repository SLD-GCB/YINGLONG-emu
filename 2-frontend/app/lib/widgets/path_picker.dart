import 'dart:io';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 路径选择模式。
enum PathPickerMode {
  /// 只能选文件夹。
  folder,

  /// 只能选文件（按 [PathPickerDialog.extensions] 过滤）。
  file,

  /// 文件和文件夹都能选：选中文件返回文件，否则返回当前文件夹。
  fileOrFolder,
}

/// 弹出文件夹选择器。
Future<String?> pickFolder(
  BuildContext context, {
  String title = '选择文件夹',
  String? initial,
}) {
  return showPathPicker(context, mode: PathPickerMode.folder, title: title, initial: initial);
}

/// 弹出文件或文件夹选择器（导入密钥：可选 prod.keys，也可选包含密钥的文件夹）。
Future<String?> pickFileOrFolder(
  BuildContext context, {
  String title = '选择文件或文件夹',
  String? initial,
  List<String> extensions = const [],
}) {
  return showPathPicker(
    context,
    mode: PathPickerMode.fileOrFolder,
    title: title,
    initial: initial,
    extensions: extensions,
  );
}

/// 弹出文件选择器。
Future<String?> pickFile(
  BuildContext context, {
  String title = '选择文件',
  String? initial,
  List<String> extensions = const [],
}) {
  return showPathPicker(
    context,
    mode: PathPickerMode.file,
    title: title,
    initial: initial,
    extensions: extensions,
  );
}

/// 不依赖第三方插件的文件/文件夹选择器。
///
/// Flutter 桌面端没有内置文件选择 API，而项目只依赖 `ffi`；这里用 `dart:io`
/// 直接浏览目录：Windows 顶部显示盘符，Linux/macOS 从 `/` 或家目录开始。
Future<String?> showPathPicker(
  BuildContext context, {
  required PathPickerMode mode,
  String title = '选择路径',
  String? initial,
  List<String> extensions = const [],
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => PathPickerDialog(
      mode: mode,
      title: title,
      initial: initial,
      extensions: extensions,
    ),
  );
}

class PathPickerDialog extends StatefulWidget {
  const PathPickerDialog({
    super.key,
    required this.mode,
    required this.title,
    this.initial,
    this.extensions = const [],
  });

  final PathPickerMode mode;
  final String title;
  final String? initial;
  final List<String> extensions;

  @override
  State<PathPickerDialog> createState() => _PathPickerDialogState();
}

class _PathPickerDialogState extends State<PathPickerDialog> {
  late String _current;
  String? _selectedFile;
  String? _error;
  List<FileSystemEntity> _entries = const [];
  final TextEditingController _pathController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _current = _initialDirectory();
    _pathController.text = _current;
    _refresh();
  }

  @override
  void dispose() {
    _pathController.dispose();
    super.dispose();
  }

  String _initialDirectory() {
    final initial = widget.initial?.trim() ?? '';
    if (initial.isNotEmpty) {
      final type = FileSystemEntity.typeSync(initial);
      if (type == FileSystemEntityType.directory) return initial;
      if (type == FileSystemEntityType.file) return File(initial).parent.path;
    }
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home != null && Directory(home).existsSync()) return home;
    return Platform.isWindows ? '${Platform.environment['SystemDrive'] ?? 'C:'}\\' : '/';
  }

  List<String> _drives() {
    if (!Platform.isWindows) return const ['/'];
    final drives = <String>[];
    for (var code = 'A'.codeUnitAt(0); code <= 'Z'.codeUnitAt(0); code++) {
      final drive = '${String.fromCharCode(code)}:\\';
      try {
        if (Directory(drive).existsSync()) drives.add(drive);
      } catch (_) {}
    }
    return drives;
  }

  void _refresh() {
    final directory = Directory(_current);
    if (!directory.existsSync()) {
      setState(() => _error = '目录不存在：$_current');
      return;
    }
    try {
      final entries = directory.listSync(followLinks: false)
        ..sort((a, b) {
          final aDir = a is Directory;
          final bDir = b is Directory;
          if (aDir != bDir) return aDir ? -1 : 1;
          return a.path.toLowerCase().compareTo(b.path.toLowerCase());
        });
      setState(() {
        _error = null;
        _entries = entries;
        _selectedFile = null;
        _pathController.text = _current;
      });
    } catch (error) {
      setState(() => _error = '无法读取目录：$error');
    }
  }

  void _enter(String path) {
    _current = path;
    _refresh();
  }

  void _up() {
    final parent = Directory(_current).parent;
    if (parent.path == _current) return;
    _enter(parent.path);
  }

  bool _visible(FileSystemEntity entity) {
    if (entity is Directory) return widget.mode != PathPickerMode.file;
    if (widget.mode == PathPickerMode.folder) return false;
    if (widget.extensions.isEmpty) return true;
    final name = entity.path.toLowerCase();
    return widget.extensions.any((extension) => name.endsWith('.${extension.toLowerCase()}'));
  }

  String _baseName(String path) {
    final parts = path.split(RegExp(r'[\\/]')).where((part) => part.isNotEmpty);
    return parts.isEmpty ? path : parts.last;
  }

  String get _confirmLabel {
    if (widget.mode == PathPickerMode.folder) return '选择此文件夹';
    if (widget.mode == PathPickerMode.file) return '选择此文件';
    return _selectedFile != null ? '导入此文件' : '导入此文件夹';
  }

  void _confirm() {
    if (widget.mode == PathPickerMode.folder) {
      Navigator.pop(context, _current);
      return;
    }
    if (widget.mode == PathPickerMode.file) {
      final file = _selectedFile;
      if (file != null) Navigator.pop(context, file);
      return;
    }
    Navigator.pop(context, _selectedFile ?? _current);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 620,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: '上一级',
                  icon: const Icon(Icons.arrow_upward, size: 18),
                  onPressed: _up,
                ),
                Expanded(
                  child: TextField(
                    controller: _pathController,
                    style: const TextStyle(fontSize: 12),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(),
                      hintText: '路径',
                    ),
                    onSubmitted: (value) {
                      final path = value.trim();
                      if (path.isEmpty) return;
                      if (FileSystemEntity.isDirectorySync(path)) {
                        _enter(path);
                      } else if (FileSystemEntity.isFileSync(path)) {
                        setState(() => _selectedFile = path);
                      }
                    },
                  ),
                ),
              ],
            ),
            if (Platform.isWindows)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  height: 30,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final drive in _drives())
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: ActionChip(
                            label: Text(drive, style: const TextStyle(fontSize: 11)),
                            onPressed: () => _enter(drive),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: _error != null
                    ? Center(
                        child: Text(_error!,
                            style: const TextStyle(fontSize: 12, color: Colors.orangeAccent)))
                    : ListView.builder(
                        itemCount: _entries.length,
                        itemBuilder: (context, index) {
                          final entity = _entries[index];
                          if (!_visible(entity)) return const SizedBox.shrink();
                          final isDirectory = entity is Directory;
                          final selected = !isDirectory && _selectedFile == entity.path;
                          return ListTile(
                            dense: true,
                            selected: selected,
                            leading: Icon(
                              isDirectory ? Icons.folder : Icons.insert_drive_file,
                              size: 18,
                              color: isDirectory
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                            title: Text(_baseName(entity.path),
                                style: const TextStyle(fontSize: 13)),
                            onTap: () {
                              if (isDirectory) {
                                _enter(entity.path);
                              } else {
                                setState(() => _selectedFile = entity.path);
                              }
                            },
                            onLongPress: () => setState(() => _selectedFile = entity.path),
                          );
                        },
                      ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              widget.mode == PathPickerMode.folder
                  ? '当前文件夹：$_current'
                  : (_selectedFile == null
                      ? '当前文件夹：$_current（未选文件时导入整个文件夹）'
                      : '已选择文件：$_selectedFile'),
              style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(onPressed: _confirm, child: Text(_confirmLabel)),
      ],
    );
  }
}
