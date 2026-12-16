import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/user_profile.dart';
import 'app_paths.dart';

/// Local user profiles, persisted as JSON next to the rest of the frontend data.
class ProfileStore extends ChangeNotifier {
  ProfileStore._();

  static final ProfileStore instance = ProfileStore._();

  final List<UserProfile> profiles = [];
  String? selectedId;
  bool _loaded = false;

  File get _file => File('${AppPaths.dataRoot}\\users.json');

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      if (_file.existsSync()) {
        final raw = jsonDecode(_file.readAsStringSync());
        if (raw is Map<String, dynamic>) {
          final list = raw['profiles'];
          if (list is List) {
            profiles
              ..clear()
              ..addAll(list
                  .whereType<Map<String, dynamic>>()
                  .map(UserProfile.fromJson)
                  .where((profile) => profile.id.isNotEmpty));
          }
          selectedId = raw['selected'] as String?;
        }
      }
    } catch (_) {}
    if (profiles.isEmpty) {
      profiles.add(UserProfile(
        id: _newId(),
        name: '玩家1',
        color: 0,
        lastUsed: DateTime.now().millisecondsSinceEpoch,
      ));
      selectedId = profiles.first.id;
      await save();
    }
    selectedId ??= profiles.first.id;
    notifyListeners();
  }

  Future<void> save() async {
    try {
      _file.parent.createSync(recursive: true);
      _file.writeAsStringSync(jsonEncode({
        'selected': selectedId,
        'profiles': profiles.map((profile) => profile.toJson()).toList(),
      }));
    } catch (_) {}
  }

  UserProfile? get selected {
    if (profiles.isEmpty) return null;
    for (final profile in profiles) {
      if (profile.id == selectedId) return profile;
    }
    return profiles.first;
  }

  Future<void> select(String id) async {
    selectedId = id;
    await save();
    notifyListeners();
  }

  Future<UserProfile> create(String name, int color) async {
    final profile = UserProfile(
      id: _newId(),
      name: name.trim().isEmpty ? '玩家${profiles.length + 1}' : name.trim(),
      color: color,
      lastUsed: DateTime.now().millisecondsSinceEpoch,
    );
    profiles.add(profile);
    selectedId = profile.id;
    await save();
    notifyListeners();
    return profile;
  }

  Future<void> rename(String id, String name) async {
    final index = profiles.indexWhere((profile) => profile.id == id);
    if (index < 0) return;
    profiles[index] = profiles[index].copyWith(name: name.trim());
    await save();
    notifyListeners();
  }

  Future<void> remove(String id) async {
    if (profiles.length <= 1) return;
    profiles.removeWhere((profile) => profile.id == id);
    if (selectedId == id) selectedId = profiles.first.id;
    await save();
    notifyListeners();
  }

  Future<void> markUsed(String id) async {
    final index = profiles.indexWhere((profile) => profile.id == id);
    if (index < 0) return;
    profiles[index] = profiles[index].copyWith(
      lastUsed: DateTime.now().millisecondsSinceEpoch,
    );
    await save();
    notifyListeners();
  }

  String _newId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    final salt = profiles.length + 1;
    final hex = (now ^ (salt * 0x9E3779B9)).toRadixString(16).padLeft(16, '0');
    return '${hex.substring(0, 8)}-${hex.substring(8)}-4${hex.substring(4, 7)}-a${hex.substring(7, 10)}-${hex.padRight(12, '0').substring(0, 12)}';
  }
}
