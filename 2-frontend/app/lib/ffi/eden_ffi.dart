import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import '../models/game_entry.dart';
import '../services/game_config_paths.dart';

typedef _ScanNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _ScanDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _ScanProgramsNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _ScanProgramsDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _MetaNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _MetaDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _LaunchNative = Int32 Function(Pointer<Utf8>);
typedef _LaunchDart = int Function(Pointer<Utf8>);
typedef _ImportNative = Int32 Function(Pointer<Utf8>);
typedef _ImportDart = int Function(Pointer<Utf8>);
typedef _DevicesNative = Pointer<Utf8> Function();
typedef _DevicesDart = Pointer<Utf8> Function();
typedef _ConfigPathNative = Pointer<Utf8> Function();
typedef _ConfigPathDart = Pointer<Utf8> Function();
typedef _DirsNative = Pointer<Utf8> Function();
typedef _DirsDart = Pointer<Utf8> Function();
typedef _VersionInfoNative = Pointer<Utf8> Function();
typedef _VersionInfoDart = Pointer<Utf8> Function();
typedef _EmbeddedLaunchNative = Int32 Function(Pointer<Utf8>);
typedef _EmbeddedLaunchDart = int Function(Pointer<Utf8>);
typedef _GameRectNative = Int32 Function(Int32, Int32, Int32, Int32);
typedef _GameRectDart = int Function(int, int, int, int);
typedef _GameRunningNative = Int32 Function();
typedef _GameRunningDart = int Function();
typedef _PauseGameNative = Int32 Function();
typedef _PauseGameDart = int Function();
typedef _GamePausedNative = Int32 Function();
typedef _GamePausedDart = int Function();
typedef _KeyboardPollNative = Pointer<Utf8> Function();
typedef _KeyboardPollDart = Pointer<Utf8> Function();
typedef _KeyboardSubmitNative = Int32 Function(Uint32, Pointer<Utf8>, Int32);
typedef _KeyboardSubmitDart = int Function(int, Pointer<Utf8>, int);
typedef _StopGameNative = Int32 Function();
typedef _StopGameDart = int Function();
typedef _SetParentNative = Int32 Function(Uint64);
typedef _SetParentDart = int Function(int);
typedef _SetLaunchTitleNative = Int32 Function(Pointer<Utf8>);
typedef _SetLaunchTitleDart = int Function(Pointer<Utf8>);
typedef _WriteCheatStateNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _WriteCheatStateDart = int Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _ReadCheatStateNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _ReadCheatStateDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _SetProfileNative = Int32 Function(Pointer<Utf8>);
typedef _SetProfileDart = int Function(Pointer<Utf8>);
typedef _SetEngineNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _SetEngineDart = int Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _SetAddonsNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _SetAddonsDart = int Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _OpenPathNative = Int32 Function(Pointer<Utf8>, Int32);
typedef _OpenPathDart = int Function(Pointer<Utf8>, int);
typedef _DumpMetaNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _DumpMetaDart = int Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _ErrorNative = Pointer<Utf8> Function();
typedef _ErrorDart = Pointer<Utf8> Function();
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _FreeDart = void Function(Pointer<Utf8>);
typedef _ForegroundWindowNative = IntPtr Function();
typedef _OwnWindowNative = Uint64 Function();
typedef _OwnWindowDart = int Function();
typedef _RuntimeCheatsNative = Pointer<Utf8> Function();
typedef _RuntimeCheatsDart = Pointer<Utf8> Function();
typedef _SetRuntimeCheatNative = Int32 Function(Uint32, Int32);
typedef _SetRuntimeCheatDart = int Function(int, int);
typedef _HideGameNative = Int32 Function();
typedef _HideGameDart = int Function();
typedef _ShowGameNative = Int32 Function();
typedef _ShowGameDart = int Function();
typedef _GetFpsNative = Int32 Function();
typedef _GetFpsDart = int Function();
typedef _ForegroundWindowDart = int Function();
typedef _ListModsNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _ListModsDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _ApplyCheatsNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _ApplyCheatsDart = int Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _RemoveModNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _RemoveModDart = int Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _InstallModNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _InstallModDart = int Function(Pointer<Utf8>, Pointer<Utf8>);

class VulkanDevice {
  const VulkanDevice({required this.index, required this.name, required this.type});

  final int index;
  final String name;
  final String type;

  bool get isDiscrete => type.contains('DISCRETE');

