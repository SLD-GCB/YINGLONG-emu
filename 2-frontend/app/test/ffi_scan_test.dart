import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiaolong/ffi/ruzu_ffi.dart';

void main() {
  test('FFI 扫描 testdata 能识别 Title ID', () {
    const dir = r'D:\github_code\code\cc++\porject\switch-emultor-development_tool\testdata';
    if (!Directory(dir).existsSync()) {
      return; // 没有测试数据时跳过
    }
    if (!RuzuFfi.instance.ensureLoaded()) {
      return; // 未构建 DLL 时跳过
    }
    final contents = RuzuFfi.instance.scanDirectory(dir);
    expect(contents, isNotEmpty);
    expect(contents.map((c) => c.titleId), contains('0100B3F000BE2000'));
  });

  test('FFI 扫描含中文路径的目录不崩溃', () {
    const dir = r'D:\模拟器\ryujinx\switchgame';
    if (!Directory(dir).existsSync()) {
      return;
    }
    if (!RuzuFfi.instance.ensureLoaded()) {
      return;
    }
    final contents = RuzuFfi.instance.scanDirectory(dir);
    // 该目录里既有中文名文件也有游戏；不应因为中文文件名 panic
    expect(contents, isNotEmpty);
    expect(contents.any((c) => c.titleId.startsWith('0100')), isTrue);
  });

  test('FFI 读取 NACP 游戏名与封面', () {
    const file =
        r'D:\github_code\code\cc++\porject\switch-emultor-development_tool\testdata\Pokken Tournament DX [0100b3f000be2000][US][v0].nsp';
    if (!File(file).existsSync()) return;
    if (!RuzuFfi.instance.ensureLoaded()) return;

    final meta = RuzuFfi.instance.gameMeta(file);
    expect(meta, isNotNull);
    expect(meta!.title.toUpperCase(), contains('POKK'));
    expect(meta.icon, isNotEmpty);
  });

  test('文件名没有 Title ID 时按内容解析（Ylands）', () {
    const dir = r'D:\模拟器\ryujinx\switchgame\Ylands';
    if (!Directory(dir).existsSync()) return;
    if (!RuzuFfi.instance.ensureLoaded()) return;

    final contents = RuzuFfi.instance.scanDirectory(dir);
    expect(contents, isNotEmpty);
    expect(contents.first.titleId, startsWith('0100'));
  });
}
