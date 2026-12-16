import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiaolong/ffi/ruzu_ffi.dart';
import 'package:jiaolong/models/game_entry.dart';

void main() {
  test('游戏库只保留有本体的条目，并把更新/DLC 合并进去', () {
    const dir = r'D:\模拟器\ryujinx\switchgame';
    if (!Directory(dir).existsSync()) return;
    if (!RuzuFfi.instance.ensureLoaded()) return;

    final contents = RuzuFfi.instance.scanDirectory(dir);
    expect(contents, isNotEmpty);

    final index = LibraryIndex();
    index.rebuild(contents);

    expect(index.games, isNotEmpty);
    // 每个条目都必须有本体路径（不能是只有补丁的孤立条目）
    for (final game in index.games) {
      expect(game.basePath, isNotEmpty);
      // 显示名不能是纯 [0100...] 标签
      expect(game.name.startsWith('['), isFalse,
          reason: '游戏名仍是括号标签：${game.name} (${game.basePath})');
    }
    // 目录里存在更新/DLC，应当有被合并的条目
    expect(index.games.where((g) => g.hasUpdate).length, greaterThan(0));
    expect(index.games.where((g) => g.hasDlc).length, greaterThan(0));
  });
}
