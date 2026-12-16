import 'dart:convert';
import 'dart:io';

import '../ffi/eden_ffi.dart';
import 'app_paths.dart';

/// One selectable cheat block as shown by the game library.
class CheatEntry {
  const CheatEntry({
    required this.name,
    required this.file,
    required this.index,
  });

  final String name;
  final String file;
  final int index;

  String get key => '$file|$index';
}

/// Keeps the pre-launch cheat selection for a title. The selection is applied
/// by the engine while it loads the game; there is no runtime switching.
class CheatStore {
  CheatStore._();

  static File _stateFile(String titleId) => File(
        '${AppPaths.dataRoot}${AppPaths.separator}cheat_state_$titleId.json',
      );

  static Set<String> loadEnabled(String titleId) {
    try {
      final file = _stateFile(titleId);
      if (!file.existsSync()) return <String>{};
      final raw = jsonDecode(file.readAsStringSync());
      final list = raw is Map
          ? (raw['enabled'] as List<dynamic>? ?? const [])
          : (raw as List<dynamic>);
      return list.map((item) => item.toString()).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  static void saveEnabled(String titleId, Set<String> enabled) {
    try {
      AppPaths.ensureDataRoot();
      _stateFile(titleId)
          .writeAsStringSync(jsonEncode({'enabled': enabled.toList()}));
    } catch (_) {}
  }

  static List<CheatEntry> entriesForMod(Map<String, dynamic> mod) {
    if (mod['cheats'] != true) return const [];
    final dir = mod['cheat_dir'] as String? ?? '';
    final files = (mod['cheat_files'] as List<dynamic>? ?? const [])
        .map((item) => item.toString())
        .toList();
    final result = <CheatEntry>[];
    for (final file in files) {
      final source = File('$dir\\$file');
      final backup = File('$dir\\$file.orig');
      final target = backup.existsSync() ? backup : source;
      if (!target.existsSync()) continue;
      List<String> lines;
      try {
        lines = target.readAsLinesSync();
      } catch (_) {
        continue;
      }
      final name = file.endsWith('.txt')
          ? file.substring(0, file.length - 4)
          : file;
      var index = 0;
      for (final raw in lines) {
        final text = raw.trim();
        if (text.length > 2 && text.startsWith('[') && text.endsWith(']')) {
          result.add(CheatEntry(
            name: text.substring(1, text.length - 1),
            file: name,
            index: index++,
          ));
        }
      }
    }
    return result;
  }

  static List<CheatEntry> allEntries(String titleId) {
    final result = <CheatEntry>[];
    try {
      for (final mod in EdenFfi.instance.listMods(titleId)) {
        result.addAll(entriesForMod(mod));
      }
    } catch (_) {}
    return result;
  }

  static List<CheatEntry> enabledEntries(String titleId) {
    final enabled = loadEnabled(titleId);
    return allEntries(titleId)
        .where((entry) => enabled.contains(entry.key))
        .toList();
  }

  /// Writes the enabled entries for the engine to apply while loading.
  static bool writeSelection(String titleId) {
    final enabled = loadEnabled(titleId);
    final names = <String>[];
    for (final entry in allEntries(titleId)) {
      if (enabled.contains(entry.key)) {
        names.add(entry.name);
      }
    }
    final content = names.isEmpty ? '' : '${names.join('\n')}\n';
    return EdenFfi.instance.writeCheatState(titleId, content) == 0;
  }

  static bool prepareForLaunch(String titleId) {
    // Older builds edited the cheat files directly. Restore their originals so
    // the engine always sees every block and selects entries by name itself.
    EdenFfi.instance.applyCheats(titleId, '');
    return writeSelection(titleId);
  }

  static void setEnabled(String titleId, String key, bool enabled) {
    final state = loadEnabled(titleId);
    if (enabled) {
      state.add(key);
    } else {
      state.remove(key);
    }
    saveEnabled(titleId, state);
    writeSelection(titleId);
  }
}
