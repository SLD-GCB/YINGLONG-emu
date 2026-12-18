import 'dart:io';

import 'package:flutter/material.dart';

import '../ffi/eden_ffi.dart';
import '../models/game_entry.dart';
import '../theme/app_theme.dart';
import '../widgets/folder_browser.dart';
import 'game_screen.dart';

/// 游戏详情：路径、Title ID、版本、更新/DLC/补丁列表、校验与删除。
class GameDetailScreen extends StatefulWidget {
  const GameDetailScreen({super.key, required this.game, this.onChanged});

  final GameEntry game;

  /// 删除更新等改动后通知游戏库重新扫描。
  final VoidCallback? onChanged;

  @override
  State<GameDetailScreen> createState() => _GameDetailScreenState();
}

class _GameDetailScreenState extends State<GameDetailScreen> {
  GameEntry get game => widget.game;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(game.name, overflow: TextOverflow.ellipsis),
      ),
      body: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: AppTheme.surfaceAlt,
                borderRadius: BorderRadius.circular(8),
              ),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              child: game.iconPath != null && File(game.iconPath!).existsSync()
                  ? Image.file(File(game.iconPath!), fit: BoxFit.cover)
                  : const Icon(Icons.videogame_asset, size: 40),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    game.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  _kv('标题 ID', game.titleId),
                  _kv(
                    '版本',
                    game.displayVersion.isEmpty ? '未知' : game.displayVersion,
                  ),
                  _kv('路径', game.basePath),
                  if (game.developer.isNotEmpty) _kv('开发商', game.developer),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: _launch,
              icon: const Icon(Icons.play_arrow),
              label: const Text('启动'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        _section(
          context,
          '更新',
          (game.hasExternalUpdate ? 1 : 0) + (game.hasEmbeddedUpdate ? 1 : 0),
          children: [
            if (game.hasExternalUpdate)
              ListTile(
                dense: true,
                leading: const Icon(Icons.system_update_alt),
                title: Text(game.updateVersion),
                subtitle: Text(game.updatePath!),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('自动应用', style: TextStyle(fontSize: 11)),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: '移除更新',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: _removeUpdate,
                    ),
                  ],
                ),
              ),
            if (game.hasEmbeddedUpdate)
              ListTile(
                dense: true,
                leading: const Icon(Icons.system_update_alt),
                title: Text(game.embeddedUpdateVersion),
                subtitle: const Text('整合包内置'),
              ),
            if (!game.hasUpdate)
              const ListTile(dense: true, title: Text('未检测到更新')),
          ],
        ),
        _section(
          context,
          'DLC',
          game.dlcPaths.length + game.embeddedDlcIds.length,
          children: [
            for (final path in game.dlcPaths)
              ListTile(
                dense: true,
                leading: const Icon(Icons.extension),
                title: Text(path.split(RegExp(r'[\\/]')).last),
                subtitle: Text(path),
              ),
            for (final id in game.embeddedDlcIds)
              ListTile(
                dense: true,
                leading: const Icon(Icons.extension),
                title: const Text('内置 DLC'),
                subtitle: Text('整合包内置 · $id'),
              ),
            if (!game.hasDlc)
              const ListTile(dense: true, title: Text('未检测到 DLC')),
          ],
        ),
        _section(
          context,
          '补丁 / Mod',
          game.modPaths.length,
          children: [
            for (final path in game.modPaths)
              ListTile(
                dense: true,
                leading: const Icon(Icons.build),
                title: Text(path.split(RegExp(r'[\\/]')).last),
                subtitle: Text(path),
              ),
            if (game.modPaths.isEmpty)
              const ListTile(dense: true, title: Text('未检测到补丁')),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _verifyFiles,
              icon: const Icon(Icons.verified_outlined),
              label: const Text('校验文件'),
            ),
            OutlinedButton.icon(
              onPressed: _openFolder,
              icon: const Icon(Icons.folder_open),
              label: const Text('打开文件夹'),
            ),
            OutlinedButton.icon(
              onPressed: _openSaveDir,
              icon: const Icon(Icons.save_outlined),
              label: const Text('存档目录'),
            ),
          ],
        ),
      ],
    );
  }

  // ------------------------------------------------------------- 动作实现

  Future<void> _launch() async {
    if (!EdenFfi.instance.ensureLoaded()) {
      _toast('eden_host 未加载，无法启动');
      return;
    }
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => GameScreen(game: game)));
  }

  Future<void> _openFolder() async {
    final isFile = File(game.basePath).existsSync();
    final target = isFile ? game.basePath : _parentOf(game.basePath);
    if (!isFile && !Directory(target).existsSync()) {
      _toast('目录不存在：$target');
      return;
    }
    _open(target, selectFile: isFile);
  }

  Future<void> _openSaveDir() async {
    if (!EdenFfi.instance.ensureLoaded()) {
      _toast('eden_host 未加载，读不到存档目录');
      return;
    }
    final directories = EdenFfi.instance.dataDirectories();
    var root = directories['save'] ?? '';
    if (root.isEmpty) {
      final nand = directories['nand'] ?? '';
      if (nand.isNotEmpty) {
        root = '$nand\\user\\save';
      }
    }
    if (root.isEmpty) {
      _toast('读不到存档目录，请先运行一次游戏');
      return;
    }
    try {
      Directory(root).createSync(recursive: true);
    } catch (_) {
      // 目录已存在或无法创建时继续尝试打开。
    }
    _open(root);
  }

  /// 一律用应用内文件浏览（会话里可能根本没有 explorer.exe）。
  void _open(String path, {bool selectFile = false}) {
    final directory = File(path).existsSync() ? _parentOf(path) : path;
    showFolderBrowser(context, directory);
  }

  Future<void> _verifyFiles() async {
    final targets = <String>[
      game.basePath,
      if (game.updatePath != null) game.updatePath!,
      ...game.dlcPaths,
      ...game.modPaths,
    ];

    final lines = <String>[];
    var failures = 0;
    for (final path in targets) {
      final file = File(path);
      if (!file.existsSync()) {
        lines.add('缺失  ${_nameOf(path)}');
        failures++;
        continue;
      }
      final size = file.lengthSync();
      if (size == 0) {
        lines.add('空文件  ${_nameOf(path)}');
        failures++;
        continue;
      }
      final problem = _probeHeader(file, path);
      if (problem != null) {
        lines.add('$problem  ${_nameOf(path)}');
        failures++;
        continue;
      }
      lines.add('正常  ${_nameOf(path)}  ${_formatSize(size)}');
    }

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          failures == 0 ? '校验通过（${targets.length} 个文件）' : '发现 $failures 个问题',
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final line in lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(line, style: const TextStyle(fontSize: 12)),
                  ),
                const SizedBox(height: 8),
                Text(
                  '说明：这里只检查文件是否完整、文件头是否与扩展名匹配；深度校验需要引擎解析 NCA。',
                  style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  /// 目前没有 NCA 解析，只做文件头魔数检查，能挡住改扩展名和明显损坏。
  String? _probeHeader(File file, String path) {
    final extension = path.split('.').last.toLowerCase();
    RandomAccessFile? handle;
    try {
      handle = file.openSync();
      String? expected;
      int offset = 0;
      switch (extension) {
        case 'nsp':
          expected = 'PFS0';
        case 'xci':
          expected = 'HEAD';
          offset = 0x100;
        case 'nro':
          expected = 'NRO0';
        case 'nsz':
        case 'xcz':
          return null; // 压缩容器暂不校验魔数
      }
      if (expected == null) return '未知格式';
      handle.setPositionSync(offset);
      final magic = handle.readSync(4);
      if (magic.length < 4 || String.fromCharCodes(magic) != expected) {
        return '文件头不是 $expected';
      }
      return null;
    } catch (_) {
      return '读取失败';
    } finally {
      handle?.closeSync();
    }
  }

  Future<void> _removeUpdate() async {
    final path = game.updatePath;
    if (path == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('移除更新？'),
        content: Text('会删除这个文件：\n$path\n\n删除后游戏回到本体版本，无法撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
      if (!mounted) return;
      setState(() {
        game.updatePath = null;
        game.updateVersion = '';
      });
      widget.onChanged?.call();
      _toast('已移除更新');
    } on FileSystemException catch (error) {
      _toast('删除失败：${error.message}');
    }
  }

  // ---------------------------------------------------------------- 小工具

  static String _parentOf(String path) {
    final index = path.lastIndexOf(RegExp(r'[\\/]'));
    return index <= 0 ? path : path.substring(0, index);
  }

  static String _nameOf(String path) => path.split(RegExp(r'[\\/]')).last;

  static String _formatSize(int bytes) {
    if (bytes >= 1 << 30)
      return '${(bytes / (1 << 30)).toStringAsFixed(1)} GiB';
    if (bytes >= 1 << 20)
      return '${(bytes / (1 << 20)).toStringAsFixed(1)} MiB';
    return '${(bytes / 1024).toStringAsFixed(0)} KiB';
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _kv(String key, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              key,
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
          ),
          Expanded(
            child: SelectableText(value, style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _section(
    BuildContext context,
    String title,
    int count, {
    required List<Widget> children,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ExpansionTile(
        initiallyExpanded: count > 0,
        title: Text('$title（$count）'),
        children: children,
      ),
    );
  }
}
