import 'dart:convert';
import 'dart:io';

import '../ffi/eden_ffi.dart';
import '../models/game_entry.dart';
import 'app_paths.dart';

/// Owns the scanned game library, its on-disk caches and the metadata pass.
class LibraryStore {
  LibraryStore._();

  static final LibraryStore instance = LibraryStore._();

  final LibraryIndex index = LibraryIndex();
  final List<String> directories = [];
  final List<RawContent> contents = [];
  final Map<String, String> _titles = {};
  final Map<String, String> _versions = {};

  String? lastError;
  void Function()? onChanged;

  String get dataRoot => AppPaths.dataRoot;

  String get iconsDir {
    final dir = Directory(AppPaths.iconsDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir.path;
  }

  void loadDirectories() {
    try {
      final file = File(AppPaths.libraryFile);
      if (file.existsSync()) {
        final decoded = json.decode(file.readAsStringSync());
        if (decoded is Map<String, dynamic>) {
          for (final entry
              in decoded['directories'] as List<dynamic>? ?? const []) {
            if (entry is String && entry.isNotEmpty) {
              directories.add(entry);
            }
          }
        }
      }
    } catch (_) {}
    _loadTitleCache();
    _loadVersionCache();
  }

  void saveDirectories() {
    try {
      final file = File(AppPaths.libraryFile);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(json.encode({'directories': directories}));
    } catch (_) {}
  }

  void applyCaches() {
    for (final game in index.games) {
      final cached = _titles[game.titleId];
      if (cached != null &&
          cached.isNotEmpty &&
          !game.bundle &&
          !_metadataReady(game)) {
        game.name = cached;
      }
      final cachedVersion = _versions[game.titleId];
      if (cachedVersion != null && cachedVersion.isNotEmpty) {
        game.version = cachedVersion;
      }
      final icon = File(AppPaths.joinIn(iconsDir, '${game.titleId}.jpg'));
      if (icon.existsSync()) {
        game.iconPath = icon.path;
      }
    }
  }

  void rescan() {
    contents.clear();
    lastError = null;
    if (!EdenFfi.instance.ensureLoaded()) {
      lastError = '宿主未加载';
      index.rebuild(const []);
      return;
    }
    for (final dir in directories) {
      final scanned = EdenFfi.instance.scanDirectory(dir);
      if (scanned.isEmpty) {
        final error = EdenFfi.instance.lastError();
        if (error.isNotEmpty) {
          lastError = error;
        }
      }
      contents.addAll(_expandPrograms(scanned));
    }
    index.rebuild(contents);
    applyCaches();
  }

  int addDirectory(String path) {
    final dir = Directory(path);
    if (!dir.existsSync()) {
      lastError = 'directory not found: $path';
      return 0;
    }
    if (!directories.contains(path)) {
      directories.add(path);
      saveDirectories();
    }
    final scanned = EdenFfi.instance.scanDirectory(path);
    if (scanned.isEmpty) {
      final error = EdenFfi.instance.lastError();
      lastError = error.isNotEmpty ? error : 'no games found';
      return 0;
    }
    contents.addAll(_expandPrograms(scanned));
    index.rebuild(contents);
    applyCaches();
    return scanned.length;
  }

  /// A container can hold several programs; expose each as its own entry.
  List<RawContent> _expandPrograms(List<RawContent> scanned) {
    final result = <RawContent>[];
    for (final item in scanned) {
      if (item.kind != ContentKind.base) {
        result.add(item);
        continue;
      }
      final programs = EdenFfi.instance.scanPrograms(item.path);
      _logMeta(
        'programs ${item.name} count=${programs.length} '
        'titles=${programs.map((p) => p['title']).join('|')}',
      );
      final titles = <String>{
        for (final program in programs)
          (program['title'] as String? ?? '').trim(),
      }..remove('');
      // Only split when the container really exposes distinct games; bundles
      // whose programs share one NACP keep their original single entry.
      if (programs.length <= 1 || titles.length <= 1) {
        if (programs.isNotEmpty) {
          final program = programs.firstWhere(
            (p) =>
                ((p['title_id'] as String?) ?? '').toUpperCase() ==
                item.titleId.toUpperCase(),
            orElse: () => programs.first,
          );
          _applyEmbedded(item, program);
        }
        result.add(item);
        continue;
      }
      for (final program in programs) {
        final title = (program['title'] as String? ?? '').trim();
        final index = program['index'] as int? ?? 0;
        final titleId = program['title_id'] as String? ?? item.titleId;
        final rawVersion = (program['version'] as String? ?? '').trim();
        final version = rawVersion.isEmpty
            ? item.version
            : (rawVersion.startsWith('v') ? rawVersion : 'v$rawVersion');
        String? iconPath;
        final iconText = program['icon'] as String? ?? '';
        if (iconText.isNotEmpty) {
          try {
            final file = File(AppPaths.joinIn(iconsDir, '$titleId.jpg'));
            file.writeAsBytesSync(base64Decode(iconText));
            iconPath = file.path;
          } catch (_) {}
        }
        final content = RawContent(
          titleId: titleId,
          name: title.isNotEmpty ? title : '${item.name} (#${index + 1})',
          path: item.path,
          kind: ContentKind.base,
          version: version,
          iconPath: iconPath,
          bundle: true,
        );
        _applyEmbedded(content, program);
        result.add(content);
      }
    }
    return result;
  }

  static String _embeddedUpdateDisplay(
    Map<String, dynamic> program,
    String baseName,
  ) {
    final raw = (program['embedded_update_version'] as String? ?? '').trim();
    if (raw.isNotEmpty) {
      final lower = raw.toLowerCase();
      return lower.startsWith('v') ? raw : 'v$raw';
    }
    final match = RegExp(r'\[v(\d+(?:\.\d+){1,3})\]').firstMatch(baseName);
    return match == null ? '' : 'v${match.group(1)}';
  }

  static int _embeddedUpdateRaw(Map<String, dynamic> program) {
    final value = program['embedded_update_raw_version'];
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static List<String> _embeddedDlcIds(Map<String, dynamic> program) {
    final value = program['embedded_dlc_ids'];
    if (value is! List) return const [];
    return value
        .map((item) => item.toString())
        .where((id) => id.isNotEmpty)
        .toList();
  }

  static void _applyEmbedded(RawContent content, Map<String, dynamic> program) {
    content.embeddedUpdateVersion = _embeddedUpdateDisplay(
      program,
      content.name,
    );
    content.embeddedUpdateRawVersion = _embeddedUpdateRaw(program);
    content.embeddedDlcIds = _embeddedDlcIds(program);
  }

  /// Detects LayeredFS patches next to each game and installs them.
  int installMods() {
    if (!EdenFfi.instance.ensureLoaded()) return 0;
    var installed = 0;
    for (final game in index.games) {
      if (game.bundle) continue;
      for (final dir in _modCandidates(game)) {
        if (EdenFfi.instance.installMod(game.titleId, dir) > 0) {
          installed++;
        }
      }
    }
    return installed;
  }

  Iterable<String> _modCandidates(GameEntry game) sync* {
    final base = Directory(File(game.basePath).parent.path);
    final roots = <Directory>[base];
    var up = base.parent;
    for (var level = 0; level < 2; level++) {
      roots.add(up);
      up = up.parent;
    }
    final seen = <String>{};
    for (final root in roots) {
      if (!root.existsSync()) continue;
      if (!seen.add(root.path.toLowerCase())) continue;
      try {
        for (final entity in root.listSync(followLinks: false)) {
          if (entity is! Directory) continue;
          final name = entity.path.split(RegExp(r'[\\/]')).last.toLowerCase();
          if (!(name.contains('mod') ||
              name.contains('汉化') ||
              name.contains('补丁') ||
              name.contains('patch') ||
              name.contains('金手指') ||
              name.contains('cheat'))) {
            continue;
          }
          if (_looksLikeMod(entity)) {
            yield entity.path;
          }
        }
      } catch (_) {}
    }
  }

  bool _looksLikeMod(Directory dir) {
    try {
      for (final entity in dir.listSync()) {
        if (entity is! Directory) continue;
        final name = entity.path.split(RegExp(r'[\\/]')).last.toLowerCase();
        if (name == 'romfs' || name == 'exefs' || name == 'cheats') return true;
        // Atmosphere cheat packs nest <title id>/cheats below the pack folder.
        if (RegExp(r'^[0-9a-f]{16}$').hasMatch(name) &&
            Directory('${entity.path}\\cheats').existsSync()) {
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  Future<void> hydrateMetadata({
    bool force = false,
    void Function(int done, int total)? onProgress,
  }) async {
    final games = index.games;
    var done = 0;
    for (final game in games) {
      done++;
      onProgress?.call(done, games.length);
      // Bundle programs keep the per-program NACP title from the scan.
      if (game.bundle) continue;
      final needsMeta =
          force ||
          !_metadataReady(game) ||
          !_versions.containsKey(game.titleId);
      if (!needsMeta) continue;
      final path = game.basePath;
      Map<String, dynamic>? meta;
      try {
        meta = EdenFfi.instance.gameMetaRaw(path);
      } catch (_) {
        meta = null;
      }
      if (meta == null) continue;

      final title = unescapeHtml((meta['title'] as String? ?? '').trim());
      if (title.isNotEmpty) {
        game.name = title;
        _titles[game.titleId] = title;
        _saveTitleCache();
      }

      final version = (meta['version'] as String? ?? '').trim();
      if (version.isNotEmpty) {
        final display = version.startsWith('v') ? version : 'v$version';
        game.version = display;
        _versions[game.titleId] = display;
        _saveVersionCache();
      }

      final iconText = meta['icon'] as String? ?? '';
      if (iconText.isNotEmpty) {
        try {
          final bytes = base64Decode(iconText);
          final iconFile = File(
            AppPaths.joinIn(iconsDir, '${game.titleId}.jpg'),
          );
          iconFile.writeAsBytesSync(bytes);
          game.iconPath = iconFile.path;
        } catch (_) {}
      }
      onChanged?.call();
    }
    onChanged?.call();
  }

  bool _metadataReady(GameEntry game) {
    final name = game.name.trim();
    final hasTitle =
        name.isNotEmpty && !name.contains('&#') && !name.contains('&amp;');
    final iconPath = game.iconPath;
    final hasIcon =
        iconPath != null && iconPath.isNotEmpty && File(iconPath).existsSync();
    return hasTitle && hasIcon;
  }

  void _loadTitleCache() {
    try {
      final file = File(AppPaths.titlesFile);
      if (!file.existsSync()) return;
      final decoded = json.decode(file.readAsStringSync());
      if (decoded is Map<String, dynamic>) {
        for (final entry in decoded.entries) {
          if (entry.value is String) {
            _titles[entry.key] = entry.value as String;
          }
        }
      }
    } catch (_) {}
  }

  void _loadVersionCache() {
    try {
      final file = File('$dataRoot\\versions.json');
      if (!file.existsSync()) return;
      final decoded = json.decode(file.readAsStringSync());
      if (decoded is Map<String, dynamic>) {
        for (final entry in decoded.entries) {
          if (entry.value is String)
            _versions[entry.key] = entry.value as String;
        }
      }
    } catch (_) {}
  }

  void _saveVersionCache() {
    try {
      final file = File('$dataRoot\\versions.json');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(json.encode(_versions));
    } catch (_) {}
  }

  void _saveTitleCache() {
    try {
      final file = File(AppPaths.titlesFile);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(json.encode(_titles));
    } catch (_) {}
  }

  static String unescapeHtml(String value) {
    return value
        .replaceAll('&#39;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&quot;', '"')
        .replaceAll('&#34;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }
}

void _logMeta(String message) {
  try {
    final stamp = DateTime.now().toIso8601String();
    File('${AppPaths.dataRoot}\\meta.log').writeAsStringSync(
      '$stamp $message\n',
      mode: FileMode.append,
      flush: true,
    );
  } catch (_) {}
}
