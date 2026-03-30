import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../bluetooth/domain/phone_notification.dart';

class WatchLocalNotificationService {
  WatchLocalNotificationService._();
  static final WatchLocalNotificationService instance =
      WatchLocalNotificationService._();

  static const String _channelId = 'watch_sync_notifications';
  static const String _channelName = 'WatchSync Notifications';
  static const String _channelDescription =
      'Mirrored notifications from the paired iPhone';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  int _nextNotificationId = 1;

  Future<void> initialize() async {
    if (_initialized) return;

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);

    await _plugin.initialize(initSettings);

    final androidPlugin =
        _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: _channelDescription,
        importance: Importance.high,
      ),
    );
    await androidPlugin?.requestNotificationsPermission();

    _initialized = true;
  }

  Future<void> showMirroredNotification(PhoneNotification item) async {
    if (!_initialized) {
      await initialize();
    }

    final shadeTitle = item.displayTitle;
    final shadeBody = item.displayBody;

    // Keep preview concise (title + system time + body). App name is attached
    // as expanded metadata to avoid taking over collapsed preview space.
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.max,
        priority: Priority.high,
        category: AndroidNotificationCategory.message,
        showWhen: true,
        subText: item.appName,
        styleInformation: BigTextStyleInformation(shadeBody),
      ),
    );

    await _plugin.show(
      _nextNotificationId++,
      shadeTitle,
      shadeBody,
      details,
    );
  }
}