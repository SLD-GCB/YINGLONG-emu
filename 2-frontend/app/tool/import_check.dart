// 诊断脚本：验证密钥/固件导入。
// 用法：dart run tool/import_check.dart <密钥路径> [固件路径]
import 'dart:io';

import '../lib/ffi/eden_ffi.dart';

void main(List<String> args) {
  final loaded = EdenFfi.instance.ensureLoaded();
  stdout.writeln('ensureLoaded=$loaded');
  if (!loaded) return;

  if (args.isNotEmpty && args[0].isNotEmpty) {
    final count = EdenFfi.instance.importKeys(args[0]);
    stdout.writeln('importKeys=${count} error=${EdenFfi.instance.lastError()}');
  }

  if (args.length > 1 && args[1].isNotEmpty) {
    final count = EdenFfi.instance.importFirmware(args[1]);
    stdout.writeln('importFirmware=${count} error=${EdenFfi.instance.lastError()}');
  }
}
