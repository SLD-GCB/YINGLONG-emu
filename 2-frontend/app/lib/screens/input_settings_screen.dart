import 'dart:async';

import 'package:flutter/material.dart';

import '../ffi/eden_ffi.dart';
import '../services/config_store.dart';
import '../services/engine_input_service.dart';
import '../theme/app_theme.dart';

const Map<String, String> _buttonLabels = {
  'button_a': 'A',
  'button_b': 'B',
  'button_x': 'X',
  'button_y': 'Y',
  'button_lstick': '左摇杆按下（L3）',
  'button_rstick': '右摇杆按下（R3）',
  'button_l': 'L',
  'button_r': 'R',
  'button_zl': 'ZL',
  'button_zr': 'ZR',
  'button_plus': '+',
  'button_minus': '-',
  'button_dleft': '十字键 左',
  'button_dup': '十字键 上',
  'button_dright': '十字键 右',
  'button_ddown': '十字键 下',
  'button_slleft': 'SL 左',
  'button_srleft': 'SR 左',
  'button_home': 'Home',
  'button_screenshot': '截图',
  'button_slright': 'SL 右',
  'button_srright': 'SR 右',
};

const Map<String, String> _stickLabels = {
  'lstick': '左摇杆',
  'rstick': '右摇杆',
};

class InputSettingsScreen extends StatefulWidget {
  const InputSettingsScreen({super.key, required this.active});

  final bool active;

  @override
  State<InputSettingsScreen> createState() => _InputSettingsScreenState();
}

class _InputSettingsScreenState extends State<InputSettingsScreen> {
  final EngineInputService _service =
      EngineInputService(configPath: ConfigStore.globalConfigPath);
  InputStatus? _status;
  static const int _player = 0;
  bool _multiplayer = false;
  int _session = 0;
  String? _error;
  bool _loading = false;
  _Capturing? _capturing;

  @override
  void initState() {
    super.initState();
    if (widget.active) {
      unawaited(_activate());
    }
  }

