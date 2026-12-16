import 'dart:convert';

import 'package:flutter/services.dart';

/// 多语言：直接复用 ruzu 的 i18n catalogs（assets/i18n/*.json）。
///
/// catalogs.json 结构：{locale: {source: translation}}。
class AppI18n {
  AppI18n._();

  static final AppI18n instance = AppI18n._();

  Map<String, Map<String, String>> _catalogs = {};
  String _locale = 'zh-CN';
  bool _loaded = false;

  static const _supportedLocales = <String>[
    'en-US',
    'zh-CN',
    'zh-TW',
    'ja-JP',
    'ko-KR',
    'fr-FR',
    'de-DE',
    'es-ES',
    'it-IT',
    'pt-BR',
    'ru-RU',
  ];

  List<String> get supportedLocales => _supportedLocales;
  String get locale => _locale;

  Future<void> load() async {
    if (_loaded) return;
    try {
      final raw = await rootBundle.loadString('assets/i18n/catalogs.json');
      final decoded = json.decode(raw) as Map<String, dynamic>;
      _catalogs = decoded.map(
        (key, value) => MapEntry(
          key,
          (value as Map<String, dynamic>).map(
            (source, translation) => MapEntry(source, translation as String),
          ),
        ),
      );
    } catch (_) {
      _catalogs = {};
    }
    _loaded = true;
  }

  void setLocale(String locale) {
    _locale = locale;
  }

  /// 翻译：找不到时回落原文。
  String tr(String source) {
    final catalog = _catalogs[_locale];
    if (catalog == null) return source;
    return catalog[source] ?? source;
  }
}
