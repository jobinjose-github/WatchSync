import 'package:flutter/foundation.dart';

class WearBleLogger {
  const WearBleLogger._();

  static const String prefix = 'WatchSync [WEAR]';
  static bool get enabled => !kReleaseMode;

  static void log(
    String stage,
    String message, {
    required int sessionId,
  }) {
    if (!enabled) return;
    final timestamp = DateTime.now().toIso8601String();
    debugPrint('$prefix [ts=$timestamp] [sid=$sessionId] [$stage] $message');
  }

  static String hexPreview(List<int> bytes, {int maxBytes = 32}) {
    final preview = bytes.take(maxBytes).map(
      (byte) => byte.toRadixString(16).padLeft(2, '0'),
    );
    final suffix = bytes.length > maxBytes ? ' ...' : '';
    return preview.join(' ') + suffix;
  }

  static String formatTime(DateTime? value) {
    if (value == null) return 'never';
    final local = value.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }
}