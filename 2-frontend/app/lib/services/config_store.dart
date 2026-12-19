import 'dart:convert';
import 'dart:io';

import '../ffi/eden_ffi.dart';
import 'game_config_paths.dart';

/// 引擎配置（发布目录下 `yinglong\engine\user\config\sdl2-config.ini`）的读写。
///
/// 路径优先由宿主给出（宿主跟随 `YINGLONG_ENGINE_DIR`），保证“所有数据只写进
/// 发行目录的 yinglong 里”。每个 title 的独立配置在
/// `config\games\<titleId>\config.ini`。
class ConfigStore {
  ConfigStore._();

  factory ConfigStore.forFile(String path) {
    final store = ConfigStore._();
    store.overridePath = path;
    return store;
  }

  static final ConfigStore instance = ConfigStore._();

  final List<ConfigSection> sections = [];
  bool loaded = false;
  String? error;

  /// 覆盖配置文件路径（测试或按游戏独立配置）。
  String? overridePath;

  static bool _templateGenerationFailed = false;
  static String _templateEnginePath = '';

  static String get globalConfigPath {
    final fromFfi = EdenFfi.instance.configPath();
    if (fromFfi.isNotEmpty) return fromFfi;
    final engine = Platform.environment['YINGLONG_ENGINE_DIR'];
    if (engine != null && engine.isNotEmpty) {
      return '$engine\\config\\sdl2-config.ini';
    }
    return '${_exeDir()}\\yinglong\\engine\\user\\config\\sdl2-config.ini';
  }

  static String gameConfigPath(String titleId) =>
      GameConfigPaths.gameConfigPath(globalConfigPath, titleId);

  static String gameEnabledMarkerPath(String titleId) =>
      GameConfigPaths.enabledMarkerPath(globalConfigPath, titleId);

  static bool isGameEnabled(String titleId) =>
      GameConfigPaths.isIndependentEnabled(globalConfigPath, titleId);

  static String launchConfigPath(String? titleId) =>
      GameConfigPaths.launchConfigPath(globalConfigPath, titleId);

  /// Auto-mapping is global. Copy the global Controls section into the game's
  /// independent config so game input can never diverge from the global setup.
  static Future<bool> syncGameInputFromGlobal(String titleId) async {
    if (!isGameEnabled(titleId)) return true;
    final gamePath = gameConfigPath(titleId);
    if (gamePath.isEmpty) return false;

    final global = ConfigStore.instance;
    global.load();
    if (global.error != null) return false;

    final game = ConfigStore.forFile(gamePath);
    game.load();
    if (game.error != null) return false;

    copyControls(global, game);
    return game.save();
  }

  static void copyControls(ConfigStore source, ConfigStore target) {
    final sourceControls = _findSection(source.sections, 'Controls');
    final targetControls = target._ensureSection('Controls');
    targetControls.items.clear();
    if (sourceControls == null) return;
    for (final item in sourceControls.items) {
      targetControls.items.add(ConfigItem(key: item.key, value: item.value));
    }
  }

  String get _path => overridePath ?? globalConfigPath;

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

  static String _id(String section, String key) => '$section|$key';

  static ConfigSection? _findSection(List<ConfigSection> list, String name) {
    for (final section in list) {
      if (section.name == name) return section;
    }
    return null;
  }

  static ConfigItem? _findItem(ConfigSection section, String key) {
    for (final item in section.items) {
      if (item.key == key) return item;
    }
    return null;
  }

  ConfigSection _ensureSection(String name) {
    final existing = _findSection(sections, name);
    if (existing != null) return existing;
    final section = ConfigSection(name);
    sections.add(section);
    return section;
  }

  static void _copySections(List<ConfigSection> source, List<ConfigSection> target) {
    target.clear();
    for (final section in source) {
      final copy = ConfigSection(section.name);
      for (final item in section.items) {
        copy.items.add(ConfigItem(key: item.key, value: item.value));
      }
      target.add(copy);
    }
  }