  @override
  void didUpdateWidget(covariant InputSettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      unawaited(_activate());
    } else if (!widget.active && oldWidget.active) {
      unawaited(_deactivate());
    }
  }

  @override
  void dispose() {
    _session++;
    unawaited(_service.stop());
    super.dispose();
  }

  Future<void> _activate() async {
    final session = ++_session;
    await _service.stop();
    if (!mounted || !widget.active || session != _session) return;
    if (EdenFfi.instance.gameRunning()) {
      setState(() {
        _status = null;
        _loading = false;
        _error = '游戏正在运行。请先停止游戏，再配置手柄。';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _service.applyGlobalMapping();
    } catch (error) {
      if (!mounted || !widget.active || session != _session) return;
      setState(() {
        _loading = false;
        _error = '自动识别手柄失败：$error';
      });
      return;
    }
    if (!mounted || !widget.active || session != _session) return;
    await _reloadStatus(session);
  }

  Future<void> _deactivate() async {
    _session++;
    _capturing = null;
    try {
      await _service.cancel();
    } catch (_) {}
    await _service.stop();
    if (mounted) {
      setState(() {
        _status = null;
        _capturing = null;
        _loading = false;
        _error = null;
      });
    }
  }

  Future<void> _reloadStatus(int session) async {
    try {
      final status = await _service.status();
      if (!mounted || !widget.active || session != _session) return;
      setState(() {
        _status = status;
        _multiplayer = status.multiplayer;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || !widget.active || session != _session) return;
      setState(() {
        _loading = false;
        _error = '读取手柄状态失败：$error';
      });
    }
  }

  Future<void> _refresh() async {
    if (_loading || _capturing != null) return;
    final session = _session;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _service.applyGlobalMapping();
    } catch (error) {
      if (!mounted || session != _session) return;
      setState(() {
        _loading = false;
        _error = '自动识别手柄失败：$error';
      });
      return;
    }
    if (!mounted || session != _session) return;
    await _reloadStatus(session);
  }

  Future<void> _setMultiplayer(bool enabled) async {
    if (_loading || _capturing != null) return;
    final session = _session;
    setState(() {
      _multiplayer = enabled;
      _loading = true;
      _error = null;
    });
    try {
      await _service.setMultiplayer(enabled);
      await _service.applyGlobalMapping();
    } catch (error) {
      if (!mounted || session != _session) return;
      setState(() {
        _multiplayer = !enabled;
        _loading = false;
        _error = '切换多人输入失败：$error';
      });
      return;
    }
    if (!mounted || session != _session) return;
    await _reloadStatus(session);
  }

  Future<void> _startCapture({
    required bool stick,
    required int index,
    required String label,
  }) async {
    if (_loading || _capturing != null || _status == null) return;
    final session = _session;
    final prompt = stick
        ? '先左右推动“$label”，再上下推动“$label”'
        : '请按下要绑定到“$label”的按键';
    setState(() {
      _capturing = _Capturing(label: label, prompt: prompt);
      _error = null;
    });

    try {
      final begin =
          await _service.begin(_player, stick ? 'stick' : 'button', index);
      if (!mounted || session != _session) return;
      if (begin.state != 'waiting') {
        throw StateError('引擎没有进入捕获状态：${begin.state}');
      }
      while (mounted && session == _session) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        if (!mounted || session != _session) return;
        final result = await _service.poll();
        if (!mounted || session != _session) return;
        if (result.state == 'captured') {
          await _reloadStatus(session);
          if (!mounted || session != _session) return;
          setState(() => _capturing = null);
          _message('已绑定 $label');
          return;
        }
        if (result.state == 'timeout') {
          setState(() => _capturing = null);
          _message('映射超时，请重试');
          return;
        }
        if (result.state != 'waiting') {
          setState(() => _capturing = null);
          return;
        }
      }
    } catch (error) {
      if (!mounted || session != _session) return;
      setState(() => _capturing = null);
      _message('映射失败：$error', color: Colors.orangeAccent);
    }
  }

  Future<void> _cancelCapture() async {
    if (_capturing == null) return;
    final session = ++_session;
    setState(() => _capturing = null);
    try {
      await _service.cancel();
    } catch (_) {}
    await _reloadStatus(session);
  }

  Future<void> _clear({required bool stick, required int index, required String label}) async {
    if (_capturing != null) return;
    final session = _session;
    try {
      await _service.clear(_player, stick ? 'stick' : 'button', index);
      await _reloadStatus(session);
      if (mounted) _message('已清除 $label');
    } catch (error) {
      if (mounted) _message('清除失败：$error', color: Colors.orangeAccent);
    }
  }

  void _message(String text, {Color? color}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: color,
      ),
    );
  }

  String _labelFor(String name, {required bool stick}) {
    return (stick ? _stickLabels[name] : _buttonLabels[name]) ?? name;
  }

  bool _isBound(String param) {
    if (param.trim().isEmpty) return false;
    for (final item in param.split(',')) {
      final separator = item.indexOf(':');
      if (separator <= 0) continue;
      final key = item.substring(0, separator).trim();
      final value = item.substring(separator + 1).trim();
      if (key == 'engine' && value == 'null') return false;
    }
    return true;
  }

  String _bindingText(String param) {
    if (param.trim().isEmpty) return '未设置';
    final parts = <String, String>{};
    for (final item in param.split(',')) {
      final separator = item.indexOf(':');
      if (separator <= 0) continue;
      parts[item.substring(0, separator).trim()] = item.substring(separator + 1).trim();
    }
    if (parts['engine'] == 'null') return '未设置';
    if (parts.containsKey('axis_x') || parts.containsKey('axis_y')) {
      final x = parts['axis_x'] ?? '?';
      final y = parts['axis_y'] ?? '?';
      return 'X 轴 $x  ·  Y 轴 $y';
    }
    if (parts.containsKey('engine') && parts['engine'] == 'analog_from_button') {
      final pieces = <String>[];
      for (final key in const ['up', 'down', 'left', 'right', 'modifier']) {
        if (parts.containsKey(key)) pieces.add('$key=${parts[key]}');
      }
      if (pieces.isNotEmpty) return pieces.join('  ');
    }
    if (parts.containsKey('button')) return '按钮 ${parts['button']}';
    if (parts.containsKey('axis')) {
      final threshold = parts['threshold'];
      return threshold == null ? '轴 ${parts['axis']}' : '轴 ${parts['axis']}（阈值 $threshold）';
    }
    if (parts.containsKey('hat')) {
      final direction = parts['direction'];
      return direction == null ? '方向键帽 ${parts['hat']}' : '方向键帽 ${parts['hat']} / $direction';
    }
    return param;
  }

  List<Widget> _buttonTiles(InputPlayer player, InputStatus status) {
    final tiles = <Widget>[];
    for (var i = 0; i < status.buttons.length; i++) {
      final name = status.buttons[i];
      final label = _labelFor(name, stick: false);
      final param = i < player.buttons.length ? player.buttons[i] : '';
      tiles.add(_tile(
        label: label,
        param: param,
        stick: false,
        index: i,
      ));
    }
    return tiles;
  }

  List<Widget> _stickTiles(InputPlayer player, InputStatus status) {
    final tiles = <Widget>[];
    for (var i = 0; i < status.sticks.length; i++) {
      final name = status.sticks[i];
      final label = _labelFor(name, stick: true);
      final param = i < player.sticks.length ? player.sticks[i] : '';
      tiles.add(_tile(
        label: label,
        param: param,
        stick: true,
        index: i,
      ));
    }
    return tiles;
  }

  Widget _tile({
    required String label,
    required String param,
    required bool stick,
    required int index,
  }) {
    final capturing = _capturing != null;
    final active = _capturing?.label == label;
    return SizedBox(
      width: 330,
      child: Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: active ? AppTheme.accent : Colors.transparent,
            width: active ? 1.5 : 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(
                      _bindingText(param),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: _isBound(param)
                            ? AppTheme.textPrimary
                            : AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (_isBound(param))
                IconButton(
                  tooltip: '清除绑定',
                  onPressed: capturing
                      ? null
                      : () => _clear(stick: stick, index: index, label: label),
                  icon: const Icon(Icons.close, size: 18),
                ),
              FilledButton.tonal(
                onPressed: capturing
                    ? null
                    : () => _startCapture(
                          stick: stick,
                          index: index,
                          label: label,
                        ),
                child: const Text('映射'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    InputPlayer? player;
    if (status != null && status.players.isNotEmpty) {
      player = status.players.firstWhere(
        (candidate) => candidate.index == _player,
        orElse: () => status.players.first,
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Text('全局手柄映射', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '所有玩家共用一套标记一致的映射；下方以主手柄显示',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
              ),
              TextButton.icon(
                onPressed: _loading || _capturing != null ? null : _refresh,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('重新识别'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('多人输入'),
            subtitle: const Text('关闭只保留玩家 1；开启后在启动游戏前把已连接手柄分配到玩家 2–8。'),
            value: _multiplayer,
            onChanged: _loading || _capturing != null ? null : _setMultiplayer,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            '自动识别摇杆、十字键、A/B/X/Y、L/R、ZL/ZR、L3/R3、+/-、Home、Capture。'
            '自动识别不到的键可以手动补充；自动项会在启动游戏时重新识别。',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
          ),
        ),
        if (_capturing != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Card(
              color: AppTheme.accent.withOpacity(0.12),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text('等待输入：${_capturing!.prompt}')),
                    TextButton(
                      onPressed: _cancelCapture,
                      child: const Text('取消'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(_error!, style: const TextStyle(color: Colors.orangeAccent)),
                ),
                TextButton(onPressed: _activate, child: const Text('重试')),
              ],
            ),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : status == null || player == null
                  ? const Center(child: Text('暂时没有手柄状态'))
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text('按键', style: Theme.of(context).textTheme.titleSmall),
                          ),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: _buttonTiles(player, status),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(top: 20, bottom: 8),
                            child: Text('摇杆', style: Theme.of(context).textTheme.titleSmall),
                          ),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: _stickTiles(player, status),
                          ),
                        ],
                      ),
                    ),
        ),
      ],
    );
  }
}

class _Capturing {
  const _Capturing({required this.label, required this.prompt});

  final String label;
  final String prompt;
}
