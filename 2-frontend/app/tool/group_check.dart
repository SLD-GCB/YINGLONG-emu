import 'dart:convert';
import 'dart:io';

import '../lib/models/game_entry.dart';

const _payload = '{"contents":['
    '{"title_id":"0100F2C0115B6000","name":"[UPD][v1.2.1]","path":"D:\\\\a\\\\upd-v1.2.1\\\\u121.nsp","kind":"update","version":393216},'
    '{"title_id":"0100F2C0115B6000","name":"[UPD][v1.4.2]","path":"D:\\\\a\\\\upd-v1.4.2\\\\u142.nsp","kind":"update","version":655360},'
    '{"title_id":"0100F2C0115B6000","name":"[0100F2C0115B6000][v0]","path":"D:\\\\a\\\\xci\\\\base.xci","kind":"base","version":0}'
    ']}';

void main() {
  final map = jsonDecode(_payload) as Map<String, dynamic>;
  final contents = <RawContent>[
    for (final item in map['contents'] as List<dynamic>)
      RawContent(
        titleId: item['title_id'] as String,
        name: item['name'] as String,
        path: item['path'] as String,
        kind: switch (item['kind'] as String) {
          'update' => ContentKind.update,
          'dlc' => ContentKind.dlc,
          _ => ContentKind.base,
        },
        version: (item['version'] as int) == 0 ? '' : 'v${item['version']}',
      ),
  ];

  final index = LibraryIndex();
  index.rebuild(contents);
  for (final game in index.games) {
    stdout.writeln('id=${game.titleId} name=${game.name} '
        'base=${game.basePath} update=${game.updatePath} '
        'updateVersion=${game.updateVersion} display=${game.displayVersion}');
  }
}