  String get label => '$index - $name';
}

class GameMeta {
  const GameMeta({required this.title, required this.icon});
  final String title;
  final List<int> icon;
}


/// Dart bindings for eden_host.dll (the Win32/engine bridge).
class EdenFfi {
  EdenFfi._();

  static final EdenFfi instance = EdenFfi._();

  bool _tried = false;

  _ScanDart? _scan;
  _ScanProgramsDart? _scanPrograms;
  _MetaDart? _meta;
  _LaunchDart? _launch;
  _ImportDart? _importKeys;
  _ImportDart? _importFirmware;
  _DevicesDart? _listDevices;
  _ConfigPathDart? _configPath;
  _DirsDart? _dataDirs;
  _VersionInfoDart? _versionInfo;
  _EmbeddedLaunchDart? _launchEmbedded;
  _GameRectDart? _gameRect;
  _GameRunningDart? _gameRunning;
  _PauseGameDart? _pauseGame;
  _PauseGameDart? _resumeGame;
  _GamePausedDart? _gamePaused;
  _KeyboardPollDart? _keyboardPoll;
  _KeyboardSubmitDart? _keyboardSubmit;
  _StopGameDart? _stopGame;
  _SetParentDart? _setParent;
  _SetEngineDart? _setEngine;
  _SetProfileDart? _setProfile;
  _SetLaunchTitleDart? _setLaunchTitle;
  _WriteCheatStateDart? _writeCheatState;
  _ReadCheatStateDart? _readCheatState;
  _SetAddonsDart? _setAddons;
  _OpenPathDart? _openPath;
  _DumpMetaDart? _dumpMeta;
  _ErrorDart? _lastError;
  _FreeDart? _free;
  _ForegroundWindowDart? _foregroundWindow;
  _GetFpsDart? _getFps;
  _ShowGameDart? _showGame;
  _HideGameDart? _hideGame;
  _RuntimeCheatsDart? _runtimeCheats;
  _SetRuntimeCheatDart? _setRuntimeCheat;
  _OwnWindowDart? _ownWindow;
  _InstallModDart? _installMod;
  _ListModsDart? _listMods;
  _RemoveModDart? _removeMod;
  _ApplyCheatsDart? _applyCheats;

  String? enginePath;

  bool get isAvailable => _scan != null;
  bool get supportsPause =>
      _pauseGame != null && _resumeGame != null && _gamePaused != null;
  bool get supportsKeyboard => _keyboardPoll != null && _keyboardSubmit != null;

  /// Engine executable: explicit value, `EDEN_ENGINE`, next to the frontend,
  /// or the newest `runtime/<version>/eden-cli.exe`.
  String get resolvedEnginePath {
    final explicit = enginePath;
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final fromEnv = Platform.environment['EDEN_ENGINE'];
    if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;

    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>['$exeDir\\eden-cli.exe', '$exeDir\\eden.exe'];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return candidate;
    }