  static List<ConfigSection> _parseConfigFile(File target) {
    final result = <ConfigSection>[];
    if (!target.existsSync()) return result;
    try {
      ConfigSection? current;
      for (final line in target.readAsLinesSync()) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || trimmed.startsWith(';') || trimmed.startsWith('#')) {
          continue;
        }
        if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
          current = ConfigSection(trimmed.substring(1, trimmed.length - 1));
          result.add(current);
          continue;
        }
        final eq = trimmed.indexOf('=');
        if (eq <= 0) continue;
        final key = trimmed.substring(0, eq).trim();
        final value = trimmed.substring(eq + 1).trim();
        if (key.contains('\\\\')) continue;
        current?.items.add(ConfigItem(key: key, value: value));
      }
    } catch (_) {}
    return result;
  }

  static String _templatePath() =>
      GameConfigPaths.defaultTemplatePath(globalConfigPath);

  static String _engineExecutable() {
    try {
      return EdenFfi.instance.resolvedEnginePath;
    } catch (_) {
      return '';
    }
  }

  static bool _generateDefaultTemplate(String templatePath) {
    final engine = _engineExecutable();
    if (engine.isEmpty || !File(engine).existsSync()) return false;
    final temp = File('$templatePath.tmp');
    try {
      if (temp.existsSync()) temp.deleteSync();
      final result = Process.runSync(
        engine,
        ['--export-default-config', temp.path],
        stdoutEncoding: null,
        stderrEncoding: null,
      );
      if (result.exitCode != 0 ||
          !temp.existsSync() ||
          temp.lengthSync() == 0) {
        if (temp.existsSync()) temp.deleteSync();
        return false;
      }
      final target = File(templatePath);
      if (target.existsSync()) target.deleteSync();
      temp.renameSync(templatePath);
      return true;
    } catch (_) {
      try {
        if (temp.existsSync()) temp.deleteSync();
      } catch (_) {}
      return false;
    }
  }

  static String? _ensureDefaultTemplate() {
    final path = _templatePath();
    if (path.isEmpty) return null;

    final engine = _engineExecutable();
    if (engine != _templateEnginePath) {
      _templateEnginePath = engine;
      _templateGenerationFailed = false;
    }

    final templateFile = File(path);
    var needsGeneration =
        !templateFile.existsSync() || templateFile.lengthSync() == 0;
    if (!needsGeneration && engine.isNotEmpty) {
      try {
        if (File(engine).lastModifiedSync().isAfter(templateFile.lastModifiedSync())) {
          needsGeneration = true;
        }
      } catch (_) {}
    }

    if (needsGeneration && !_templateGenerationFailed) {
      if (!_generateDefaultTemplate(path)) {
        _templateGenerationFailed = true;
      }
    }

    return templateFile.existsSync() ? path : null;
  }

  static List<ConfigSection>? _loadDefaultSections() {
    final path = _ensureDefaultTemplate();
    if (path == null) return null;
    final parsed = _parseConfigFile(File(path));
    if (parsed.isEmpty) return null;
    return parsed;
  }

  void copySectionsFrom(ConfigStore source) {
    _copySections(source.sections, sections);
    loaded = true;
    error = null;
  }

  void _setProjectValue(
    String sectionName,
    String key,
    String value, {
    required bool marker,
  }) {
    final section = _ensureSection(sectionName);
    final existing = _findItem(section, key);
    if (existing == null) {
      section.items.add(ConfigItem(key: key, value: value));
    } else {
      existing.value = value;
    }
    if (marker) {
      final markerKey = '$key\\default';
      final markerItem = _findItem(section, markerKey);
      if (markerItem == null) {
        section.items.add(ConfigItem(key: markerKey, value: 'false'));
      } else {
        markerItem.value = 'false';
      }
    }
  }

  void _applyProjectDefaults(Set<String> actualKeys, String? legacyAirplane) {
    void applyIfMissing(
      String section,
      String key,
      String value, {
      required bool marker,
    }) {
      if (actualKeys.contains(_id(section, key))) return;
      _setProjectValue(section, key, value, marker: marker);
    }

    applyIfMissing('System', 'language_index', '6', marker: true);
    applyIfMissing('System', 'online_account', 'true', marker: false);
    applyIfMissing('Core', 'enable_cheats_by_default', 'false', marker: true);
    applyIfMissing('Renderer', 'vulkan_device', '0', marker: true);
    if (!actualKeys.contains(_id('Services', 'airplane_mode'))) {
      _setProjectValue(
        'Services',
        'airplane_mode',
        legacyAirplane ?? 'false',
        marker: true,
      );
    }
  }

  void _normalizeMarkers(List<ConfigSection> template) {
    final defaults = <String, Map<String, String>>{};
    for (final section in template) {
      final values = <String, String>{};
      final markerBases = <String>{};
      for (final item in section.items) {
        if (item.key.endsWith('\\default')) {
          markerBases.add(
            item.key.substring(0, item.key.length - '\\default'.length),
          );
        } else if (!item.key.contains('\\')) {
          values[item.key] = item.value;
        }
      }
      if (markerBases.isEmpty) continue;
      final sectionDefaults = <String, String>{};
      for (final base in markerBases) {
        final value = values[base];
        if (value != null) sectionDefaults[base] = value;
      }
      if (sectionDefaults.isNotEmpty) {
        defaults[section.name] = sectionDefaults;
      }
    }

    for (final section in sections) {
      final sectionDefaults = defaults[section.name];
      if (sectionDefaults == null) continue;
      final currentItems = List<ConfigItem>.of(section.items);
      for (final item in currentItems) {
        if (item.key.contains('\\')) continue;
        final defaultValue = sectionDefaults[item.key];
        if (defaultValue == null) continue;
        final markerKey = '${item.key}\\default';
        var marker = _findItem(section, markerKey);
        if (marker == null) {
          marker = ConfigItem(key: markerKey, value: 'true');
          section.items.add(marker);
        }
        marker.value = item.value == defaultValue ? 'true' : 'false';
      }
    }
  }

  void load() {
    sections.clear();
    error = null;
    try {
      final actualExists = file.existsSync();
      final template = _loadDefaultSections();
      final actual =
          actualExists ? _parseConfigFile(file) : <ConfigSection>[];

      if (template != null) {
        _copySections(template, sections);
      }

      final actualValues = <String, ConfigItem>{};
      for (final section in actual) {
        for (final item in section.items) {
          if (item.key.contains('\\')) continue;
          actualValues[_id(section.name, item.key)] = item;
        }
      }

      final servicesAirplane = actualValues[_id('Services', 'airplane_mode')];
      final legacyAirplane = actualValues[_id('System', 'airplane_mode')];
      final migrateAirplane = template != null && servicesAirplane == null
          ? legacyAirplane?.value
          : null;

      for (final section in actual) {
        final target = _ensureSection(section.name);
        for (final item in section.items) {
          // Older frontend builds wrote airplane_mode under System, while
          // Eden reads it from Services. Migrate it instead of showing two.
          if (template != null &&
              section.name == 'System' &&
              (item.key == 'airplane_mode' ||
                  item.key == r'airplane_mode\default')) {
            continue;
          }
          final existing = _findItem(target, item.key);
          if (existing == null) {
            target.items.add(ConfigItem(key: item.key, value: item.value));
          } else {
            existing.value = item.value;
          }
        }
      }

      final actualKeys = <String>{...actualValues.keys};
      _applyProjectDefaults(actualKeys, migrateAirplane);

      if (template != null) {
        _normalizeMarkers(template);
      }

      for (final section in sections) {
        for (final item in section.items) {
          item.initialValue = item.value;
        }
      }

      if (template == null) {
        error = actualExists
            ? '无法生成完整设置模板：请确认引擎已重新构建'
            : '未找到配置文件：$_path';
      }
      loaded = true;
    } catch (e) {
      error = '读取配置失败：$e';
      loaded = true;
    }
  }

  /// 配置由引擎写入。前端把完整 INI 交给引擎，引擎写它自己的配置文件。
  Future<bool> save() async {
    try {
      final template = _loadDefaultSections();
      if (template != null) {
        _normalizeMarkers(template);
      } else {
        _markChangedDefaults();
      }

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
      for (final section in sections) {
        for (final item in section.items) {
          item.initialValue = item.value;
        }
      }
      error = null;
      return true;
    } catch (e) {
      error = '保存配置失败：$e';
      return false;
    }
  }

  /// Fallback when the engine-provided default template is unavailable.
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
  String initialValue;
  String value;

  bool get isBool => value == 'true' || value == 'false';
  bool get boolValue => value == 'true';
  bool get isInt => int.tryParse(value) != null;
}
