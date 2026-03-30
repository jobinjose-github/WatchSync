import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class KeepAliveService {
  KeepAliveService._();
  static final KeepAliveService instance = KeepAliveService._();

  static const MethodChannel _channel =
      MethodChannel('com.jobin.watch_sync/keep_alive');
  static const String _enabledKey = 'watch.keep_alive.enabled';

  bool _enabled = false;
  bool get enabled => _enabled;

  Future<bool> getEnabledFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getBool(_enabledKey) ?? false;
    _enabled = value;
    return value;
  }

  Future<void> initializeFromPrefs() async {
    _enabled = await getEnabledFromPrefs();
    if (_enabled) {
      try {
        await start();
      } on PlatformException {
        _enabled = false;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_enabledKey, false);
      }
    }
  }

  Future<void> setEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();

    if (value) {
      try {
        await start();
        _enabled = true;
        await prefs.setBool(_enabledKey, true);
      } on PlatformException {
        _enabled = false;
        await prefs.setBool(_enabledKey, false);
      }
      return;
    }

    _enabled = false;
    await prefs.setBool(_enabledKey, false);
    await stop();
  }

  Future<void> start() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    await _channel.invokeMethod<void>('startKeepAlive');
  }

  Future<void> stop() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    await _channel.invokeMethod<void>('stopKeepAlive');
  }

  Future<bool> isRunning() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    final result = await _channel.invokeMethod<bool>('isKeepAliveRunning');
    return result ?? false;
  }
}