import 'dart:io';

import 'package:flutter/material.dart';

import '../ffi/eden_ffi.dart';
import '../generated/enum_options.dart';
import '../i18n/zh_labels.dart';
import '../services/config_store.dart';
import '../theme/app_theme.dart';
import '../widgets/path_picker.dart';

const _commonKeys = <String>{
  'airplane_mode',
  'online_account',
  'language_index',
  'backend',
  'vulkan_device',
  'resolution_setup',
  'scaling_filter',
  'anti_aliasing',
  'max_anisotropy',
  'use_vsync',
  'use_multi_core',
  'use_speed_limit',
  'speed_limit',
  'volume',
  'audio_muted',
  'cpu_accuracy',
};
const _hiddenSections = <String>{'Debug', 'Dumping', 'Screenshot', 'Web Service', 'Applet'};
const _deviceKeys = {
  'input_device',
  'output_device',
  'ir_sensor_device',
  'motion_device',
  'touch_device',
};

/// 设置页：全局配置或游戏独立配置的完整设置页。
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.titleId});

  /// 非空时表示游戏设置页；页内“独立配置”开关控制使用独立配置或全局配置。
  final String? titleId;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late ConfigStore _store;
  bool _perGameEnabled = false;
  bool _toggling = false;
  String _query = '';
  bool _dirty = false;
  bool _advanced = false;
  List<VulkanDevice> _devices = const [];

  @override
  void initState() {
    super.initState();
    final titleId = widget.titleId;
    if (titleId != null && titleId.isNotEmpty) {
      _perGameEnabled = ConfigStore.isGameEnabled(titleId);
      _store = _perGameEnabled
          ? ConfigStore.forFile(ConfigStore.gameConfigPath(titleId))
          : ConfigStore.instance;
    } else {
      _store = ConfigStore.instance;
    }
    _store.load();
    _loadDevices();
  }

  Future<void> _loadDevices() async {
    final devices = EdenFfi.instance.listVulkanDevices();
    if (devices.isNotEmpty && mounted) {
      setState(() => _devices = devices);
    }
  }

  void _markDirty() => setState(() => _dirty = true);

  void _applyPreset(String preset) {
    final values = switch (preset) {
      'performance' => <String, String>{
          'resolution_setup': '2',
          'anti_aliasing': '0',
          'max_anisotropy': '0',
        },
      'quality' => <String, String>{
          'resolution_setup': '6',
          'anti_aliasing': '2',
          'max_anisotropy': '4',
        },
      _ => <String, String>{
          'resolution_setup': '3',
          'anti_aliasing': '1',
          'max_anisotropy': '2',
        },
    };
    for (final section in _store.sections) {
      for (final item in section.items) {
        final value = values[item.key];
        if (value != null) item.value = value;
      }
    }
    setState(() => _dirty = true);
  }

  Widget _settingsControls() {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            const Text('预设', style: TextStyle(fontSize: 12)),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => _applyPreset('performance'),
              child: const Text('性能'),
            ),
            const SizedBox(width: 6),
            OutlinedButton(
              onPressed: () => _applyPreset('balanced'),
              child: const Text('均衡'),
            ),
            const SizedBox(width: 6),
            OutlinedButton(
              onPressed: () => _applyPreset('quality'),
              child: const Text('画质'),
            ),
            const Spacer(),
            const Text('高级', style: TextStyle(fontSize: 12)),
            Switch(
              value: _advanced,
              onChanged: (value) => setState(() => _advanced = value),
            ),
          ],
        ),
      ),
    );
  }
  Widget _gpuCard() {
    ConfigItem? deviceItem;
    for (final section in _store.sections) {
      for (final item in section.items) {
        if (item.key == 'vulkan_device') {
          deviceItem = item;
          break;
        }
      }
    }
    if (deviceItem == null) return const SizedBox.shrink();

    final current = int.tryParse(deviceItem.value) ?? 0;
    final valid = _devices.any((device) => device.index == current);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(Icons.memory, color: AppTheme.accent),
        title: const Text('显卡（Vulkan 设备）'),
        subtitle: const Text('游戏画面由这里选择的 GPU 渲染；核显/独显按名称选择'),
        trailing: DropdownButton<int>(
          value: valid ? current : _devices.first.index,
          items: [
            for (final device in _devices)
              DropdownMenuItem(value: device.index, child: Text(device.label)),
          ],
          onChanged: (value) {
            if (value == null) return;
            deviceItem!.value = '$value';
            setState(() => _dirty = true);
          },
        ),
      ),
    );
  }

  Future<bool> _persist({bool announce = true}) async {
    final ok = await _store.save();
    if (!mounted) return ok;
    if (ok) {
      setState(() => _dirty = false);
    }
    if (announce) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ok ? '设置已保存（下次启动游戏生效）' : (_store.error ?? '保存失败'))),
      );
    }
    return ok;
  }

  Future<void> _save() async {
    await _persist();
  }

  Future<void> _togglePerGame(bool enable) async {
    final titleId = widget.titleId;
    if (titleId == null || titleId.isEmpty || _toggling) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _toggling = true);
    try {
      if (_dirty) {
        final saved = await _persist(announce: false);
        if (!saved) {
          messenger.showSnackBar(
            SnackBar(content: Text(_store.error ?? '保存失败，无法切换独立配置')),
          );
          return;
        }
      }

      if (enable) {
        final gamePath = ConfigStore.gameConfigPath(titleId);
        if (gamePath.isEmpty) {
          messenger.showSnackBar(const SnackBar(content: Text('无法确定独立配置路径')));
          return;
        }
        final gameStore = ConfigStore.forFile(gamePath);
        if (File(gamePath).existsSync()) {
          gameStore.load();
        } else {
          gameStore.copySectionsFrom(_store);
        }
        if (!await gameStore.save()) {
          messenger.showSnackBar(
            SnackBar(content: Text(gameStore.error ?? '创建独立配置失败')),
          );
          return;
        }

        final marker = File(ConfigStore.gameEnabledMarkerPath(titleId));
        marker.parent.createSync(recursive: true);
        marker.writeAsStringSync('');
        if (!mounted) return;
        setState(() {
          _store = gameStore;
          _perGameEnabled = true;
          _dirty = false;
        });
        messenger.showSnackBar(const SnackBar(content: Text('已启用本游戏独立配置')));
      } else {
        final marker = File(ConfigStore.gameEnabledMarkerPath(titleId));
        if (marker.existsSync()) marker.deleteSync();
        ConfigStore.instance.load();
        if (!mounted) return;
        setState(() {
          _store = ConfigStore.instance;
          _perGameEnabled = false;
          _dirty = false;
        });
        messenger.showSnackBar(const SnackBar(content: Text('已关闭独立配置，使用全局设置')));
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('切换独立配置失败：$e')));
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
  }

  void _reload() {
    setState(() {
      _store.load();
      _dirty = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isPerGame = widget.titleId?.isNotEmpty == true;
    final sections = <ConfigSection>[];
    for (final section in _store.sections) {
      if (_hiddenSections.contains(section.name)) continue;
      final items = <ConfigItem>[];
      for (final item in section.items) {
        // `key\default` are engine markers, not user-editable settings.
        if (item.key.contains('\\')) continue;
        if (!_advanced) {
          if (!_commonKeys.contains(item.key)) continue;
          if (item.key == 'vulkan_device' && _devices.isNotEmpty) continue;
        }
        if (_query.isNotEmpty) {
          final q = _query.toLowerCase();
          final matches = item.key.toLowerCase().contains(q) ||
              zhSetting(item.key).contains(_query) ||
              section.name.toLowerCase().contains(q) ||
              zhSection(section.name).contains(_query);
          if (!matches) continue;
        }
        items.add(item);
      }
      if (items.isNotEmpty) {
        sections.add(ConfigSection(section.name)..items.addAll(items));
      }
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Text(
                isPerGame ? '游戏设置（${widget.titleId}）' : '设置',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (_dirty) ...[
                const SizedBox(width: 8),
                const Text('· 有未保存修改',
                    style: TextStyle(fontSize: 11, color: Colors.orangeAccent)),
              ],
              const SizedBox(width: 16),
              Expanded(
                child: SizedBox(
                  height: 34,
                  child: TextField(
                    onChanged: (value) => setState(() => _query = value),
                    decoration: InputDecoration(
                      hintText: '搜索配置项（支持中文名）',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      isDense: true,
                      filled: true,
                      fillColor: AppTheme.surfaceAlt,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              TextButton.icon(
                onPressed: _reload,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('重新读取'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.save, size: 16),
                label: const Text('保存设置'),
              ),
            ],
          ),
        ),
        if (isPerGame)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Row(
              children: [
                Icon(Icons.tune, size: 16, color: AppTheme.accent),
                const SizedBox(width: 6),
                const Text('独立配置', style: TextStyle(fontSize: 13)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _perGameEnabled
                        ? '开：仅此游戏使用自己的设置'
                        : '关：使用全局设置（在此修改会保存到全局）',
                    style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                  ),
                ),
                Switch(
                  value: _perGameEnabled,
                  onChanged: _toggling ? null : _togglePerGame,
                ),
              ],
            ),
          ),
        if (_store.error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(_store.error!,
                  style: const TextStyle(fontSize: 11, color: Colors.orangeAccent)),
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _settingsControls(),
              if (_devices.isNotEmpty) _gpuCard(),
              for (final section in sections)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ExpansionTile(
                    title: Text(zhSection(section.name)),
                    subtitle: Text('${section.items.length} 项'),
                    children: [
                      for (final item in section.items)
                        _ConfigRow(
                          item: item,
                          onChanged: _markDirty,
                          devices: _devices,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ConfigRow extends StatelessWidget {
  const _ConfigRow({
    required this.item,
    required this.onChanged,
    this.devices = const [],
  });

  final ConfigItem item;
  final VoidCallback onChanged;
  final List<VulkanDevice> devices;

  String get _label {
    final zh = zhSetting(item.key);
    return zh == item.key ? item.key : zh;
  }

  String get _subtitle {
    final zh = zhSetting(item.key);
    return zh == item.key ? '' : item.key;
  }

  bool get _isPathKey =>
      item.key.contains('directory') || item.key.contains('_path') || item.key.endsWith('path');

  Future<void> _pickFolderValue(BuildContext context) async {
    final path = await pickFolder(context, title: '选择$_label');
    if (path != null && path.isNotEmpty) {
      item.value = path;
      onChanged();
    }
  }

  /// 数值项：弹窗里用步进按钮和常用值选择，不允许输入。
  Future<void> _pickNumber(BuildContext context) async {
    final initial = int.tryParse(item.value) ?? 0;
    final presets = <int>{
      initial, 0, 1, 2, 5, 10, 25, 50, 60, 75, 100, 120, 150, 200, 250, 300, 500, 1000,
    }.where((value) => value >= 0).toList()
      ..sort();
    var value = initial;

    final result = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(_label),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('当前值：$value',
                    style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    IconButton(
                      onPressed: () => setDialogState(() => value = (value - 10).clamp(0, 1000000)),
                      icon: const Icon(Icons.remove_circle_outline),
                      tooltip: '-10',
                    ),
                    IconButton(
                      onPressed: () => setDialogState(() => value = (value - 1).clamp(0, 1000000)),
                      icon: const Icon(Icons.remove),
                      tooltip: '-1',
                    ),
                    Expanded(
                      child: Center(
                        child: Text('$value',
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                      ),
                    ),
                    IconButton(
                      onPressed: () => setDialogState(() => value = (value + 1).clamp(0, 1000000)),
                      icon: const Icon(Icons.add),
                      tooltip: '+1',
                    ),
                    IconButton(
                      onPressed: () => setDialogState(() => value = (value + 10).clamp(0, 1000000)),
                      icon: const Icon(Icons.add_circle_outline),
                      tooltip: '+10',
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('常用值', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final preset in presets)
                      ChoiceChip(
                        label: Text('$preset'),
                        selected: preset == value,
                        onSelected: (_) => setDialogState(() => value = preset),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            FilledButton(
              onPressed: () => Navigator.pop(context, value),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );

    if (result != null) {
      item.value = '$result';
      onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (item.isBool) {
      final current = item.boolValue;
      return ListTile(
        dense: true,
        title: Text(_label, style: const TextStyle(fontSize: 13)),
        subtitle: Text(_subtitle.isEmpty
            ? (current ? '开启' : '关闭')
            : '$_subtitle · ${current ? '开启' : '关闭'}'),
        trailing: DropdownButton<bool>(
          value: current,
          items: const [
            DropdownMenuItem(value: true, child: Text('开启')),
            DropdownMenuItem(value: false, child: Text('关闭')),
          ],
          onChanged: (value) {
            if (value == null) return;
            item.value = value ? 'true' : 'false';
            onChanged();
          },
        ),
      );
    }

    // 枚举项用下拉框，避免用户面对 0/1/2 不知道含义
    final options = enumOptions[item.key];
    if (options != null && options.isNotEmpty) {
      final current = int.tryParse(item.value) ?? options.first.value;
      final valid = options.any((option) => option.value == current);
      return ListTile(
        dense: true,
        title: Text(_label, style: const TextStyle(fontSize: 13)),
        subtitle: Text(_subtitle.isEmpty ? '当前：$current' : '${_subtitle} · 当前：$current'),
        trailing: DropdownButton<int>(
          value: valid ? current : options.first.value,
          items: [
            for (final option in options)
              DropdownMenuItem(value: option.value, child: Text(option.label)),
          ],
          onChanged: (value) {
            if (value == null) return;
            item.value = '$value';
            onChanged();
          },
        ),
      );
    }

    // 颜色项：显示色块 + 十六进制，点击编辑
    if (item.key.endsWith('_color_left') || item.key.endsWith('_color_right')) {
      return _ColorRow(item: item, label: _label, subtitle: _subtitle, onChanged: onChanged);
    }

    // 设备项：auto / 当前值 / 自定义
    if (_deviceKeys.contains(item.key)) {
      final options = <String>{'auto', if (item.value.isNotEmpty) item.value};
      return ListTile(
        dense: true,
        title: Text(_label, style: const TextStyle(fontSize: 13)),
        subtitle: Text(_subtitle.isEmpty ? '当前：${item.value}' : '${_subtitle} · 当前：${item.value}'),
        trailing: DropdownButton<String>(
          value: item.value.isEmpty ? 'auto' : item.value,
          items: [
            for (final option in options)
              DropdownMenuItem(
                value: option,
                child: Text(option == 'auto' ? '自动' : option),
              ),
          ],
          onChanged: (value) {
            if (value == null) return;
            item.value = value;
            onChanged();
          },
        ),
      );
    }

    // 显卡选择：显示名称而不是索引
    if (item.key == 'vulkan_device' && devices.isNotEmpty) {
      final current = int.tryParse(item.value) ?? 0;
      final valid = devices.any((device) => device.index == current);
      return ListTile(
        dense: true,
        title: Text(_label, style: const TextStyle(fontSize: 13)),
        subtitle: Text(_subtitle.isEmpty ? '当前：$current' : '${_subtitle} · 当前：$current'),
        trailing: DropdownButton<int>(
          value: valid ? current : devices.first.index,
          items: [
            for (final device in devices)
              DropdownMenuItem(value: device.index, child: Text(device.label)),
          ],
          onChanged: (value) {
            if (value == null) return;
            item.value = '$value';
            onChanged();
          },
        ),
      );
    }

    if (item.isInt) {
      return ListTile(
        dense: true,
        title: Text(_label, style: const TextStyle(fontSize: 13)),
        subtitle: Text(_subtitle.isEmpty ? '当前：${item.value}' : '${_subtitle} · 当前：${item.value}'),
        trailing: OutlinedButton(
          onPressed: () => _pickNumber(context),
          child: Text(item.value, style: const TextStyle(fontSize: 12)),
        ),
      );
    }
    if (_isPathKey) {
      return ListTile(
        dense: true,
        title: Text(_label, style: const TextStyle(fontSize: 13)),
        subtitle: Text(item.value.isEmpty ? '（未设置）' : item.value),
        trailing: const Icon(Icons.folder_open, size: 18),
        onTap: () => _pickFolderValue(context),
      );
    }

    // 其余字符串没有可选列表，保持只读展示（不允许手工填写）。
    return ListTile(
      dense: true,
      title: Text(_label, style: const TextStyle(fontSize: 13)),
      subtitle: Text(item.value.isEmpty ? '（空）' : item.value),
      trailing: const Icon(Icons.lock_outline, size: 16),
    );
  }
}

/// 颜色配置项：十进制 RGB ↔ #RRGGBB
class _ColorRow extends StatelessWidget {
  const _ColorRow({
    required this.item,
    required this.label,
    required this.subtitle,
    required this.onChanged,
  });

  final ConfigItem item;
  final String label;
  final String subtitle;
  final VoidCallback onChanged;

  int get _value => int.tryParse(item.value) ?? 0;

  String get _hex => '#${(_value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      leading: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: Color(0xFF000000 | (_value & 0xFFFFFF)),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: AppTheme.surfaceAlt),
        ),
      ),
      title: Text(label, style: const TextStyle(fontSize: 13)),
      subtitle: Text(subtitle.isEmpty ? '$_hex（$_value）' : '$subtitle · $_hex'),
      trailing: const Icon(Icons.palette_outlined, size: 16),
      onTap: () async {
        const palette = <int>[
          0xFFFFFF, 0x000000, 0xFF0000, 0x00FF00, 0x0000FF, 0xFFFF00, 0x00FFFF,
          0xFF00FF, 0xFF8000, 0x8000FF, 0x00FF80, 0x808080, 0xC0C0C0, 0x800000,
          0x008000, 0x000080, 0x808000, 0x008080, 0x800080, 0x404040,
        ];
        var value = _value & 0xFFFFFF;
        final result = await showDialog<int>(
          context: context,
          builder: (context) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: Text(label),
              content: SizedBox(
                width: 360,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final color in palette)
                      InkWell(
                        onTap: () => setDialogState(() => value = color),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: Color(0xFF000000 | color),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: value == color
                                  ? AppTheme.accent
                                  : AppTheme.surfaceAlt,
                              width: value == color ? 2.5 : 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
                FilledButton(
                  onPressed: () => Navigator.pop(context, value),
                  child: const Text('确定'),
                ),
              ],
            ),
          ),
        );
        if (result != null) {
          item.value = '$result';
          onChanged();
        }
      },
    );
  }
}
