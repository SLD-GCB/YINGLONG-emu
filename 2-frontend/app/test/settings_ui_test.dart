import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiaolong/screens/settings_screen.dart';
import 'package:jiaolong/services/config_store.dart';

void main() {
  testWidgets('枚举设置显示为下拉框而不是数字输入', (tester) async {
    final dir = Directory.systemTemp.createTempSync('jiaolong_cfg_ui');
    final file = File('${dir.path}\\sdl2-config.ini');
    file.writeAsStringSync('''
[CPU]
cpu_accuracy=1
cpu_backend=0
cpu_ticks=16000

[Renderer]
resolution_setup=3
backend=1
use_vsync=2

[Controls]
input_device=auto
player_0_connected=true
player_0_body_color_left=702950
''');

    ConfigStore.instance.overridePath = file.path;
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SettingsScreen())));
    await tester.pumpAndSettle();

    // 展开 CPU 分组（默认折叠）
    await tester.tap(find.text('CPU').first);
    await tester.pumpAndSettle();

    // 枚举项渲染为 DropdownButton，而不是数值输入框
    expect(find.byType(DropdownButton<int>), findsWidgets);
    // 中文/枚举标签存在
    expect(find.textContaining('Dynarmic'), findsWidgets);

    // 控制分组：玩家字段已汉化，颜色项有色块
    await tester.tap(find.text('控制').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('玩家 1'), findsWidgets);
    expect(find.textContaining('#'), findsWidgets);

    ConfigStore.instance.overridePath = null;
    dir.deleteSync(recursive: true);
  });
}
