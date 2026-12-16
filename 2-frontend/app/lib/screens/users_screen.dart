import 'package:flutter/material.dart';

import '../models/user_profile.dart';
import '../services/profile_store.dart';
import '../theme/app_theme.dart';

const _profileColors = <Color>[
  Color(0xFFE57373),
  Color(0xFF64B5F6),
  Color(0xFF81C784),
  Color(0xFFFFB74D),
  Color(0xFFBA68C8),
  Color(0xFF4DB6AC),
];

/// Local user accounts: list, create, rename and delete.
class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  final ProfileStore _store = ProfileStore.instance;

  @override
  void initState() {
    super.initState();
    _store.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _create() async {
    final controller = TextEditingController();
    var colorIndex = 0;
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('新建用户'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '昵称',
                  hintText: '输入玩家昵称',
                ),
              ),
              const SizedBox(height: 16),
              const Text('头像颜色', style: TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (var index = 0; index < _profileColors.length; index++)
                    GestureDetector(
                      onTap: () => setDialogState(() => colorIndex = index),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: _profileColors[index],
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colorIndex == index
                                ? Colors.white
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('创建'),
            ),
          ],
        ),
      ),
    );
    if (created == true) {
      await _store.create(controller.text, colorIndex);
      if (mounted) setState(() {});
    }
  }

  Future<void> _rename(UserProfile profile) async {
    final controller = TextEditingController(text: profile.name);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重命名用户'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (value != null && value.trim().isNotEmpty) {
      await _store.rename(profile.id, value);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final profiles = _store.profiles;
    return Scaffold(
      appBar: AppBar(
        title: const Text('用户'),
        actions: [
          IconButton(
            tooltip: '新建用户',
            onPressed: _create,
            icon: const Icon(Icons.person_add_alt_1),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              '启动游戏前会在这几个账号中选择一个进入。',
              style: TextStyle(fontSize: 12),
            ),
          ),
          for (final profile in profiles)
            Card(
              color: AppTheme.surface,
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: _profileColors[
                      profile.color % _profileColors.length],
                  child: Text(
                    profile.name.substring(0, 1),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                title: Text(profile.name),
                subtitle: Text(
                  profile.id,
                  style: const TextStyle(fontSize: 10),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_store.selectedId == profile.id)
                      const Padding(
                        padding: EdgeInsets.only(right: 8),
                        child: Icon(Icons.check_circle, size: 18),
                      ),
                    IconButton(
                      tooltip: '重命名',
                      onPressed: () => _rename(profile),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                    ),
                    IconButton(
                      tooltip: '删除',
                      onPressed: profiles.length <= 1
                          ? null
                          : () async {
                              await _store.remove(profile.id);
                              if (mounted) setState(() {});
                            },
                      icon: const Icon(Icons.delete_outline, size: 18),
                    ),
                  ],
                ),
                onTap: () async {
                  await _store.select(profile.id);
                  if (mounted) setState(() {});
                },
              ),
            ),
        ],
      ),
    );
  }
}
