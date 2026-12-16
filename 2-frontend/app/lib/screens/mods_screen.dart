import 'package:flutter/material.dart';

import '../ffi/eden_ffi.dart';
import '../services/cheat_store.dart';
import '../theme/app_theme.dart';

/// Lists the LayeredFS / cheat packages installed for one title and lets the
/// user choose which cheats are enabled when the game starts.
class ModsScreen extends StatefulWidget {
  const ModsScreen({super.key, required this.titleId, this.gameName = ''});

  final String titleId;
  final String gameName;

  @override
  State<ModsScreen> createState() => _ModsScreenState();
}

class _ModsScreenState extends State<ModsScreen> {
  List<Map<String, dynamic>> _mods = const [];
  Set<String> _enabled = <String>{};
  bool _loading = true;

  void _reload() {
    final mods = EdenFfi.instance.listMods(widget.titleId);
    if (!mounted) return;
    setState(() {
      _mods = mods;
      _loading = false;
    });
  }

  @override
  void initState() {
    super.initState();
    _enabled = CheatStore.loadEnabled(widget.titleId);
    _reload();
  }

  Future<void> _remove(Map<String, dynamic> mod) async {
    final name = mod['name'] as String? ?? '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除补丁'),
        content: Text('确定删除「$name」？'),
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
    if (confirmed == true) {
      EdenFfi.instance.removeMod(widget.titleId, name);
      _reload();
    }
  }

  Widget _badge(String text, Color color) {
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.25),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: const TextStyle(fontSize: 10)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(widget.gameName.isEmpty
            ? '补丁 / 金手指'
            : '补丁 / 金手指 · ${widget.gameName}'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _mods.isEmpty
              ? Center(
                  child: Text('还没有安装补丁或金手指',
                      style: TextStyle(color: AppTheme.textSecondary)),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      color: AppTheme.surface,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Icon(Icons.info_outline,
                                size: 18, color: AppTheme.textSecondary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '在这里选择游戏启动时要启用的金手指。'
                                '开关在启动前设置，启动游戏后生效；'
                                '运行中不会修改，游戏页右上角 </> 只显示已启用的条目。',
                                style: TextStyle(
                                    fontSize: 12,
                                    height: 1.5,
                                    color: AppTheme.textSecondary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final mod in _mods) _buildMod(mod),
                  ],
                ),
    );
  }

  Widget _buildMod(Map<String, dynamic> mod) {
    final romfs = mod['romfs'] == true;
    final exefs = mod['exefs'] == true;
    final cheats = mod['cheats'] == true;
    final cheatList = CheatStore.entriesForMod(mod);
    final title = mod['name'] as String? ?? '';
    final displayTitle = title == 'cheats' ? '金手指' : title;
    return Card(
      color: AppTheme.surface,
      child: ExpansionTile(
        leading: Icon(
          cheats
              ? Icons.code
              : romfs
                  ? Icons.extension
                  : Icons.folder_zip_outlined,
          color: AppTheme.accent,
        ),
        title: Text(displayTitle),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            children: [
              if (romfs) _badge('romfs', AppTheme.accent),
              if (exefs) _badge('exefs', AppTheme.accent),
              if (cheats)
                _badge('金手指 ${cheatList.length} 条', const Color(0xFF9C6ADE)),
              _badge('${mod['files'] ?? 0} 个文件', AppTheme.textSecondary),
            ],
          ),
        ),
        trailing: IconButton(
          tooltip: '删除',
          onPressed: () => _remove(mod),
          icon: const Icon(Icons.delete_outline),
        ),
        children: [
          for (final cheat in cheatList)
            SwitchListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(left: 64, right: 12),
              value: _enabled.contains(cheat.key),
              onChanged: (value) {
                setState(() {
                  if (value) {
                    _enabled.add(cheat.key);
                  } else {
                    _enabled.remove(cheat.key);
                  }
                });
                CheatStore.setEnabled(widget.titleId, cheat.key, value);
              },
              title: Text(cheat.name, style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }
}
