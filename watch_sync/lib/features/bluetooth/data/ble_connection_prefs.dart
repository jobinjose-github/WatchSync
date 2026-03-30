import 'package:shared_preferences/shared_preferences.dart';

class BleConnectionPrefs {
  const BleConnectionPrefs._();

  static const String _kDesiredConnected = 'ble.desired_connected';
  static const String _kPreferredRemoteId = 'ble.preferred_remote_id';
  static const String _kPreferredDeviceName = 'ble.preferred_device_name';

  static Future<bool> desiredConnected() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kDesiredConnected) ?? false;
  }

  static Future<void> setDesiredConnected(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kDesiredConnected, value);
  }

  static Future<String?> preferredRemoteId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kPreferredRemoteId);
  }

  static Future<void> setPreferredRemoteId(String remoteId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPreferredRemoteId, remoteId);
  }

  static Future<String?> preferredDeviceName() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kPreferredDeviceName);
  }

  static Future<void> setPreferredDeviceName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPreferredDeviceName, name);
  }

  static Future<void> clearPreferredDevice() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kPreferredRemoteId);
    await prefs.remove(_kPreferredDeviceName);
    await prefs.setBool(_kDesiredConnected, false);
  }
}