// lib/services/locale_controller.dart
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocaleController extends ChangeNotifier {
  LocaleController._();
  static final LocaleController instance = LocaleController._();

  static const _kLangKey = 'settings.language'; // ISO code
  Locale _locale = const Locale('en');
  Locale get locale => _locale;

  /// Call at startup to load saved code and set [_locale]
  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final code = p.getString(_kLangKey) ?? 'en';
    await set(code);
  }

  /// Update the app locale live and persist the ISO code.
  Future<void> set(String code) async {
    // Keep language-only locale (no country) for your ARB setup
    final supported = const {'en','ur','ar','es','fr','de'};
    final safeCode = supported.contains(code) ? code : 'en';

    _locale = Locale(safeCode);
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLangKey, safeCode);
    notifyListeners();
  }
}
