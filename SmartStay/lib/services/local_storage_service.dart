import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_transport.dart' as transport;

/// Dịch vụ lưu trữ cục bộ bền vững đa nền tảng (SharedPreferences cho Mobile/Desktop + localStorage cho Web).
/// Thay thế hoàn toàn bộ nhớ tạm RAM bị mất khi F5 hoặc tắt mở lại ứng dụng.
class LocalStorageService {
  LocalStorageService._();

  static SharedPreferences? _prefs;
  static final Map<String, String> _mirror = <String, String>{};

  static Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      // Trong môi trường test chưa mock SharedPreferences, dùng _mirror + transport fallback
    }
  }

  static void resetForTest() {
    _prefs = null;
    _mirror.clear();
    transport.resetTransportMemoryForTest();
  }

  static String? getString(String key) {
    final fromPrefs = _prefs?.getString(key);
    if (fromPrefs != null) return fromPrefs;
    final fromMirror = _mirror[key];
    if (fromMirror != null) return fromMirror;
    return transport.readLocalStorage(key);
  }

  static Future<void> setString(String key, String value) async {
    _mirror[key] = value;
    transport.writeLocalStorage(key, value);
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs?.setString(key, value);
    } catch (_) {}
  }

  static void writeSync(String key, String value) {
    _mirror[key] = value;
    transport.writeLocalStorage(key, value);
    if (_prefs != null) {
      unawaited(_prefs!.setString(key, value));
    } else {
      unawaited(setString(key, value));
    }
  }

  static Future<void> remove(String key) async {
    _mirror.remove(key);
    transport.removeLocalStorage(key);
    try {
      _prefs ??= await SharedPreferences.getInstance();
      await _prefs?.remove(key);
    } catch (_) {}
  }
}
