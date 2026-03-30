import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum NotificationAuthStatus {
  notDetermined,
  denied,
  authorized,
  provisional,
  ephemeral,
  unknown,
}

/// Represents a notification received from iOS UserNotifyCenter.
class NotificationInfo {
  final String title;
  final String? subtitle;
  final String body;
  final String? bundleId;
  final String appName;
  final DateTime timestamp;

  NotificationInfo({
    required this.title,
    this.subtitle,
    required this.body,
    this.bundleId,
    this.appName = '',
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  /// Convert to JSON for transmission over BLE.
  Map<String, dynamic> toJson() => {
        'title': title,
        if (subtitle != null) 'subtitle': subtitle,
        'body': body,
        if (bundleId != null) 'bundleId': bundleId,
        'appName': appName,
        'timestamp': timestamp.toIso8601String(),
      };

  @override
  String toString() =>
      'NotificationInfo(title: $title, body: $body, bundleId: $bundleId, appName: $appName)';
}

/// Singleton service that listens to iOS notifications via method channel
/// and exposes them as a stream for the BLE peripheral to mirror to the watch.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const _channel = MethodChannel('com.watchsync.notifications');

  final StreamController<NotificationInfo> _notificationController =
      StreamController<NotificationInfo>.broadcast();

  bool _initialized = false;
  bool _permissionRequested = false;
  NotificationAuthStatus _authStatus = NotificationAuthStatus.unknown;

  NotificationAuthStatus get authStatus => _authStatus;
  bool get isAuthorized =>
      _authStatus == NotificationAuthStatus.authorized ||
      _authStatus == NotificationAuthStatus.provisional ||
      _authStatus == NotificationAuthStatus.ephemeral;
  bool get permissionRequested => _permissionRequested;

  /// Stream of notifications received from iOS.
  Stream<NotificationInfo> get onNotificationReceived =>
      _notificationController.stream;

  /// Called once on app startup to set up the method channel listener.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler(_handleMethodCall);

    await refreshAuthorizationStatus();
  }

  Future<bool> requestPermission() async {
    try {
      _permissionRequested = true;
      final granted = await _channel.invokeMethod<bool>('requestPermission');
      await refreshAuthorizationStatus();
      if (granted ?? false) {
        debugPrint('NotificationService: User granted notification permission');
      }
      return granted ?? false;
    } catch (e) {
      debugPrint('NotificationService: Failed to request permission: $e');
      return false;
    }
  }

  Future<void> refreshAuthorizationStatus() async {
    try {
      final status =
          await _channel.invokeMethod<String>('getNotificationAuthStatus');
      _authStatus = _parseAuthStatus(status);
      debugPrint('NotificationService: authStatus=$_authStatus');
    } catch (e) {
      debugPrint('NotificationService: Failed to read auth status: $e');
      _authStatus = NotificationAuthStatus.unknown;
    }
  }

  /// Invoked by the native iOS code when a notification is delivered.
  Future<void> _handleMethodCall(MethodCall call) async {
    if (call.method == 'onNotificationReceived') {
      try {
        final data = Map<String, dynamic>.from(call.arguments ?? {});
        final notification = NotificationInfo(
          title: data['title'] ?? 'Notification',
          subtitle: data['subtitle'],
          body: data['body'] ?? '',
          bundleId: data['bundleId'],
          appName: (data['appName'] ?? '').toString(),
          timestamp: data['timestamp'] != null
              ? DateTime.parse(data['timestamp'] as String)
              : DateTime.now(),
        );
        _notificationController.add(notification);
        debugPrint('NotificationService: Received notification: $notification');
      } catch (e) {
        debugPrint('NotificationService: Error parsing notification: $e');
      }
    }
  }

  void dispose() {
    _notificationController.close();
  }

  NotificationAuthStatus _parseAuthStatus(String? raw) {
    switch (raw) {
      case 'notDetermined':
        return NotificationAuthStatus.notDetermined;
      case 'denied':
        return NotificationAuthStatus.denied;
      case 'authorized':
        return NotificationAuthStatus.authorized;
      case 'provisional':
        return NotificationAuthStatus.provisional;
      case 'ephemeral':
        return NotificationAuthStatus.ephemeral;
      default:
        return NotificationAuthStatus.unknown;
    }
  }
}
