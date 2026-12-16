import 'dart:isolate';
import 'package:yinglong/services/library_store.dart';

Future<void> main(List<String> args) async {
  try {
    final meta = await Isolate.run(() => loadGameMetaSync(args[0]));
    print('iso=${meta == null ? 'null' : meta['title_id']}');
  } catch (e) {
    print('iso error: $e');
  }
}
