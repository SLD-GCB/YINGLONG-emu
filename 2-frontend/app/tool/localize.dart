import 'dart:io';

/// One-off translation pass for the UI strings that are still English.
void main() {
  const map = <String, String>{
    "'Games'": "'游戏库'",
    "'Search by name or title id'": "'搜索游戏名或 Title ID'",
    "'Add game directory'": "'添加游戏目录'",
    "'Import keys'": "'导入密钥'",
    "'Import firmware'": "'导入固件'",
    "'Import keys (file or folder)'": "'导入密钥（文件或文件夹）'",
    "'Import firmware directory'": "'选择固件目录'",
    "'Refresh library'": "'刷新游戏库'",
    "'Switch to list'": "'切换为列表'",
    "'Switch to grid'": "'切换为网格'",
    "'Library is empty'": "'游戏库为空'",
    "'Play'": "'启动'",
    "'Preset'": "'预设'",
    "'Performance'": "'性能'",
    "'Balanced'": "'均衡'",
    "'Quality'": "'画质'",
    "'Advanced'": "'高级'",
    "'Back'": "'返回'",
    "'Scan failed'": "'扫描失败'",
    "'eden_ffi not loaded, cannot import'": "'宿主未加载，无法导入'",
    "'eden_host not loaded'": "'宿主未加载'",
    "'No games found in that directory'": "'该目录下没有找到游戏'",
    "'Added \$count entries'": "'已添加 \$count 个条目'",
    "'Imported \$result files'": "'已导入 \$result 个文件'",
    "'Scanned \$count games, reading metadata...'": "'已扫描 \$count 个游戏，正在读取元数据…'",
    "'Unknown '": "'未知游戏 '",
    "'Gamepad'": "'手柄'",
  };

  final root = Directory('lib');
  var changed = 0;
  for (final entity in root.listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    var text = entity.readAsStringSync();
    var local = 0;
    map.forEach((from, to) {
      if (text.contains(from)) {
        text = text.replaceAll(from, to);
        local++;
      }
    });
    if (local > 0) {
      entity.writeAsStringSync(text);
      changed += local;
      stdout.writeln('${entity.path}: $local');
    }
  }
  stdout.writeln('replacements: $changed');
}
