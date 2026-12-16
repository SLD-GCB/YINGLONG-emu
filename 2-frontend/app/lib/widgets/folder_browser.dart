import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// 应用内文件浏览：不依赖资源管理器（某些会话里根本没有 explorer.exe）。
Future<void> showFolderBrowser(BuildContext context, String path) {
  return showDialog<void>(
    context: context,
    builder: (_) => FolderBrowserDialog(initialPath: path),
  );
}

class FolderBrowserDialog extends StatefulWidget {
  const FolderBrowserDialog({super.key, required this.initialPath});

  final String initialPath;

  @override
  State<FolderBrowserDialog> createState() => _FolderBrowserDialogState();
}

class _FolderBrowserDialogState extends State<FolderBrowserDialog> {
  late String _path;
  List<FileSystemEntity> _entries = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _path = widget.initialPath;
    _reload();
  }

  void _reload() {
    final directory = Directory(_path);
    try {
      if (!directory.existsSync()) {
        directory.createSync(recursive: true);
      }
      final entries = directory.listSync()
        ..sort((a, b) {
          final aDir = a is Directory;
          final bDir = b is Directory;
          if (aDir != bDir) return aDir ? -1 : 1;
          return a.path.toLowerCase().compareTo(b.path.toLowerCase());
        });
      setState(() {
        _entries = entries;
        _error = null;
      });
    } catch (error) {
      setState(() {
        _entries = const [];
        _error = '$error';
      });
    }
  }

  void _enter(String path) {
    setState(() => _path = path);
    _reload();
  }

  String get _parent {
    final index = _path.lastIndexOf(RegExp(r'[\\/]'));
    return index <= 0 ? _path : _path.substring(0, index);
  }

  void _copyPath() {
    Clipboard.setData(ClipboardData(text: _path));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('路径已复制')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
      title: Row(
        children: [
          const Icon(Icons.folder_open, size: 20),
          const SizedBox(width: 8),
          const Text('文件浏览'),
          const Spacer(),
          IconButton(
            tooltip: '复制路径',
            onPressed: _copyPath,
            icon: const Icon(Icons.copy_all, size: 18),
          ),
        ],
      ),
      content: SizedBox(
        width: 760,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: '上一级',
                  onPressed: _path == _parent ? null : () => _enter(_parent),
                  icon: const Icon(Icons.arrow_upward, size: 18),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: SelectableText(
                    _path,
                    maxLines: 2,
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                ),
              ],
            ),
            const Divider(height: 12),
            Expanded(child: _content()),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
      ],
    );
  }

  Widget _content() {
    if (_error != null) {
      return Center(
        child: Text(
          '无法读取目录：$_error',
          style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
        ),
      );
    }
    if (_entries.isEmpty) {
      return Center(
        child: Text('目录为空', style: TextStyle(color: AppTheme.textSecondary)),
      );
    }
    return ListView.builder(
      itemCount: _entries.length,
      itemBuilder: (context, index) {
        final entity = _entries[index];
        final isDirectory = entity is Directory;
        final name = entity.path.split(RegExp(r'[\\/]')).last;
        final size = isDirectory ? '' : _formatSize((entity as File).lengthSync());
        return ListTile(
          dense: true,
          leading: Icon(
            isDirectory ? Icons.folder : Icons.insert_drive_file_outlined,
            size: 18,
            color: isDirectory ? Colors.amber : AppTheme.textSecondary,
          ),
          title: Text(name, style: const TextStyle(fontSize: 12)),
          subtitle: isDirectory ? null : Text(size, style: const TextStyle(fontSize: 10)),
          onTap: isDirectory
              ? () => _enter(entity.path)
              : () => Clipboard.setData(ClipboardData(text: entity.path)),
        );
      },
    );
  }

  static String _formatSize(int bytes) {
    if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GiB';
    if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).toStringAsFixed(1)} MiB';
    return '${(bytes / 1024).toStringAsFixed(0)} KiB';
  }
}