    final runtime = Directory('$exeDir\\runtime');
    if (runtime.existsSync()) {
      final versions = runtime.listSync().whereType<Directory>().toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      for (final version in versions) {
        for (final name in const ['eden-cli.exe', 'eden.exe']) {
          final candidate = '${version.path}\\$name';
          if (File(candidate).existsSync()) return candidate;
        }
      }
    }
    return candidates.first;
  }

  bool ensureLoaded() {
    if (_tried) return isAvailable;
    _tried = true;
    for (final candidate in _candidates()) {
      try {
        final library = DynamicLibrary.open(candidate);
        final scan = library.lookupFunction<_ScanNative, _ScanDart>('eden_scan_dir');
        final meta = library.lookupFunction<_MetaNative, _MetaDart>('eden_game_meta');
        final launch = library.lookupFunction<_LaunchNative, _LaunchDart>('eden_launch');
        final importKeys = library.lookupFunction<_ImportNative, _ImportDart>('eden_import_keys');
        final importFirmware =
            library.lookupFunction<_ImportNative, _ImportDart>('eden_import_firmware');
        final listDevices =
            library.lookupFunction<_DevicesNative, _DevicesDart>('eden_list_vulkan_devices');
        final lastError = library.lookupFunction<_ErrorNative, _ErrorDart>('eden_last_error');
        final free = library.lookupFunction<_FreeNative, _FreeDart>('eden_free_string');

        _ScanProgramsDart? scanPrograms;
        _ConfigPathDart? configPath;
        _DirsDart? dataDirs;
        _VersionInfoDart? versionInfo;
        _EmbeddedLaunchDart? launchEmbedded;
        _GameRectDart? gameRect;
        _GameRunningDart? gameRunning;
        _GetFpsDart? getFps;
        _ShowGameDart? showGame;
        _HideGameDart? hideGame;
        try {
          hideGame = library.lookupFunction<_HideGameNative, _HideGameDart>('eden_hide_game');
        } catch (_) {}
        _RuntimeCheatsDart? runtimeCheats;
        _SetRuntimeCheatDart? setRuntimeCheat;
        try {
          runtimeCheats = library.lookupFunction<_RuntimeCheatsNative, _RuntimeCheatsDart>('eden_runtime_cheats');
          setRuntimeCheat = library.lookupFunction<_SetRuntimeCheatNative, _SetRuntimeCheatDart>('eden_set_runtime_cheat');
        } catch (_) {}
        try {
          showGame = library.lookupFunction<_ShowGameNative, _ShowGameDart>('eden_show_game');
        } catch (_) {}
        _OwnWindowDart? ownWindow;
        try {
          ownWindow = library.lookupFunction<_OwnWindowNative, _OwnWindowDart>('eden_own_window');
        } catch (_) {}
        _StopGameDart? stopGame;
        _PauseGameDart? pauseGame;
        _PauseGameDart? resumeGame;
        _GamePausedDart? gamePaused;
        _KeyboardPollDart? keyboardPoll;
        _KeyboardSubmitDart? keyboardSubmit;
        _SetParentDart? setParent;
        _ReadCheatStateDart? readCheatState;
        try {
          readCheatState =
              library.lookupFunction<_ReadCheatStateNative, _ReadCheatStateDart>(
                  'eden_read_cheat_state');
        } catch (_) {}
        _SetLaunchTitleDart? setLaunchTitle;
        _WriteCheatStateDart? writeCheatState;
        try {
          setLaunchTitle = library.lookupFunction<_SetLaunchTitleNative, _SetLaunchTitleDart>(
              'eden_set_launch_title');
          writeCheatState =
              library.lookupFunction<_WriteCheatStateNative, _WriteCheatStateDart>(
                  'eden_write_cheat_state');
        } catch (_) {}
        _SetProfileDart? setProfile;
        try {
          setProfile = library.lookupFunction<_SetProfileNative, _SetProfileDart>('eden_set_profile');
        } catch (_) {}
        _SetEngineDart? setEngine;
        _SetAddonsDart? setAddons;
        _OpenPathDart? openPath;
        _DumpMetaDart? dumpMeta;

        try {
          scanPrograms = library
              .lookupFunction<_ScanProgramsNative, _ScanProgramsDart>('eden_scan_programs');
        } catch (_) {}
        try {
          configPath = library.lookupFunction<_ConfigPathNative, _ConfigPathDart>('eden_config_path');
        } catch (_) {}
        try {
          dataDirs = library.lookupFunction<_DirsNative, _DirsDart>('eden_data_dirs');
        } catch (_) {}
        try {
          versionInfo =
              library.lookupFunction<_VersionInfoNative, _VersionInfoDart>('eden_version_info');
        } catch (_) {}
        try {
          launchEmbedded = library
              .lookupFunction<_EmbeddedLaunchNative, _EmbeddedLaunchDart>('eden_launch_embedded');
        } catch (_) {}
        try {
          gameRect = library.lookupFunction<_GameRectNative, _GameRectDart>('eden_game_rect');
        } catch (_) {}
        try {
          gameRunning =
              library.lookupFunction<_GameRunningNative, _GameRunningDart>('eden_game_running');
        } catch (_) {}
        try {
          getFps =
              library.lookupFunction<_GetFpsNative, _GetFpsDart>('eden_get_fps');
        } catch (_) {}
        try {
          stopGame = library.lookupFunction<_StopGameNative, _StopGameDart>('eden_stop_game');
        } catch (_) {}
        try {
          pauseGame = library.lookupFunction<_PauseGameNative, _PauseGameDart>('eden_pause_game');
          resumeGame =
              library.lookupFunction<_PauseGameNative, _PauseGameDart>('eden_resume_game');
        } catch (_) {}
        try {
          gamePaused =
              library.lookupFunction<_GamePausedNative, _GamePausedDart>('eden_game_paused');
        } catch (_) {}
        try {
          keyboardPoll =
              library.lookupFunction<_KeyboardPollNative, _KeyboardPollDart>('eden_keyboard_poll');
          keyboardSubmit = library.lookupFunction<_KeyboardSubmitNative, _KeyboardSubmitDart>(
              'eden_keyboard_submit');
        } catch (_) {}
        try {
          setParent = library.lookupFunction<_SetParentNative, _SetParentDart>('eden_set_parent');
        } catch (_) {}
        try {
          setEngine = library.lookupFunction<_SetEngineNative, _SetEngineDart>('eden_set_engine');
        } catch (_) {}
        try {
          setAddons = library.lookupFunction<_SetAddonsNative, _SetAddonsDart>('eden_set_addons');
        } catch (_) {}
        try {
          openPath = library.lookupFunction<_OpenPathNative, _OpenPathDart>('eden_open_path');
        } catch (_) {}
        try {
          dumpMeta = library.lookupFunction<_DumpMetaNative, _DumpMetaDart>('eden_dump_meta');
        } catch (_) {}

        _ListModsDart? listMods;
        _RemoveModDart? removeMod;
        _ApplyCheatsDart? applyCheats;
        try {
          applyCheats = library.lookupFunction<_ApplyCheatsNative, _ApplyCheatsDart>('eden_apply_cheats');
          listMods = library.lookupFunction<_ListModsNative, _ListModsDart>('eden_list_mods');
          removeMod = library.lookupFunction<_RemoveModNative, _RemoveModDart>('eden_remove_mod');
        } catch (_) {}
        _InstallModDart? installMod;
        try {
          installMod =
              library.lookupFunction<_InstallModNative, _InstallModDart>('eden_install_mod');
        } catch (_) {}

        _scan = scan;
        _scanPrograms = scanPrograms;
        _meta = meta;
        _launch = launch;
        _importKeys = importKeys;
        _importFirmware = importFirmware;
        _listDevices = listDevices;
        _configPath = configPath;
        _dataDirs = dataDirs;
        _versionInfo = versionInfo;
        _launchEmbedded = launchEmbedded;
        _gameRect = gameRect;
        _gameRunning = gameRunning;
        _getFps = getFps;
        _showGame = showGame;
        _hideGame = hideGame;
        _runtimeCheats = runtimeCheats;
        _setRuntimeCheat = setRuntimeCheat;
        _ownWindow = ownWindow;
        _stopGame = stopGame;
        _pauseGame = pauseGame;
        _resumeGame = resumeGame;
        _gamePaused = gamePaused;
        _keyboardPoll = keyboardPoll;
        _keyboardSubmit = keyboardSubmit;
        _setParent = setParent;
        _setEngine = setEngine;
        _setProfile = setProfile;
        _setLaunchTitle = setLaunchTitle;
        _writeCheatState = writeCheatState;
        _readCheatState = readCheatState;
        _setAddons = setAddons;
        _openPath = openPath;
        _dumpMeta = dumpMeta;
        _lastError = lastError;
        _free = free;
        _foregroundWindow = _bindForegroundWindow();
        _installMod = installMod;
        _listMods = listMods;
        _removeMod = removeMod;
        _applyCheats = applyCheats;
        return true;
      } catch (_) {
        continue;
      }
    }
    return false;
  }

  _ForegroundWindowDart? _bindForegroundWindow() {
    if (!Platform.isWindows) return null;
    try {
      final user32 = DynamicLibrary.open('user32.dll');
      return user32.lookupFunction<_ForegroundWindowNative, _ForegroundWindowDart>(
        'GetForegroundWindow',
      );
    } catch (_) {
      return null;
    }
  }

  Iterable<String> _candidates() {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final cwd = Directory.current.path;
    if (Platform.isWindows) {
      return [
        '$exeDir\\eden_host.dll',
        'eden_host.dll',
        '$cwd\\eden_host.dll',
      ];
    }
    if (Platform.isMacOS) {
      return ['libeden_host.dylib', '$exeDir/libeden_host.dylib'];
    }
    return ['libeden_host.so', '$exeDir/libeden_host.so'];
  }

  T? _callString<T>(Pointer<Utf8> Function() call, T Function(String text) decode) {
    final free = _free;
    if (free == null) return null;
    final pointer = call().cast<Utf8>();
    if (pointer.address == 0) return null;
    try {
      return decode(pointer.toDartString());
    } catch (_) {
      return null;
    } finally {
      free(pointer);
    }
  }

  /// Scan a directory and return raw contents grouped by title id.
  List<RawContent> scanDirectory(String path) {
    if (!ensureLoaded()) return const [];
    final scan = _scan;
    if (scan == null) return const [];
    final payload = _withNativeString(path, (native) {
      return _callString<Map<String, dynamic>>(
        () => scan(native),
        (text) => json.decode(text) as Map<String, dynamic>,
      );
    });
    if (payload == null) return const [];
    final contents = payload['contents'] as List<dynamic>? ?? const [];
    return contents.map((item) {
      final map = item as Map<String, dynamic>;
      final version = map['version'] as int? ?? 0;
      return RawContent(
        titleId: map['title_id'] as String,
        name: map['name'] as String,
        path: map['path'] as String,
        kind: switch (map['kind'] as String) {
          'update' => ContentKind.update,
          'dlc' => ContentKind.dlc,
          'mod' => ContentKind.mod,
          _ => ContentKind.base,
        },
        version: version == 0 ? '' : 'v$version',
      );
    }).toList();
  }

  /// Enumerate programs inside one container (multi-game bundles).
  List<Map<String, dynamic>> scanPrograms(String path) {
    if (!ensureLoaded()) return const [];
    final fn = _scanPrograms;
    if (fn == null) return const [];
    final decoded = _withNativeString(
      path,
      (native) => _callString<Map<String, dynamic>>(
        () => fn(native),
        (text) => json.decode(text) as Map<String, dynamic>,
      ),
    );
    if (decoded == null) return const [];
    return [
      for (final item in (decoded['programs'] as List<dynamic>? ?? const []))
        item as Map<String, dynamic>,
    ];
  }

  /// Read NACP metadata (title id, version, title, icon) for one file.
  Map<String, dynamic>? gameMetaRaw(String path) {
    if (!ensureLoaded()) return null;
    final meta = _meta;
    if (meta == null) return null;
    return _withNativeString(
      path,
      (native) => _callString<Map<String, dynamic>>(
        () => meta(native),
        (text) => json.decode(text) as Map<String, dynamic>,
      ),
    );
  }

  GameMeta? gameMeta(String path) {
    final raw = gameMetaRaw(path);
    if (raw == null) return null;
    final title = (raw['title'] as String? ?? '').trim();
    final iconText = raw['icon'] as String? ?? '';
    return GameMeta(
      title: title,
      icon: iconText.isEmpty ? const [] : base64Decode(iconText),
    );
  }

  bool launch(String path) {
    if (!ensureLoaded()) return false;
    final launch = _launch;
    if (launch == null) return false;
    return _withNativeString(path, (native) => launch(native)) == 0;
  }

  bool launchEmbedded(
    String path, {
    int? parent,
    String? profileId,
    String? titleId,
    String? updatePath,
    List<String> dlcPaths = const [],
  }) {
    if (!ensureLoaded()) return false;
    final setParent = _setParent;
    final setEngine = _setEngine;
    final setProfile = _setProfile;
    final launchEmbeddedFn = _launchEmbedded;
    if (setParent == null || setEngine == null || launchEmbeddedFn == null) {
      return false;
    }

    final window = parent ?? _ownWindow?.call() ?? _foregroundWindow?.call() ?? 0;
    if (window == 0) return false;
    setParent(window);
    if (titleId != null && titleId.isNotEmpty) {
      _withNativeString(titleId, (native) => _setLaunchTitle?.call(native) ?? 0);
    }
    if (setProfile != null && profileId != null && profileId.isNotEmpty) {
      _withNativeString(profileId, (native) => setProfile(native));
    }

    final engine = resolvedEnginePath;
    var config = GameConfigPaths.launchConfigPath(configPath(), titleId);
    if (config.isEmpty) {
      config = _engineConfigFor(engine) ?? '';
    }
    final setEngineResult = _withNativeString(engine, (engineNative) {
      return _withNativeString(config, (configNative) {
        return setEngine(engineNative, configNative);
      });
    });
    if (setEngineResult != 0) return false;

    final setAddonsFn = _setAddons;
    if (setAddonsFn != null) {
      final dlc = dlcPaths.join('\n');
      _withNativeString(updatePath ?? '', (updateNative) {
        return _withNativeString(dlc, (dlcNative) => setAddonsFn(updateNative, dlcNative));
      });
    }

    return _withNativeString(path, (native) => launchEmbeddedFn(native)) == 0;
  }

  String? _engineConfigFor(String engine) {
    final dir = File(engine).parent.path;
    final candidate = '$dir\\config\\sdl2-config.ini';
    return File(candidate).existsSync() ? candidate : null;
  }

  bool setGameRect(int x, int y, int width, int height) {
    if (!ensureLoaded()) return false;
    return _gameRect?.call(x, y, width, height) == 0;
  }

  bool gameRunning() {
    if (!ensureLoaded()) return false;
    return _gameRunning?.call() == 1;
  }

  bool pauseGame() {
    if (!ensureLoaded()) return false;
    final fn = _pauseGame;
    if (fn == null) return false;
    return fn() == 0;
  }

  bool resumeGame() {
    if (!ensureLoaded()) return false;
    final fn = _resumeGame;
    if (fn == null) return false;
    return fn() == 0;
  }

  bool gamePaused() {
    if (!ensureLoaded()) return false;
    return _gamePaused?.call() == 1;
  }

  Map<String, dynamic>? keyboardPoll() {
    if (!ensureLoaded()) return null;
    final fn = _keyboardPoll;
    if (fn == null) return null;
    final text = _callString<String>(fn, (value) => value);
    if (text == null || text.isEmpty) return null;
    try {
      return jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  bool keyboardSubmit(int requestId, String text, {required bool accepted}) {
    if (!ensureLoaded()) return false;
    final fn = _keyboardSubmit;
    if (fn == null) return false;
    return _withNativeString(
          text,
          (native) => fn(requestId, native, accepted ? 0 : 1),
        ) ==
        0;
  }

  void stopGame() {
    if (!ensureLoaded()) return;
    _stopGame?.call();
  }

  int importKeys(String path) {
    if (!ensureLoaded()) return -1;
    final fn = _importKeys;
    if (fn == null) return -1;
    return _withNativeString(path, (native) => fn(native));
  }

  int importFirmware(String path) {
    if (!ensureLoaded()) return -1;
    final fn = _importFirmware;
    if (fn == null) return -1;
    return _withNativeString(path, (native) => fn(native));
  }

  Map<String, dynamic>? versionInfo() {
    if (!ensureLoaded()) return null;
    final fn = _versionInfo;
    if (fn == null) return null;
    return _callString<Map<String, dynamic>>(
      fn,
      (text) => json.decode(text) as Map<String, dynamic>,
    );
  }

  List<VulkanDevice> listVulkanDevices() {
    if (!ensureLoaded()) return const [];
    final fn = _listDevices;
    if (fn == null) return const [];
    final decoded = _callString<Map<String, dynamic>>(
      fn,
      (text) => json.decode(text) as Map<String, dynamic>,
    );
    if (decoded == null) return const [];
    final list = decoded['devices'] as List<dynamic>? ?? const [];
    return list.map((item) {
      final map = item as Map<String, dynamic>;
      return VulkanDevice(
        index: map['index'] as int? ?? 0,
        name: map['name'] as String? ?? '',
        type: map['type'] as String? ?? '',
      );
    }).toList();
  }


  List<Map<String, dynamic>> listMods(String titleId) {
    if (!ensureLoaded()) return const [];
    final fn = _listMods;
    if (fn == null) return const [];
    return _withNativeString(titleId, (native) {
      return _callString<List<Map<String, dynamic>>>(
        () => fn(native),
        (text) => ((json.decode(text) as Map<String, dynamic>)['mods'] as List<dynamic>)
            .cast<Map<String, dynamic>>(),
      ) ?? const [];
    });
  }

  int applyCheats(String titleId, String disabledLines) {
    if (!ensureLoaded()) return -1;
    final fn = _applyCheats;
    if (fn == null) return -1;
    return _withNativeString(titleId,
        (id) => _withNativeString(disabledLines, (value) => fn(id, value)));
  }

  int removeMod(String titleId, String name) {
    if (!ensureLoaded()) return -1;
    final fn = _removeMod;
    if (fn == null) return -1;
    return _withNativeString(titleId, (id) => _withNativeString(name, (value) => fn(id, value)));
  }

  /// Install a LayeredFS patch directory for [titleId]; returns copied files.
  int installMod(String titleId, String source) {
    if (!ensureLoaded()) return -1;
    final fn = _installMod;
    if (fn == null) return -1;
    return _withNativeString(titleId, (idNative) {
      return _withNativeString(source, (sourceNative) => fn(idNative, sourceNative));
    });
  }

  List<Map<String, dynamic>> runtimeCheats() {
    if (!ensureLoaded()) return const [];
    final fn = _runtimeCheats;
    if (fn == null) return const [];
    final list = _callString<List<Map<String, dynamic>>>(
      fn,
      (text) => (json.decode(text) as List<dynamic>).cast<Map<String, dynamic>>(),
    );
    return list ?? const [];
  }

  int setRuntimeCheat(int id, bool enabled) {
    if (!ensureLoaded()) return -1;
    final fn = _setRuntimeCheat;
    if (fn == null) return -1;
    return fn(id, enabled ? 1 : 0);
  }

  String readCheatState(String titleId) {
    final fn = _readCheatState;
    if (fn == null) return '';
    return _withNativeString(titleId, (id) {
          return _callString<String>(() => fn(id), (text) => text) ?? '';
        }) ??
        '';
  }

  int writeCheatState(String titleId, String content) {
    final fn = _writeCheatState;
    if (fn == null) return -1;
    return _withNativeString(
        titleId, (id) => _withNativeString(content, (value) => fn(id, value)));
  }

  void hideGame() {
    final fn = _hideGame;
    if (fn != null) fn();
  }

  void showGame() {
    final fn = _showGame;
    if (fn != null) fn();
  }

  int getFps() {
    final fn = _getFps;
    if (fn == null) return 0;
    return fn();
  }


  String configPath() {
    if (!ensureLoaded()) return '';
    final fn = _configPath;
    if (fn == null) return '';
    return _callString<String>(fn, (text) => text) ?? '';
  }

  Map<String, String> dataDirectories() {
    if (!ensureLoaded()) return const {};
    final fn = _dataDirs;
    if (fn == null) return const {};
    final decoded = _callString<Map<String, dynamic>>(
      fn,
      (text) => json.decode(text) as Map<String, dynamic>,
    );
    if (decoded == null) return const {};
    return {
      for (final entry in decoded.entries)
        if (entry.value is String) entry.key: entry.value as String,
    };
  }

  int openPath(String path, {bool selectFile = false}) {
    if (!ensureLoaded()) return -1;
    final fn = _openPath;
    if (fn == null) return -2;
    return _withNativeString(path, (native) => fn(native, selectFile ? 1 : 0));
  }

  int dumpMetaRaw(String path, String outputPath) {
    if (!ensureLoaded()) return -1;
    final fn = _dumpMeta;
    if (fn == null) return -2;
    final setEngine = _setEngine;
    final setProfile = _setProfile;
    if (setEngine != null) {
      final engine = resolvedEnginePath;
      final config = _engineConfigFor(engine);
      _withNativeString(engine, (engineNative) {
        return _withNativeString(
            config ?? '', (configNative) => setEngine(engineNative, configNative));
      });
    }
    return _withNativeString(path, (gameNative) {
      return _withNativeString(outputPath, (outNative) => fn(gameNative, outNative));
    });
  }

  static Map<String, dynamic>? dumpMetaViaEngine(String path) {
    Directory? temp;
    try {
      temp = Directory.systemTemp.createTempSync('yinglong_meta_');
      final out = '${temp.path}\\meta.json';
      final code = EdenFfi.instance.dumpMetaRaw(path, out);
      if (code != 0) return null;
      final file = File(out);
      if (!file.existsSync()) return null;
      final text = file.readAsStringSync();
      if (!text.startsWith('{')) return null;
      return jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      return null;
    } finally {
      try {
        temp?.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  String lastError() {
    final lastError = _lastError;
    final free = _free;
    if (lastError == null || free == null) return '';
    final pointer = lastError().cast<Utf8>();
    if (pointer.address == 0) return '';
    try {
      return pointer.toDartString();
    } finally {
      free(pointer);
    }
  }
}

T _withNativeString<T>(String text, T Function(Pointer<Utf8> native) body) {
  final native = text.toNativeUtf8();
  try {
    return body(native);
  } finally {
    malloc.free(native);
  }
}
