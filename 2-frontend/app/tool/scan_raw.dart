// 诊断脚本：绕过 EdenFfi，直接看宿主返回的原始字节，定位解析失败原因。
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _ScanNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _ScanDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _FreeDart = void Function(Pointer<Utf8>);
typedef _ErrorNative = Pointer<Utf8> Function();
typedef _ErrorDart = Pointer<Utf8> Function();

void main(List<String> args) {
  final target = args.isNotEmpty ? args.first : r'D:\模拟器\ryujinx\switchgame';
  final library = DynamicLibrary.open('eden_host.dll');
  final scan = library.lookupFunction<_ScanNative, _ScanDart>('eden_scan_dir');
  final free = library.lookupFunction<_FreeNative, _FreeDart>('eden_free_string');
  final lastError = library.lookupFunction<_ErrorNative, _ErrorDart>('eden_last_error');

  final pointer = scan(target.toNativeUtf8());
  if (pointer.address == 0) {
    final error = lastError();
    stdout.writeln('null; error=${error.address == 0 ? "" : error.toDartString()}');
    return;
  }

  final bytes = <int>[];
  var index = 0;
  while (true) {
    final byte = pointer.cast<Uint8>()[index];
    if (byte == 0) break;
    bytes.add(byte);
    index++;
  }
  free(pointer);

  stdout.writeln('bytes=${bytes.length}');

  String? text;
  try {
    text = utf8.decode(bytes);
    stdout.writeln('utf8 ok, chars=${text.length}');
  } on FormatException catch (error) {
    stdout.writeln('utf8 FAILED: ${error.message} at ${error.offset}');
    final start = (error.offset ?? 0) - 40;
    final slice = bytes.sublist(start < 0 ? 0 : start, (start + 120).clamp(0, bytes.length));
    stdout.writeln('context bytes: ${slice.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}');
    return;
  }

  try {
    final decoded = json.decode(text) as Map<String, dynamic>;
    stdout.writeln('json ok, contents=${(decoded['contents'] as List).length}');
  } on FormatException catch (error) {
    stdout.writeln('json FAILED: ${error.message} at ${error.offset}');
    final offset = error.offset ?? 0;
    final start = offset - 80 < 0 ? 0 : offset - 80;
    stdout.writeln('context: ${text.substring(start, (offset + 80).clamp(0, text.length))}');
  }
}
