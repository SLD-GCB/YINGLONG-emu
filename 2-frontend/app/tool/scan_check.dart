// 诊断脚本：直接用 Dart 调 eden_host，验证扫描链路。
// 用法：在 2-frontend/app 目录下 `dart run tool/scan_check.dart <目录>`。
import 'dart:io';

import '../lib/ffi/eden_ffi.dart';

void main(List<String> args) {
  final target = args.isNotEmpty ? args.first : r'D:\模拟器\ryujinx\switchgame';

  final loaded = EdenFfi.instance.ensureLoaded();
  stdout.writeln('ensureLoaded=$loaded');
  if (!loaded) {
    stdout.writeln('cwd=${Directory.current.path}');
    stdout.writeln('exe=${Platform.resolvedExecutable}');
    return;
  }

  final items = EdenFfi.instance.scanDirectory(target);
  stdout.writeln('target=$target');
  stdout.writeln('items=${items.length}');
  stdout.writeln('lastError=${EdenFfi.instance.lastError()}');

  for (final item in items.take(5)) {
    stdout.writeln('  ${item.titleId}  ${item.kind.name}  ${item.name}');
  }
}
