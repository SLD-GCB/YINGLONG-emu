import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiaolong/services/config_store.dart';

void main() {
  test('解析 ini 分组与键值并写回', () {
    final dir = Directory.systemTemp.createTempSync('jiaolong_cfg');
    final file = File('${dir.path}\\sdl2-config.ini');
    file.writeAsStringSync('''
[Audio]
volume=100
audio_muted=false
audio_muted\\default=true

[Renderer]
resolution_setup=1
backend=1
''');

    final store = ConfigStore.instance;
    store.overridePath = file.path;
    store.load();

    expect(store.error, isNull);
    expect(store.sections.length, 2);
    expect(store.sections.first.name, 'Audio');
    // `\default` 标记键不展示
    expect(store.sections.first.items.map((e) => e.key), containsAll(['volume', 'audio_muted']));

    final muted = store.sections.first.items.firstWhere((e) => e.key == 'audio_muted');
    expect(muted.isBool, isTrue);
    muted.value = 'true';
    expect(store.save(), isTrue);

    expect(file.readAsStringSync(), contains('audio_muted=true'));
    dir.deleteSync(recursive: true);
    store.overridePath = null;
  });
}
