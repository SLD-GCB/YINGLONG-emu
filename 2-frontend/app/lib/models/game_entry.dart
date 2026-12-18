/// Game entry model: groups base / update / DLC / mods by title id.
class GameEntry {
  GameEntry({
    required this.titleId,
    required this.name,
    required this.basePath,
    this.version = '',
    this.updatePath,
    this.updateVersion = '',
    this.updateRawVersion = 0,
    this.embeddedUpdateVersion = '',
    this.embeddedUpdateRawVersion = 0,
    this.embeddedDlcIds = const [],
    this.dlcPaths = const [],
    this.modPaths = const [],
    this.iconPath,
    this.developer = '',
    this.bundle = false,
  });

  final String titleId;
  String name;
  final String basePath;
  String version;

  String? updatePath;
  String updateVersion;
  int updateRawVersion;

  /// Update and DLC stored inside an integrated base container.
  final String embeddedUpdateVersion;
  final int embeddedUpdateRawVersion;
  final List<String> embeddedDlcIds;
  final List<String> dlcPaths;
  final List<String> modPaths;

  /// NACP cover image cached on disk.
  String? iconPath;
  final String developer;

  /// True when this entry is one program inside a multi-game container.
  final bool bundle;

  bool get hasExternalUpdate => updatePath != null;
  bool get hasEmbeddedUpdate => embeddedUpdateVersion.isNotEmpty;
  bool get hasUpdate => hasExternalUpdate || hasEmbeddedUpdate;
  bool get hasDlc => dlcPaths.isNotEmpty || embeddedDlcIds.isNotEmpty;
  bool get hasMods => modPaths.isNotEmpty;

  String get displayVersion {
    if (hasExternalUpdate &&
        updateVersion.isNotEmpty &&
        (!hasEmbeddedUpdate || updateRawVersion >= embeddedUpdateRawVersion)) {
      return updateVersion;
    }
    if (hasEmbeddedUpdate) return embeddedUpdateVersion;
    return version;
  }
}

/// Aggregated scan result.
class LibraryIndex {
  final List<GameEntry> games = [];

  void rebuild(Iterable<RawContent> entries) {
    final grouped = <String, List<RawContent>>{};
    for (final entry in entries) {
      grouped.putIfAbsent(entry.titleId, () => []).add(entry);
    }
    games
      ..clear()
      ..addAll(grouped.entries.map(_fold).whereType<GameEntry>());
    games.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  GameEntry? _fold(MapEntry<String, List<RawContent>> group) {
    final contents = group.value;
    RawContent? baseContent;
    RawContent? update;
    final dlcs = <RawContent>[];
    final mods = <RawContent>[];
    for (final content in contents) {
      switch (content.kind) {
        case ContentKind.base:
          baseContent = content;
        case ContentKind.update:
          if (update == null ||
              _versionKey(content.version) > _versionKey(update.version)) {
            update = content;
          }
        case ContentKind.dlc:
          dlcs.add(content);
        case ContentKind.mod:
          mods.add(content);
      }
    }
    final base = baseContent;
    if (base == null) return null;

    return GameEntry(
      titleId: group.key,
      name: _displayName(base),
      basePath: base.path,
      version: base.version,
      updatePath: update?.path,
      updateVersion: update == null
          ? ''
          : _preferDottedVersion(update.version, update.name),
      updateRawVersion: update == null ? 0 : _versionKey(update.version),
      embeddedUpdateVersion: base.embeddedUpdateVersion,
      embeddedUpdateRawVersion: base.embeddedUpdateRawVersion,
      embeddedDlcIds: base.embeddedDlcIds,
      dlcPaths: dlcs.map((d) => d.path).toList(),
      modPaths: mods.map((m) => m.path).toList(),
      iconPath: base.iconPath,
      bundle: base.bundle,
    );
  }

  static String _displayName(RawContent base) {
    final name = base.name.trim();
    final looksBracketed =
        name.isEmpty || name.startsWith('[') || name.startsWith('(');
    if (!looksBracketed) return name;

    final segments = base.path.split(RegExp(r'[\\/]'));
    for (var i = segments.length - 2; i >= 0 && i >= segments.length - 6; i--) {
      final segment = segments[i].trim();
      if (segment.isEmpty) continue;
      final lower = segment.toLowerCase();
      if (lower.startsWith('dlc-') ||
          lower.startsWith('upd-') ||
          lower == 'switchgame' ||
          RegExp(r'^[A-Za-z]:$').hasMatch(lower)) {
        continue;
      }
      return segment;
    }
    return 'Unknown ${base.titleId}';
  }

  /// Prefer a dotted version such as `1.4.2` from the file name over the
  /// numeric title version, so the library shows the version users recognise.
  static String _preferDottedVersion(String numeric, String name) {
    final match = RegExp(r'\[v(\d+(?:\.\d+){1,3})\]').firstMatch(name);
    if (match != null) return 'v${match.group(1)}';
    return numeric;
  }

  static int _versionKey(String version) {
    final digits = version.replaceAll(RegExp(r'[^0-9]'), '');
    return int.tryParse(digits) ?? 0;
  }
}

enum ContentKind { base, update, dlc, mod }

/// One parsed file from the scan pass.
class RawContent {
  RawContent({
    required this.titleId,
    required this.name,
    required this.path,
    required this.kind,
    this.version = '',
    this.embeddedUpdateVersion = '',
    this.embeddedUpdateRawVersion = 0,
    this.embeddedDlcIds = const [],
    this.iconPath,
    this.developer = '',
    this.bundle = false,
  });

  final String titleId;
  String name;
  final String path;
  final ContentKind kind;
  final String version;
  String embeddedUpdateVersion;
  int embeddedUpdateRawVersion;
  List<String> embeddedDlcIds;
  final String? iconPath;
  final String developer;
  final bool bundle;
}
