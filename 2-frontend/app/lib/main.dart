// 应龙模拟器 Flutter 前端入口。
//
// UI 按 ruzu(原 GTK 前端) 的布局复刻：
// 左侧导航 + 游戏库 / 输入映射 / 联机 / 设置 / 关于。
// 游戏库按 title id 聚合，更新/DLC/补丁自动归类（无需手动安装）。

import 'dart:io';

import 'package:flutter/material.dart';

import 'i18n/app_i18n.dart';
import 'screens/input_settings_screen.dart';
import 'screens/library_screen.dart';
import 'screens/lobby_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/users_screen.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppI18n.instance.load();
  runApp(const JiaolongApp());
}

class JiaolongApp extends StatelessWidget {
  const JiaolongApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '应龙模拟器',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _index,
            onDestinationSelected: (value) => setState(() => _index = value),
            labelType: NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: ClipOval(
                child: Image.asset(
                  'assets/yinglong_icon.png',
                  width: 40,
                  height: 40,
                  fit: BoxFit.cover,
                ),
              ),
            ),
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.grid_view),
                label: Text('游戏库'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.sports_esports),
                label: Text('手柄'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.groups),
                label: Text('联机'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.person),
                label: Text('用户'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.tune),
                label: Text('设置'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.info_outline),
                label: Text('关于'),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: ColoredBox(
              color: AppTheme.background,
              child: IndexedStack(
              index: _index,
              children: [
                const LibraryScreen(),
                InputSettingsScreen(active: _index == 1),
                const LobbyScreen(),
                const UsersScreen(),
                const SettingsScreen(),
                const AboutScreen(),
              ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  static const String _injectedVersion =
      String.fromEnvironment('YINGLONG_VERSION', defaultValue: '');

  static String _version() {
    if (_injectedVersion.isNotEmpty) {
      return _injectedVersion;
    }
    try {
      final exeDir = File(Platform.resolvedExecutable).parent;
      final candidates = <File>[
        File('${exeDir.path}${Platform.pathSeparator}version.json'),
        File('${exeDir.parent.parent.parent.path}${Platform.pathSeparator}version.json'),
      ];
      final dataDir = Platform.environment['YINGLONG_DATA_DIR'];
      if (dataDir != null && dataDir.isNotEmpty) {
        candidates.add(File(
            '${Directory(dataDir).parent.parent.path}${Platform.pathSeparator}version.json'));
      }
      for (final file in candidates) {
        if (!file.existsSync()) continue;
        final match =
            RegExp(r'"version"\s*:\s*"([^"]+)"').firstMatch(file.readAsStringSync());
        if (match != null) return match.group(1)!;
      }
    } catch (_) {}
    return '未知';
  }

  static Widget _section(BuildContext context, String title, List<Widget> children) {
    return Card(
      color: AppTheme.surface,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }

  static Widget _line(String text, {bool bullet = false, String? number}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (number != null)
            SizedBox(
              width: 24,
              child: Text(number, style: TextStyle(color: AppTheme.accent, fontWeight: FontWeight.w600)),
            )
          else if (bullet)
            Padding(
              padding: const EdgeInsets.only(top: 7, right: 8, left: 4),
              child: Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(color: AppTheme.accent, shape: BoxShape.circle),
              ),
            ),
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 13, height: 1.5, color: AppTheme.textPrimary)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset('assets/yinglong_icon.png', width: 56, height: 56, fit: BoxFit.cover),
            ),
            const SizedBox(width: 16),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('应龙模拟器', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text('Yinglong ${_version()}',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
              ],
            ),
          ],
        ),
        const SizedBox(height: 20),
        _section(context, '基本信息', [
          _line('引擎：Eden（yuzu 分支，C++ / Vulkan）'),
          _line('前端：Flutter（Windows 桌面）'),
          _line('许可证：GPL-3.0-or-later'),
          _line('本软件不包含任何任天堂游戏、密钥或系统文件。'),
        ]),
        _section(context, '使用方法', [
          _line('点击「游戏库」右上角「添加游戏目录」，选择放有游戏文件的文件夹。', number: '1.'),
          _line('在「设置」中导入密钥（prod.keys）和固件（nand 目录），首次使用必须完成。', number: '2.'),
          _line('返回游戏库，点右上角「刷新」；封面、中文名、版本、更新/DLC 会自动识别。', number: '3.'),
          _line('在「用户」页创建账号，启动游戏前会弹出账号选择，每个账号拥有独立存档。', number: '4.'),
          _line('在「输入」页连接并映射手柄，绑定立即生效。', number: '5.'),
          _line('补丁/金手指放到游戏目录后刷新即可自动安装；金手指在「补丁 / 金手指」页选择启动时启用的条目，运行中右上角 </> 只显示已启用内容。', number: '6.'),
          _line('联网游戏（如 Ylands）无需额外设置，默认允许联网并模拟账号。', number: '7.'),
        ]),
        _section(context, '注意事项', [
          _line('所有数据（游戏库缓存、存档、配置、补丁）都保存在 exe 同级的 yinglong 目录中，迁移时整体复制该目录即可。'),
          _line('密钥与固件需自行准备，本软件不提供也不分发。'),
          _line('请仅运行自己合法拥有的游戏备份。'),
          _line('更新包只自动加载版本最高的那一个；同一游戏多个更新同时存在时旧版本不会参与加载。'),
          _line('修改器/汉化需为 LayeredFS 结构（romfs/exefs/cheats 目录），zip 压缩包不会自动解压。'),
          _line('删除补丁只删除引擎内的副本，不会删除游戏目录里的源文件。'),
          _line('与真实 Switch 相比，LDN 本地无线联机尚未实现。'),
          _line('金手指可能影响存档或进度，请谨慎使用并做好备份。'),
        ]),
        _section(context, '目录结构', [
          _line('yinglong\\engine\\user\\：引擎数据（密钥、固件、存档、配置）'),
          _line('yinglong\\frontend\\：前端数据（游戏库缓存、封面、用户）'),
          _line('yinglong\\engine\\user\\sdmc\\atmosphere\\contents\\<TitleID>\\：已安装的补丁/金手指'),
          _line('yinglong\\engine\\user\\profiles\\<用户UUID>\\save：每个账号的独立存档'),
        ]),
      ],
    );
  }
}
