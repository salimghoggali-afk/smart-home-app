import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n.dart';

/// Theme, text size and language, saved on this phone.
class DisplaySettings extends ChangeNotifier {
  DisplaySettings._();
  static final instance = DisplaySettings._();

  ThemeMode _mode = ThemeMode.light;
  double _textScale = 1.0;
  String? _language; // null: the phone's language

  ThemeMode get mode => _mode;

  /// The language chosen on this phone, or null to follow the phone.
  String? get languageChoice => _language;

  /// The language in use: the chosen one, or French when the phone is in
  /// French, else English.
  String get language {
    final l = _language ??
        PlatformDispatcher.instance.locale.languageCode;
    return AppLanguage.supported.contains(l) ? l : 'en';
  }
  double get textScale => _textScale;

  static const textScales = <String, double>{
    'Normal': 1.0,
    'Large': 1.15,
    'Extra large': 1.3,
  };

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      _mode = ThemeMode.values.firstWhere(
          (m) => m.name == p.getString('themeMode'),
          orElse: () => ThemeMode.light);
      _textScale = p.getDouble('textScale') ?? 1.0;
      _language = p.getString('language');
      AppLanguage.code = language;
      notifyListeners();
    } catch (_) {
      AppLanguage.code = language;
    }
  }

  /// [code] is 'en', 'fr', or null to follow the phone.
  Future<void> setLanguage(String? code) async {
    _language = code;
    AppLanguage.code = language;
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      code == null ? await p.remove('language') : await p.setString('language', code);
    } catch (_) {}
  }

  Future<void> setMode(ThemeMode m) async {
    _mode = m;
    notifyListeners();
    try {
      (await SharedPreferences.getInstance()).setString('themeMode', m.name);
    } catch (_) {}
  }

  Future<void> setTextScale(double s) async {
    _textScale = s;
    notifyListeners();
    try {
      (await SharedPreferences.getInstance()).setDouble('textScale', s);
    } catch (_) {}
  }
}
