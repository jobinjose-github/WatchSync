import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../bluetooth/domain/phone_notification.dart';

class AppNameOverrideStore {
  AppNameOverrideStore._();
  static final AppNameOverrideStore instance = AppNameOverrideStore._();

  static const String _prefsKey = 'watch.app_name_overrides.v1';

  Future<Map<String, String>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return {};

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};

      final out = <String, String>{};
      decoded.forEach((key, value) {
        final normalizedKey = PhoneNotification.normalizeBundleId(
          key.toString(),
        ).toLowerCase();
        final label = value.toString().trim();
        if (normalizedKey.isNotEmpty && label.isNotEmpty) {
          out[normalizedKey] = label;
        }
      });
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<void> save(Map<String, String> overrides) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(overrides));
  }
}
