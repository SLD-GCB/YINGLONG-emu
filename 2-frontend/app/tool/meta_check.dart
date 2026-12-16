import 'dart:io';
import 'package:yinglong/ffi/eden_ffi.dart';

void main(List<String> args) {
  final game = args[0];
  final out = args[1];
  final code = EdenFfi.instance.dumpMetaRaw(game, out);
  print('code=$code');
  final file = File(out);
  print('exists=${file.existsSync()}');
  if (file.existsSync()) {
    final text = file.readAsStringSync();
    print('len=${text.length} head=${text.substring(0, text.length < 80 ? text.length : 80)}');
  }
  final meta = EdenFfi.dumpMetaViaEngine(game);
  print('viaEngine=${meta == null ? 'null' : meta['title_id']}');
}
