import 'dart:io';

/// 前端自己的应用数据目录：始终在发行目录的 `yinglong\frontend` 下。
///
/// 启动器会设置 `YINGLONG_DATA_DIR`；开发时直接跑 `yinglong.exe` 则按 exe
/// 同级的 `yinglong\frontend` 落盘，不写用户目录。
class AppPaths {
  AppPaths._();

  static String get dataRoot {
    final override = Platform.environment['YINGLONG_DATA_DIR'];
    if (override != null && override.isNotEmpty) {
      return override;
    }
    final separator = Platform.isWindows ? r'\' : '/';
    return [_exeDir(), 'yinglong', 'frontend'].join(separator);
  }

  static String get separator => Platform.isWindows ? '\\' : '/';

  static String join(String name) => '$dataRoot$separator$name';

  static String joinIn(String directory, String name) => '$directory$separator$name';

  static String get libraryFile => join('library.json');

  static String get titlesFile => join('titles.json');

  static String get iconsDir => join('icons');

  static void ensureDataRoot() {
    final directory = Directory(dataRoot);
    if (!directory.existsSync()) directory.createSync(recursive: true);
  }

  static String _exeDir() {
    final path = Platform.resolvedExecutable;
    final index = path.lastIndexOf(RegExp(r'[\\/]'));
    return index <= 0 ? path : path.substring(0, index);
  }
}
