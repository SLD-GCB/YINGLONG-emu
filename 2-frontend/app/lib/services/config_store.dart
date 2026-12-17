import 'dart:convert';
import 'dart:io';

import '../ffi/eden_ffi.dart';

/// 引擎配置（发布目录下 `yinglong\engine\user\config\sdl2-config.ini`）的读写。
///
/// 路径优先由宿主给出（宿主跟随 `YINGLONG_ENGINE_DIR`），保证“所有数据只写进
/// 发行目录的 yinglong 里”。首次运行会把旧版 `%APPDATA%\eden` 的配置复制过来，
/// 但不会写回旧位置。
class ConfigStore {
  ConfigStore._();

  static final ConfigStore instance = ConfigStore._();

  final List<ConfigSection> sections = [];
  bool loaded = false;
  String? error;

  /// 测试用：覆盖配置文件路径。
  String? overridePath;

  String get _path {
    if (overridePath != null) return overridePath!;
    final fromFfi = EdenFfi.instance.configPath();
    if (fromFfi.isNotEmpty) return fromFfi;
    final engine = Platform.environment['YINGLONG_ENGINE_DIR'];
    if (engine != null && engine.isNotEmpty) {
      return '$engine\\config\\sdl2-config.ini';
    }
    return '${_exeDir()}\\yinglong\\engine\\user\\config\\sdl2-config.ini';
  }

  File get file => File(_path);

