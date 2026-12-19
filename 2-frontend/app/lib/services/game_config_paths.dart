import 'dart:io';

/// Portable, per-title configuration layout:
///   `<config>/games/<titleId>/config.ini`
///   `<config>/games/<titleId>/enabled`
class GameConfigPaths {
  GameConfigPaths._();

  static const String gameConfigFileName = 'config.ini';
  static const String enabledFileName = 'enabled';
  static const String defaultTemplateFileName = 'sdl2-default.ini';

  static String configDir(String globalConfigPath) {
    if (globalConfigPath.isEmpty) return '';
    return File(globalConfigPath).parent.path;
  }

  static String gameDir(String globalConfigPath, String titleId) {
    final configDirPath = configDir(globalConfigPath);
    final normalized = titleId.trim().toUpperCase();
    if (configDirPath.isEmpty || normalized.isEmpty) return '';
    return '$configDirPath${Platform.pathSeparator}games'
        '${Platform.pathSeparator}$normalized';
  }

  static String gameConfigPath(String globalConfigPath, String titleId) {
    final dir = gameDir(globalConfigPath, titleId);
    if (dir.isEmpty) return '';
    return '$dir${Platform.pathSeparator}$gameConfigFileName';
  }

  static String enabledMarkerPath(String globalConfigPath, String titleId) {
    final dir = gameDir(globalConfigPath, titleId);
    if (dir.isEmpty) return '';
    return '$dir${Platform.pathSeparator}$enabledFileName';
  }

  static String defaultTemplatePath(String globalConfigPath) {
    final configDirPath = configDir(globalConfigPath);
    if (configDirPath.isEmpty) return '';
    return '$configDirPath${Platform.pathSeparator}$defaultTemplateFileName';
  }

  static bool isIndependentEnabled(String globalConfigPath, String titleId) {
    final config = gameConfigPath(globalConfigPath, titleId);
    final marker = enabledMarkerPath(globalConfigPath, titleId);
    return config.isNotEmpty &&
        marker.isNotEmpty &&
        File(marker).existsSync() &&
        File(config).existsSync();
  }

  static String launchConfigPath(String globalConfigPath, String? titleId) {
    if (globalConfigPath.isEmpty) return '';
    if (titleId != null &&
        titleId.isNotEmpty &&
        isIndependentEnabled(globalConfigPath, titleId)) {
      return gameConfigPath(globalConfigPath, titleId);
    }
    return globalConfigPath;
  }
}
