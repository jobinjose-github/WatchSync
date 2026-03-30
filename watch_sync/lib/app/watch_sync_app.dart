import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme/watch_theme.dart';
import '../features/bluetooth/data/ble_repository.dart';
import '../features/bluetooth/domain/phone_notification.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/notifications/data/watch_local_notification_service.dart';
import '../features/system/data/keep_alive_service.dart';

class WatchSyncApp extends StatefulWidget {
  const WatchSyncApp({super.key});

  @override
  State<WatchSyncApp> createState() => _WatchSyncAppState();
}

class _WatchSyncAppState extends State<WatchSyncApp>
    with WidgetsBindingObserver {
  final _ble = BleRepository.instance;
  StreamSubscription<PhoneNotification>? _mirrorSub;
  bool _showHome = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startBootstrap();

    // Keep mirrored notifications active throughout app lifecycle.
    _mirrorSub = _ble.notifications.listen((notification) {
      WatchLocalNotificationService.instance.showMirroredNotification(notification);
    });
  }

  Future<void> _startBootstrap() async {
    final minSplash = Future<void>.delayed(const Duration(seconds: 3));
    final init = _initializeServices();
    await Future.wait([minSplash, init]);

    if (!mounted) return;
    setState(() {
      _showHome = true;
    });
  }

  Future<void> _initializeServices() async {
    await WatchLocalNotificationService.instance.initialize();
    await KeepAliveService.instance.initializeFromPrefs();
    await _ble.syncReconnectLoopFromPrefs();
    await _ble.recoverConnectionIfNeeded();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (KeepAliveService.instance.enabled) {
        KeepAliveService.instance.start();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _mirrorSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Watch Sync',
      debugShowCheckedModeBanner: false,
      theme: WatchTheme.light(),
      darkTheme: WatchTheme.dark(),
      themeMode: ThemeMode.dark,
      home: _showHome ? const HomeScreen() : const _StartupSplash(),
    );
  }
}

class _StartupSplash extends StatelessWidget {
  const _StartupSplash();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 600),
          builder: (context, opacity, child) {
            return Opacity(opacity: opacity, child: child);
          },
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'WatchSync',
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.8,
                      color: Color(0xFFF5F7FB),
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'iPhone companion',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFA1A1AA),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