  /// Reads a single value without loading or replacing the shared settings state.
  String? peekValue(String key) {
    try {
      for (final line in file.readAsLinesSync()) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || trimmed.startsWith(';') || trimmed.startsWith('#')) {
          continue;
        }
        final eq = trimmed.indexOf('=');
        if (eq <= 0) continue;
        if (trimmed.substring(0, eq).trim() == key) {
          return trimmed.substring(eq + 1).trim();
        }
      }
    } catch (_) {}
    return null;
  }

  /// 引擎只在非默认时才写出 `vulkan_device`，这里补一条默认项，
  /// 让设置页始终能看到“显卡选择”下拉框。
  void _ensureLanguageKey() {
    ConfigSection? system;
    for (final section in sections) {
      if (section.name == 'System') {
        system = section;
        break;
      }
    }
    if (system == null) {
      system = ConfigSection('System');
      sections.insert(0, system);
    }
    if (!system.items.any((item) => item.key == 'online_account')) {
      system.items.add(ConfigItem(key: 'online_account', value: 'true'));
    }
    ConfigSection? core;
    for (final section in sections) {
      if (section.name == 'Core') {
        core = section;
        break;
      }
    }
    if (core == null) {
      core = ConfigSection('Core');
      sections.add(core);
    }
    final cheatItems =
        core.items.where((item) => item.key == 'enable_cheats_by_default').toList();
    if (cheatItems.isEmpty) {
      core.items.add(ConfigItem(key: 'enable_cheats_by_default', value: 'false'));
    } else {
      cheatItems.first.value = 'false';
    }
    // Eden defaults airplane_mode to true, which makes every socket fail.
    if (!system.items.any((item) => item.key == 'airplane_mode')) {
      system.items.insert(0, ConfigItem(key: 'airplane_mode', value: 'false'));
    }
    final existing =
        system.items.where((item) => item.key == 'language_index').toList();
    if (existing.isEmpty) {
      system.items.insert(0, ConfigItem(key: 'language_index', value: '6'));
      system.items.insert(1, ConfigItem(key: r'language_index\default', value: 'false'));
    } else {
      if (existing.first.value == '1') {
        // Eden's default is 1 (American English); the portable build defaults to Chinese.
        existing.first.value = '6';
      }
      // The engine only honours the value when the `\default` marker is false.
      final marker = system.items
          .where((item) => item.key == r'language_index\default')
          .toList();
      if (existing.first.value != '1') {
        if (marker.isEmpty) {
          system.items.add(ConfigItem(key: r'language_index\default', value: 'false'));
        } else {
          marker.first.value = 'false';
        }
      }
    }
  }

  void _ensureRendererKeys() {
    ConfigSection? renderer;
    for (final section in sections) {
      if (section.name == 'Renderer') {
        renderer = section;
        break;
      }
    }
    if (renderer == null) {
      renderer = ConfigSection('Renderer');
      sections.insert(0, renderer);
    }
    final hasDevice = renderer.items.any((item) => item.key == 'vulkan_device');
    if (!hasDevice) {
      renderer.items.insert(0, ConfigItem(key: 'vulkan_device', value: '0'));
    }
  }

  void load() {
    sections.clear();
    error = null;
    try {
      if (!file.existsSync()) {
        error = '未找到配置文件：$_path';
      _ensureRendererKeys();
      _ensureLanguageKey();
        loaded = true;
        return;
      }
      ConfigSection? current;
      for (final line in file.readAsLinesSync()) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || trimmed.startsWith(';') || trimmed.startsWith('#')) {
          continue;
        }
        if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
          current = ConfigSection(trimmed.substring(1, trimmed.length - 1));
          sections.add(current);
          continue;
        }
        final eq = trimmed.indexOf('=');
        if (eq <= 0) continue;
        final key = trimmed.substring(0, eq).trim();
        final value = trimmed.substring(eq + 1).trim();
        if (key.contains('\\\\')) continue;
        current?.items.add(ConfigItem(key: key, value: value));
      }
      loaded = true;
    } catch (e) {
      error = '读取配置失败：$e';
      loaded = true;
    }
  }

  /// 配置只能由引擎写入。前端把完整 INI 交给引擎，引擎写它自己的配置文件。
  Future<bool> save() async {
    try {
      _markChangedDefaults();
      final buffer = StringBuffer();
      for (final section in sections) {
        buffer.writeln('[${section.name}]');
        for (final item in section.items) {
          buffer.writeln('${item.key}=${item.value}');
        }
        buffer.writeln();
      }

      final engine = EdenFfi.instance.resolvedEnginePath;
      if (engine.isEmpty || !File(engine).existsSync()) {
        error = '找不到引擎：$engine';
        return false;
      }
      final process = await Process.start(engine, ['--config-store']);
      final stdoutFuture = process.stdout.drain<void>();
      final stderrFuture = process.stderr.transform(utf8.decoder).join();
      process.stdin.write('$_path\n');
      process.stdin.write(buffer.toString());
      await process.stdin.close();
      final code = await process.exitCode;
      final stderrText = await stderrFuture;
      await stdoutFuture;
      if (code != 0) {
        final detail = stderrText.trim();
        error = detail.isEmpty ? '引擎保存配置失败（$code）' : '引擎保存配置失败：$detail';
        return false;
      }
      error = null;
      return true;
    } catch (e) {
      error = '保存配置失败：$e';
      return false;
    }
  }

  /// The engine only adopts a setting when its `key\default` flag is false.
  /// The UI edits the value entry, so mark changed values as non-default
  /// before handing the INI back to the engine.
  void _markChangedDefaults() {
    for (final section in sections) {
      final markers = <String, ConfigItem>{
        for (final item in section.items)
          if (item.key.endsWith(r'\default')) item.key: item,
      };
      final added = <ConfigItem>[];
      for (final item in section.items) {
        if (item.key.contains('\\') || item.value == item.initialValue) {
          continue;
        }
        final markerKey = '${item.key}\\default';
        final existing = markers[markerKey];
        if (existing != null) {
          existing.value = 'false';
        } else {
          final marker = ConfigItem(key: markerKey, value: 'false');
          markers[markerKey] = marker;
          added.add(marker);
        }
      }
      section.items.addAll(added);
    }
  }

  static String _exeDir() {
    final path = Platform.resolvedExecutable;
    final index = path.lastIndexOf(RegExp(r'[\\/]'));
    return index <= 0 ? path : path.substring(0, index);
  }
}

class ConfigSection {
  ConfigSection(this.name);
  final String name;
  final List<ConfigItem> items = [];
}

class ConfigItem {
  ConfigItem({required this.key, required this.value}) : initialValue = value;
  final String key;
  final String initialValue;
  String value;

  bool get isBool => value == 'true' || value == 'false';
  bool get boolValue => value == 'true';
  bool get isInt => int.tryParse(value) != null;
}


