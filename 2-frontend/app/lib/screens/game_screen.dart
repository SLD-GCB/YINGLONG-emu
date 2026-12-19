import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../ffi/eden_ffi.dart';
import '../models/game_entry.dart';
import '../services/cheat_store.dart';
import '../services/config_store.dart';
import '../services/engine_input_service.dart';
import '../services/profile_store.dart';
import '../theme/app_theme.dart';
import '../widgets/game_text_input_dialog.dart';

/// 单窗口游戏页：菜单/状态栏由 Flutter 画，引擎窗口作为子窗口嵌入中间的
/// 游戏区域。子窗口始终盖在 Flutter 之上，所以游戏区域里不要再叠交互控件。
class GameScreen extends StatefulWidget {
  const GameScreen({super.key, required this.game});

  final GameEntry game;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  final GlobalKey _viewportKey = GlobalKey();
  Timer? _poll;
  String? _error;
  bool _running = false;
  bool _starting = false;
  bool _showLaunchOverlay = true;
  int _fps = 0;
  bool _paused = false;
  bool _gameWindowShown = false;
  bool _keyboardDialogOpen = false;
  Color _accentColor = AppTheme.accent;
  late final AnimationController _launchAnim;
  DateTime _lastRectSync = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _launchAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _launch();
    });
    ProfileStore.instance.load().then((_) {
      if (mounted) setState(() {});
    });
    _loadCoverColor();
  }

  Future<void> _loadCoverColor() async {
    final path = widget.game.iconPath;
    if (path == null || path.isEmpty) return;
    try {
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 64, targetHeight: 64);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return;
      final pixels = data.buffer.asUint8List();
      var r = 0, g = 0, b = 0, count = 0;
      for (var i = 0; i + 3 < pixels.length; i += 16) {
        final pr = pixels[i], pg = pixels[i + 1], pb = pixels[i + 2];
        final maxC = [pr, pg, pb].reduce((a, c) => a > c ? a : c);
        final minC = [pr, pg, pb].reduce((a, c) => a < c ? a : c);
        if (maxC - minC < 35) continue; // skip grey/black/white
        r += pr;
        g += pg;
        b += pb;
        count++;
      }
      if (count == 0) return;
      final color = Color.fromARGB(255, r ~/ count, g ~/ count, b ~/ count);
      final hsl = HSLColor.fromColor(color);
      final tuned = hsl
          .withSaturation((hsl.saturation * 1.35).clamp(0.45, 0.95))
          .withLightness(hsl.lightness.clamp(0.35, 0.62))
          .toColor();
      if (mounted) setState(() => _accentColor = tuned);
    } catch (_) {}
  }

  Future<void> _launch() async {
    if (!EdenFfi.instance.ensureLoaded()) {
      _fail('eden_host.dll 未加载。请把它和 yinglong.exe 放在同一目录。');
      return;
    }
    if (!CheatStore.prepareForLaunch(widget.game.titleId)) {
      _fail('金手指选择无法写入引擎，已取消启动。');
      return;
    }

    final inputService = EngineInputService(
      configPath: ConfigStore.globalConfigPath,
    );
    try {
      await inputService.applyGlobalMapping();
    } catch (error) {
      await inputService.stop();
      _fail('手柄自动映射失败：$error');
      return;
    }
    await inputService.stop();
    if (!mounted) return;
    if (ConfigStore.isGameEnabled(widget.game.titleId)) {
      final synced = await ConfigStore.syncGameInputFromGlobal(widget.game.titleId);
      if (!mounted) return;
      if (!synced) {
        _fail('手柄自动映射同步到独立配置失败');
        return;
      }
    }

    setState(() {
      _starting = true;
      _showLaunchOverlay = true;
      _error = null;
      _paused = false;
      _gameWindowShown = false;
      _keyboardDialogOpen = false;
    });

    final profile = ProfileStore.instance.selected;
    final ok = EdenFfi.instance.launchEmbedded(
      widget.game.basePath,
      profileId: profile?.id,
      titleId: widget.game.titleId,
      updatePath: widget.game.updatePath,
      dlcPaths: widget.game.dlcPaths,
    );
    if (!ok) {
      final reason = EdenFfi.instance.lastError();
      _fail(reason.isEmpty ? '引擎启动失败' : reason);
      return;
    }

    if (!mounted) return;
    setState(() {
      _running = true;
      _starting = false;
    });
    _syncRect(force: true);
    _waitForFirstFrame();

    _poll = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (!EdenFfi.instance.gameRunning()) {
        _leave();
        return;
      }
      final paused = EdenFfi.instance.gamePaused();
      if (paused != _paused) {
        if (!mounted) return;
        setState(() {
          _paused = paused;
          if (paused) _fps = 0;
        });
      }
      if (_paused) {
        return;
      }
      _pollKeyboardRequest();
      final fps = EdenFfi.instance.getFps();
      if (fps != _fps && mounted) {
        setState(() => _fps = fps);
      }
      _syncRect();
    });
  }

  /// Keep the launch page up until the emulator paints its first real frame.
  void _waitForFirstFrame() {
    Timer.periodic(const Duration(milliseconds: 200), (timer) {
      if (!mounted || !_showLaunchOverlay) {
        timer.cancel();
        return;
      }
      if (_error != null) {
        timer.cancel();
        return;
      }
      if (!EdenFfi.instance.gameRunning()) {
        timer.cancel();
        return;
      }
      if (EdenFfi.instance.getFps() > 0) {
        timer.cancel();
        setState(() => _showLaunchOverlay = false);
        Future<void>.delayed(const Duration(milliseconds: 600), () {
          if (mounted && _running) {
            EdenFfi.instance.showGame();
            if (mounted) {
              setState(() => _gameWindowShown = true);
            }
          }
        });
      }
    });
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _running = false;
      _starting = false;
      _showLaunchOverlay = false;
      _paused = false;
      _gameWindowShown = false;
      _keyboardDialogOpen = false;
    });
  }

  /// 把 Flutter 逻辑坐标换算成父窗口客户区的物理像素。
  void _syncRect({bool force = false}) {
    if (!mounted || !_running || _paused) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastRectSync).inMilliseconds < 100) return;

    final context = _viewportKey.currentContext;
    if (context == null) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.isEmpty) return;

    final origin = box.localToGlobal(Offset.zero);
    final ratio = MediaQuery.of(context).devicePixelRatio;
    _lastRectSync = now;
    EdenFfi.instance.setGameRect(
      (origin.dx * ratio).round(),
      (origin.dy * ratio).round(),
      (box.size.width * ratio).round(),
      (box.size.height * ratio).round(),
    );
  }

  void _leave() {
    _poll?.cancel();
    _poll = null;
    if (_running) {
      EdenFfi.instance.stopGame();
    }
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _restart() {
    EdenFfi.instance.stopGame();
    _poll?.cancel();
    _poll = null;
    setState(() {
      _running = false;
      _error = null;
      _paused = false;
      _gameWindowShown = false;
      _fps = 0;
      _keyboardDialogOpen = false;
    });
    _launch();
  }

  void _togglePause() {
    if (!_running || !EdenFfi.instance.supportsPause) {
      return;
    }
    final next = !_paused;
    final ok = next ? EdenFfi.instance.pauseGame() : EdenFfi.instance.resumeGame();
    if (!ok) {
      final reason = EdenFfi.instance.lastError();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${next ? '暂停' : '继续'}模拟失败${reason.isEmpty ? '' : '：$reason'}'),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }
    setState(() {
      _paused = next;
      if (next) _fps = 0;
    });
    if (!next) {
      Future<void>.delayed(const Duration(milliseconds: 150), () {
        if (mounted && _running && !_paused && _gameWindowShown) {
          EdenFfi.instance.showGame();
        }
      });
    }
  }

  void _pollKeyboardRequest() {
    if (_keyboardDialogOpen || !EdenFfi.instance.supportsKeyboard) {
      return;
    }
    final request = EdenFfi.instance.keyboardPoll();
    if (request == null) {
      return;
    }
    final id = (request['id'] as num?)?.toInt() ?? 0;
    if (id <= 0) {
      return;
    }
    _keyboardDialogOpen = true;
    _showKeyboardRequest(id, request);
  }

  Future<void> _showKeyboardRequest(int id, Map<String, dynamic> request) async {
    final wasShown = _gameWindowShown;
    if (mounted && wasShown && _running && !_paused) {
      EdenFfi.instance.hideGame();
    }
    String? input;
    if (mounted) {
      input = await GameTextInputDialog.show(
        context,
        title: (request['title'] as String? ?? '').trim(),
        description: request['guide'] as String? ?? '',
        initialText: request['initial'] as String? ?? '',
        maxLength: (request['maxLength'] as num?)?.toInt() ?? 0,
        minLength: (request['minLength'] as num?)?.toInt() ?? 0,
        password: request['password'] == true,
        numericOnly: (request['type'] as num?)?.toInt() == 1,
        allowCancel: request['disableCancel'] != true,
      );
    }
    final accepted = input != null;
    EdenFfi.instance.keyboardSubmit(id, input ?? '', accepted: accepted);
    _keyboardDialogOpen = false;
    if (mounted && wasShown && _running && !_paused) {
      EdenFfi.instance.showGame();
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncRect(force: true));
  }

  @override
  void dispose() {
    _launchAnim.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    if (_running) {
      EdenFfi.instance.stopGame();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            _menuBar(context),
            Expanded(
              child: Stack(
                children: [
                  Container(key: _viewportKey, color: Colors.black),
                  IgnorePointer(
                    ignoring: !_showLaunchOverlay,
                    child: AnimatedOpacity(
                      opacity: _showLaunchOverlay ? 1 : 0,
                      duration: const Duration(milliseconds: 500),
                      curve: Curves.easeOut,
                      child: _startingOverlay(),
                    ),
                  ),
                  if (_error != null) _errorOverlay(_error!),
                ],
              ),
            ),
            _statusBar(),
          ],
        ),
      ),
    );
  }

  Widget _menuBar(BuildContext context) {
    return Container(
      height: 40,
      color: AppTheme.surface,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          IconButton(
            tooltip: '返回游戏库',
            onPressed: _leave,
            icon: const Icon(Icons.arrow_back, size: 20),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              widget.game.name,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          if (_running)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(
                '用户：${ProfileStore.instance.selected?.name ?? '-'}',
                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
              ),
            ),
          if (_running)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(
                '$_fps FPS',
                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
              ),
            ),
          if (_running)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: _RunningBadge(paused: _paused),
            ),
          IconButton(
            tooltip: _paused ? '继续模拟' : '暂停模拟',
            onPressed:
                _running && EdenFfi.instance.supportsPause ? _togglePause : null,
            icon: Icon(_paused ? Icons.play_arrow : Icons.pause, size: 20),
          ),
          IconButton(
            tooltip: '已启用的金手指',
            onPressed: _running && !_paused ? _showCheatPanel : null,
            icon: const Icon(Icons.code, size: 20),
          ),
          IconButton(
            tooltip: '重新启动引擎',
            onPressed: _running ? _restart : null,
            icon: const Icon(Icons.refresh, size: 20),
          ),
          IconButton(
            tooltip: '退出游戏',
            onPressed: _leave,
            icon: const Icon(Icons.stop_circle_outlined, size: 20),
          ),
        ],
      ),
    );
  }

  Future<void> _showCheatPanel() async {
    // The emulator window is a native child drawn above Flutter, so hide it
    // while the panel is open or the dialog would be invisible.
    EdenFfi.instance.hideGame();
    await showDialog<void>(
      context: context,
      builder: (context) => _EnabledCheatPanel(titleId: widget.game.titleId),
    );
    if (mounted && _running) {
      EdenFfi.instance.showGame();
    }
  }

  Widget _startingOverlay() {
    final iconPath = widget.game.iconPath;
    return Container(
      color: AppTheme.background,
      alignment: Alignment.center,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 220,
            height: 220,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              boxShadow: const [
                BoxShadow(color: Colors.black45, blurRadius: 24, offset: Offset(0, 8)),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: iconPath != null && File(iconPath).existsSync()
                ? Image.file(File(iconPath), fit: BoxFit.cover)
                : Container(
                    color: AppTheme.surfaceAlt,
                    child: Icon(Icons.videogame_asset_outlined,
                        size: 64, color: AppTheme.textSecondary.withOpacity(0.35)),
                  ),
          ),
          const SizedBox(width: 44),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '正在启动 ${widget.game.name}',
                style: TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 40),
              SizedBox(
                width: 460,
                height: 8,
                child: AnimatedBuilder(
                  animation: _launchAnim,
                  builder: (context, _) {
                    final progress =
                        Curves.easeInOut.transform(_launchAnim.value);
                    return Stack(
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            color: AppTheme.textPrimary.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        Positioned(
                          left: (460 - 190) * progress,
                          top: 0,
                          bottom: 0,
                          width: 190,
                          child: Container(
                            decoration: BoxDecoration(
                              color: _accentColor,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
  Widget _errorOverlay(String message) {
    return Container(
      color: AppTheme.background,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.error_outline, color: Colors.orangeAccent, size: 20),
                SizedBox(width: 8),
                Text('引擎启动失败', style: TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 12),
            SelectableText(
              message,
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, height: 1.5),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: _restart,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('重试'),
                ),
                const SizedBox(width: 12),
                TextButton(onPressed: _leave, child: const Text('返回游戏库')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusBar() {
    final state = !_running ? '已停止' : (_paused ? '已暂停' : '运行中');
    final details = '$state · Vulkan · ${widget.game.titleId}';
    return Container(
      height: 26,
      color: AppTheme.surface,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          Expanded(
            child: Text(
              details,
              style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
            ),
          ),
          Text(
            EdenFfi.instance.resolvedEnginePath,
            style: TextStyle(
              fontSize: 10,
              color: AppTheme.textSecondary.withOpacity(0.6),
            ),
          ),
        ],
      ),
    );
  }
}

class _RunningBadge extends StatelessWidget {
  const _RunningBadge({required this.paused});

  final bool paused;

  @override
  Widget build(BuildContext context) {
    final color = paused ? const Color(0xFFFFB300) : const Color(0xFF4CAF50);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(paused ? '已暂停' : '运行中',
            style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
      ],
    );
  }
}

/// Read-only list of the cheats enabled in the library before launch.
class _EnabledCheatPanel extends StatelessWidget {
  const _EnabledCheatPanel({required this.titleId});

  final String titleId;

  @override
  Widget build(BuildContext context) {
    final cheats = CheatStore.enabledEntries(titleId);
    return AlertDialog(
      title: const Text('已启用的金手指'),
      content: SizedBox(
        width: 400,
        height: 340,
        child: cheats.isEmpty
            ? Center(
                child: Text('本次启动没有启用金手指',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
              )
            : ListView(
                children: [
                  for (final cheat in cheats)
                    ListTile(
                      dense: true,
                      title: Text(cheat.name,
                          style: const TextStyle(fontSize: 12)),
                      subtitle: Text(cheat.file,
                          style: TextStyle(
                              fontSize: 10, color: AppTheme.textSecondary)),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
