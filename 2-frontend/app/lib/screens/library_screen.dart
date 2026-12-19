import 'dart:io';

import 'package:flutter/material.dart';

import '../ffi/eden_ffi.dart';
import '../models/game_entry.dart';
import '../services/library_store.dart';
import '../services/profile_store.dart';
import '../theme/app_theme.dart';
import '../widgets/folder_browser.dart';
import '../widgets/game_card.dart';
import '../widgets/path_picker.dart';
import 'game_detail_screen.dart';
import 'mods_screen.dart';
import 'game_screen.dart';
import 'settings_screen.dart';

/// Game library: covers, names and update/DLC badges grouped by title id.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final LibraryStore _store = LibraryStore.instance;
  bool _grid = true;
  bool _busy = false;
  String _status = '';
  String _query = '';
  Map<String, dynamic>? _versions;
  bool _versionsLoaded = false;

  @override
  void initState() {
    super.initState();
    _store.onChanged = () {
      if (mounted) setState(() {});
    };
    _store.loadDirectories();
    _refresh();
    _loadVersions();
  }

  List<GameEntry> get _games {
    final games = _store.index.games;
    if (_query.isEmpty) return games;
    final query = _query.toLowerCase();
    return games
        .where((game) =>
            game.name.toLowerCase().contains(query) ||
            game.titleId.toLowerCase().contains(query))
        .toList();
  }

  Future<void> _addDirectory() async {
    final path = await pickFolder(context, title: '添加游戏目录');
    if (path == null || path.isEmpty || !mounted) return;
    final count = _store.addDirectory(path);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(count > 0
          ? '已添加 $count 个条目'
          : (_store.lastError ?? '该目录下没有找到游戏')),
    ));
    if (count > 0) {
      _store.hydrateMetadata();
    }
  }

  Future<void> _import({required bool keys}) async {
    final path = keys
        ? await pickFileOrFolder(
            context,
            title: '导入密钥（文件或文件夹）',
            extensions: const ['keys'],
          )
        : await pickFolder(context, title: '选择固件目录');
    if (path == null || path.isEmpty || !mounted) return;

    if (!EdenFfi.instance.ensureLoaded()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('宿主未加载')),
      );
      return;
    }

    final result = keys
        ? EdenFfi.instance.importKeys(path)
        : EdenFfi.instance.importFirmware(path);
    if (!mounted) return;
    final reason = EdenFfi.instance.lastError();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(result > 0
          ? '已导入 $result 个文件'
          : 'Import failed: ${reason.isEmpty ? 'unknown error' : reason}'),
    ));
    if (result > 0) {
      _loadVersions();
      if (keys) {
        _refresh();
      }
    }
  }

  Future<void> _loadVersions() async {
    Map<String, dynamic>? info;
    await Future<void>.delayed(Duration.zero);
    if (EdenFfi.instance.ensureLoaded()) {
      info = EdenFfi.instance.versionInfo();
    }
    if (!mounted) return;
    setState(() {
      _versions = info;
      _versionsLoaded = true;
    });
  }

  String get _versionLabel {
    if (!_versionsLoaded) {
      return '固件/Key 读取中…';
    }
    final info = _versions;
    if (info == null) {
      return '固件/Key 未检测';
    }
    final firmware = (info['firmware'] as String? ?? '').trim();
    final keyHex = (info['keygen_hex'] as String? ?? '').trim();
    final firmwareText = firmware.isEmpty ? '固件未安装' : '固件 $firmware';
    final keyText = keyHex.isEmpty ? 'Key未检测' : 'KeyGen 0x$keyHex';
    return '$firmwareText · $keyText';
  }

  Future<void> _showVersions() async {
    await _loadVersions();
    if (!mounted) return;
    final info = _versions;
    final firmware = (info?['firmware'] as String? ?? '').trim();
    final keyHex = (info?['keygen_hex'] as String? ?? '').trim();
    final keygen = info?['keygen'];
    final firmwareText = info == null
        ? '未检测'
        : (firmware.isEmpty ? '未安装' : firmware);
    final keyText = keyHex.isEmpty
        ? '未检测'
        : 'KeyGen 0x$keyHex${keygen is int && keygen >= 0 ? ' ($keygen)' : ''}';
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('固件与 Key 版本'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _versionRow('固件版本', firmwareText),
            const SizedBox(height: 8),
            _versionRow('Key版本', keyText),
            const SizedBox(height: 12),
            const Text(
              'Key版本取 prod.keys 中最高的 master_key 代号。',
              style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Widget _versionRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 80,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
          ),
        ),
        Expanded(child: Text(value, style: const TextStyle(fontSize: 13))),
      ],
    );
  }

  Future<void> _refresh({bool force = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = force ? '正在强制重读元数据…' : '正在扫描游戏目录…';
    });
    final started = DateTime.now();
    try {
      _store.rescan();
      if (mounted) setState(() {});
      await _store.hydrateMetadata(
        force: force,
        onProgress: (done, total) {
          if (mounted) {
            setState(() => _status = '读取元数据 $done/$total');
          }
        },
      );
      if (mounted) {
        final mods = _store.installMods();
        final elapsed = DateTime.now().difference(started);
        if (elapsed < const Duration(milliseconds: 600)) {
          await Future<void>.delayed(const Duration(milliseconds: 600) - elapsed);
        }
        setState(() {
          _status = '完成：共 ${_store.index.games.length} 个游戏，补丁 $mods 个';
          _busy = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_status)),
        );
      }
    } finally {
      if (mounted && _busy) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openGame(GameEntry game) async {
    final profiles = ProfileStore.instance;
    await profiles.load();
    if (profiles.profiles.length > 1) {
      final chosen = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('选择进入的账号'),
          children: [
            for (final profile in profiles.profiles)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, profile.id),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 14,
                      child: Text(profile.name.substring(0, 1)),
                    ),
                    const SizedBox(width: 12),
                    Text(profile.name),
                  ],
                ),
              ),
          ],
        ),
      );
      if (chosen == null) return;
      await profiles.select(chosen);
    }
    final active = profiles.selected;
    if (active != null) {
      await profiles.markUsed(active.id);
    }
    if (!mounted) return;
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => GameScreen(game: game)))
        .then((_) => setState(() {}));
  }

  void _openDetails(GameEntry game) {
    Navigator.of(context)
        .push(MaterialPageRoute(
          builder: (_) => GameDetailScreen(game: game, onChanged: _refresh),
        ))
        .then((_) => setState(() {}));
  }

  void _openMods(GameEntry game) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ModsScreen(titleId: game.titleId, gameName: game.name),
    ));
  }

  void _openSettings(GameEntry game) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text('游戏设置（${game.titleId}）')),
        body: SettingsScreen(titleId: game.titleId),
      ),
    ));
  }

  void _openFolder(GameEntry game) {
    final index = game.basePath.lastIndexOf(RegExp(r'[\\/]'));
    showFolderBrowser(context, index <= 0 ? game.basePath : game.basePath.substring(0, index));
  }

  @override
  Widget build(BuildContext context) {
    final games = _games;
    final error = _store.lastError;

    return Scaffold(
      appBar: AppBar(
        title: const Text('游戏库'),
        actions: [
          IconButton(
            tooltip: '添加游戏目录',
            onPressed: _addDirectory,
            icon: const Icon(Icons.create_new_folder_outlined),
          ),
          IconButton(
            tooltip: '导入密钥',
            onPressed: () => _import(keys: true),
            icon: const Icon(Icons.vpn_key_outlined),
          ),
          IconButton(
            tooltip: '导入固件',
            onPressed: () => _import(keys: false),
            icon: const Icon(Icons.system_update_alt),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Tooltip(
              message: '点击查看固件与 Key 版本',
              child: TextButton.icon(
                onPressed: _showVersions,
                icon: const Icon(Icons.info_outline, size: 16),
                label: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 240),
                  child: Text(
                    _versionLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.textPrimary,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '刷新游戏库',
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: '强制重读元数据',
            onPressed: _busy ? null : () => _refresh(force: true),
            icon: const Icon(Icons.autorenew),
          ),
          IconButton(
            tooltip: _grid ? '切换为列表' : '切换为网格',
            onPressed: () => setState(() => _grid = !_grid),
            icon: Icon(_grid ? Icons.view_list : Icons.grid_view),
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              decoration: const InputDecoration(
                isDense: true,
                hintText: '搜索游戏名或 Title ID',
                prefixIcon: Icon(Icons.search, size: 18),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  error,
                  style: const TextStyle(fontSize: 11, color: Colors.orangeAccent),
                ),
              ),
            ),
          Expanded(
            child: games.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('游戏库为空',
                            style: TextStyle(color: AppTheme.textSecondary)),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: _addDirectory,
                          icon: const Icon(Icons.create_new_folder_outlined),
                          label: const Text('添加游戏目录'),
                        ),
                      ],
                    ),
                  )
                : _grid
                    ? GridView.builder(
                        padding: const EdgeInsets.all(16),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 260,
                          mainAxisExtent: 300,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                        itemCount: games.length,
                        itemBuilder: (context, position) => GameCard(
                          game: games[position],
                          onPlay: () => _openGame(games[position]),
                          onOpenFolder: () => _openFolder(games[position]),
                          onSettings: () => _openSettings(games[position]),
                          onDetails: () => _openDetails(games[position]),
                          onMods: () => _openMods(games[position]),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: games.length,
                        itemBuilder: (context, position) {
                          final game = games[position];
                          return ListTile(
                            leading: SizedBox(
                              width: 56,
                              height: 56,
                              child: game.iconPath != null &&
                                      File(game.iconPath!).existsSync()
                                  ? Image.file(File(game.iconPath!), fit: BoxFit.cover)
                                  : const Icon(Icons.videogame_asset_outlined),
                            ),
                            title: Text(game.name),
                            subtitle: Text(
                              '${game.titleId}   ${game.displayVersion}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            onTap: () => _openDetails(game),
                            trailing: IconButton(
                              tooltip: '启动',
                              onPressed: () => _openGame(game),
                              icon: const Icon(Icons.play_arrow),
                            ),
                          );
                        },
                      ),
          ),
        ],
        ),
        if (_busy)
          Positioned.fill(
            child: IgnorePointer(
              child: Center(child: _progressCard()),
            ),
          ),
      ],
      ),
    );
  }

  Widget _progressCard() {
    return Card(
      color: AppTheme.surface,
      elevation: 6,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(_status, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
