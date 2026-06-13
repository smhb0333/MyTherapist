import 'package:shared_preferences/shared_preferences.dart';

class AppPrefs {
  AppPrefs._();
  static Future<SharedPreferences> get _p async => SharedPreferences.getInstance();

  // booleans
  static Future<bool> getBool(String key, {bool fallback = false}) async {
    final p = await _p; return p.getBool(key) ?? fallback;
  }
  static Future<void> setBool(String key, bool value) async {
    final p = await _p; await p.setBool(key, value);
  }

  // strings
  static Future<String> getString(String key, {String fallback = ''}) async {
    final p = await _p; return p.getString(key) ?? fallback;
  }
  static Future<void> setString(String key, String value) async {
    final p = await _p; await p.setString(key, value);
  }
}
