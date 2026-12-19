import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../ffi/eden_ffi.dart';

/// 引擎侧手柄服务的客户端。
///
/// 所有设备枚举、捕获、映射、配置写入都由引擎完成；前端只发送命令并展示
/// 引擎返回的状态。
class EngineInputService {
  EngineInputService({this.configPath});

  static const String _prefix = '@@YINGLONG_INPUT@@';

  /// The config this helper reads and writes. Null keeps the engine default.
  final String? configPath;

  Process? _process;
  StreamSubscription<String>? _stdoutSubscription;
  StreamSubscription<String>? _stderrSubscription;
  Completer<Map<String, dynamic>>? _pending;
  Future<void> _queue = Future<void>.value();
  String lastError = '';

  bool get isRunning => _process != null;

  Future<void> _ensureStarted() async {
    if (_process != null) {
      return;
    }
    final engine = EdenFfi.instance.resolvedEnginePath;
    if (engine.isEmpty || !File(engine).existsSync()) {
      throw StateError('找不到引擎：$engine');
    }
    final arguments = <String>['--input-service'];
    if (configPath != null && configPath!.isNotEmpty) {
      arguments.addAll(['-c', configPath!]);
    }
    final process = await Process.start(
      engine,
      arguments,
      workingDirectory: File(engine).parent.path,
    );
    _process = process;
    _stdoutSubscription = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_onLine, onError: (Object error) {
      lastError = '$error';
      _failPending(error);
    });
    _stderrSubscription = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      if (line.trim().isNotEmpty) {
        lastError = line;
      }
    });
    unawaited(process.exitCode.then((code) {
      if (!identical(_process, process)) {
        return;
      }
      _process = null;
      _failPending(StateError('引擎输入服务已退出（$code）'));
      _stdoutSubscription?.cancel();
      _stderrSubscription?.cancel();
      _stdoutSubscription = null;
      _stderrSubscription = null;
    }));
  }

  void _failPending(Object error) {
    final pending = _pending;
    _pending = null;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(error);
    }
  }

  void _onLine(String line) {
    if (!line.startsWith(_prefix)) {
      return;
    }
    final pending = _pending;
    if (pending == null || pending.isCompleted) {
      return;
    }
    try {
      final decoded = jsonDecode(line.substring(_prefix.length));
      if (decoded is Map<String, dynamic>) {
        pending.complete(decoded);
      } else {
        pending.completeError(const FormatException('引擎输入响应格式错误'));
      }
    } catch (error) {
      pending.completeError(error);
    }
  }

  Future<Map<String, dynamic>> _send(String command) {
    final next = _queue.then<void>((_) {}, onError: (_) {}).then((_) => _sendNow(command));
    _queue = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  Future<Map<String, dynamic>> _sendNow(String command) async {
    await _ensureStarted();
    final process = _process;
    if (process == null) {
      throw StateError('引擎输入服务未启动');
    }
    final completer = Completer<Map<String, dynamic>>();
    _pending = completer;
    try {
      process.stdin.write('$command\n');
      await process.stdin.flush();
      return await completer.future.timeout(const Duration(seconds: 5));
    } catch (error) {
      if (identical(_pending, completer)) {
        _pending = null;
      }
      lastError = '$error';
      rethrow;
    } finally {
      if (identical(_pending, completer)) {
        _pending = null;
      }
    }
  }

  Map<String, dynamic> _ensureOk(Map<String, dynamic> response) {
    if (response['ok'] != true) {
      throw StateError((response['error'] ?? '引擎输入操作失败').toString());
    }
    return response;
  }

  Future<InputStatus> status() async {
    return InputStatus.fromJson(_ensureOk(await _send('STATUS')));
  }

  Future<CaptureResult> begin(int player, String kind, int index) async {
    return CaptureResult.fromJson(
      _ensureOk(await _send('BEGIN $player $kind $index')),
    );
  }

  Future<CaptureResult> poll() async {
    return CaptureResult.fromJson(_ensureOk(await _send('POLL')));
  }

  Future<void> cancel() async {
    try {
      _ensureOk(await _send('CANCEL'));
    } catch (_) {
      // 服务退出时无需再上报取消失败。
    }
  }

  Future<void> clear(int player, String kind, int index) async {
    _ensureOk(await _send('CLEAR $player $kind $index'));
  }

  Future<void> setMultiplayer(bool enabled) async {
    _ensureOk(await _send('MULTIPLAYER ${enabled ? 'on' : 'off'}'));
  }

  Future<void> applyGlobalMapping() async {
    _ensureOk(await _send('APPLY'));
  }

  Future<void> stop() async {
    final process = _process;
    _process = null;
    final pending = _pending;
    _pending = null;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(StateError('引擎输入服务已停止'));
    }
    await _stdoutSubscription?.cancel();
    await _stderrSubscription?.cancel();
    _stdoutSubscription = null;
    _stderrSubscription = null;
    if (process == null) {
      _queue = Future<void>.value();
      return;
    }
    try {
      await process.stdin.close();
    } catch (_) {}
    process.kill();
    try {
      await process.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {}
    _queue = Future<void>.value();
  }
}

class CaptureResult {
  const CaptureResult({required this.state, this.param, this.error});

  factory CaptureResult.fromJson(Map<String, dynamic> json) {
    return CaptureResult(
      state: (json['state'] ?? 'unknown').toString(),
      param: json['param']?.toString(),
      error: json['error']?.toString(),
    );
  }

  final String state;
  final String? param;
  final String? error;
}

class InputStatus {
  const InputStatus({
    required this.buttons,
    required this.sticks,
    required this.players,
    required this.multiplayer,
  });

  factory InputStatus.fromJson(Map<String, dynamic> json) {
    final buttons = <String>[
      for (final value in (json['buttons'] as List<dynamic>? ?? const []))
        value.toString(),
    ];
    final sticks = <String>[
      for (final value in (json['sticks'] as List<dynamic>? ?? const []))
        value.toString(),
    ];
    final players = <InputPlayer>[
      for (final value in (json['players'] as List<dynamic>? ?? const []))
        if (value is Map<String, dynamic>) InputPlayer.fromJson(value),
    ];
    return InputStatus(
      buttons: buttons,
      sticks: sticks,
      players: players,
      multiplayer: json['multiplayer'] == true,
    );
  }

  final List<String> buttons;
  final List<String> sticks;
  final List<InputPlayer> players;
  final bool multiplayer;
}

class InputPlayer {
  const InputPlayer({
    required this.index,
    required this.connected,
    required this.buttons,
    required this.sticks,
  });

  factory InputPlayer.fromJson(Map<String, dynamic> json) {
    return InputPlayer(
      index: (json['index'] as num?)?.toInt() ?? 0,
      connected: json['connected'] == true,
      buttons: [
        for (final value in (json['buttons'] as List<dynamic>? ?? const []))
          value.toString(),
      ],
      sticks: [
        for (final value in (json['sticks'] as List<dynamic>? ?? const []))
          value.toString(),
      ],
    );
  }

  final int index;
  final bool connected;
  final List<String> buttons;
  final List<String> sticks;
}
