import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/widgets/round_watch_scaffold.dart';
import '../../../core/theme/watch_theme.dart';
import '../../bluetooth/data/ble_repository.dart';
import '../../bluetooth/domain/ble_debug_snapshot.dart';
import '../../bluetooth/domain/ble_device_model.dart';
import '../../bluetooth/presentation/bluetooth_screen.dart';
import '../../system/data/keep_alive_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _notificationsMirror = true;
  bool _keepAliveEnabled = false;

  final _ble = BleRepository.instance;
  BleConnectionStatus _bleStatus = BleConnectionStatus.disconnected;
  BleDebugSnapshot _bleDebug = BleDebugSnapshot.initial();
  late final StreamSubscription<BleConnectionStatus> _bleSub;
  late final StreamSubscription<BleDebugSnapshot> _debugSub;

  @override
  void initState() {
    super.initState();
    _initKeepAliveSetting();
    _bleStatus = _ble.currentStatus;
    _bleDebug = _ble.currentDiagnostics;
    _bleSub = _ble.connectionStatus.listen(
      (s) {
        if (!mounted) return;
        setState(() => _bleStatus = s);
      },
    );
    _debugSub = _ble.diagnostics.listen(
      (snapshot) {
        if (!mounted) return;
        setState(() => _bleDebug = snapshot);
      },
    );
  }

  Future<void> _initKeepAliveSetting() async {
    final persisted = await KeepAliveService.instance.getEnabledFromPrefs();
    final running = await KeepAliveService.instance.isRunning();
    if (!mounted) return;
    setState(() {
      _keepAliveEnabled = persisted || running;
    });
  }

  Future<void> _setKeepAlive(bool value) async {
    setState(() => _keepAliveEnabled = value);
    await KeepAliveService.instance.setEnabled(value);
    if (!mounted) return;
    setState(() {
      _keepAliveEnabled = KeepAliveService.instance.enabled;
    });
  }

  @override
  void dispose() {
    _bleSub.cancel();
    _debugSub.cancel();
    super.dispose();
  }

  String get _bleSubtitle {
    switch (_bleStatus) {
      case BleConnectionStatus.connected:
        return 'Stable and synced';
      case BleConnectionStatus.connecting:
        return 'Starting secure link';
      case BleConnectionStatus.scanning:
        return 'Looking for your phone';
      case BleConnectionStatus.disconnected:
        return 'Waiting for phone';
    }
  }

  String get _bleStatusLabel {
    switch (_bleStatus) {
      case BleConnectionStatus.connected:
        return 'Connected';
      case BleConnectionStatus.connecting:
        return 'Connecting';
      case BleConnectionStatus.scanning:
        return 'Searching';
      case BleConnectionStatus.disconnected:
        return 'Offline';
    }
  }

  String get _notificationMode {
    if (_bleDebug.ancsNotificationSourceSubscribed ||
        _bleDebug.ancsDataSourceSubscribed) {
      return 'ANCS';
    }
    if (_bleDebug.fee2Subscribed || _bleDebug.fee3Subscribed) {
      return 'App Bridge';
    }
    return 'Waiting';
  }

  @override
  Widget build(BuildContext context) {
    final vm = _WatchHomeViewModel(
      statusLabel: _bleStatusLabel,
      statusSubtitle: _bleSubtitle,
      connected: _bleStatus == BleConnectionStatus.connected,
      notificationMode: _notificationMode,
      mirrorEnabled: _notificationsMirror,
      keepAliveEnabled: _keepAliveEnabled,
    );

    return RoundWatchScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _HeroHeader(),
          const SizedBox(height: WatchTokens.spaceM),
          _PrimaryStatusCard(
            status: vm.statusLabel,
            subtitle: vm.statusSubtitle,
            connected: vm.connected,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const BluetoothScreen()),
            ),
          ),
          _InfoCard(
            title: 'Notifications',
            value: vm.notificationMode,
            subtitle: vm.mirrorEnabled ? 'Mirror is on' : 'Mirror is off',
          ),
          _SwitchCard(
            title: 'Notification Mirror',
            subtitle: 'Show iPhone alerts on watch',
            value: vm.mirrorEnabled,
            onChanged: (value) {
              setState(() {
                _notificationsMirror = value;
              });
            },
          ),
          _SwitchCard(
            title: 'Keep alive',
            subtitle: _keepAliveEnabled
                ? 'Stay available in background'
                : 'Stop when app is closed',
            value: vm.keepAliveEnabled,
            onChanged: _setKeepAlive,
          ),
          const SizedBox(height: WatchTokens.spaceXs),
        ],
      ),
    );
  }
}

class _WatchHomeViewModel {
  const _WatchHomeViewModel({
    required this.statusLabel,
    required this.statusSubtitle,
    required this.connected,
    required this.notificationMode,
    required this.mirrorEnabled,
    required this.keepAliveEnabled,
  });

  final String statusLabel;
  final String statusSubtitle;
  final bool connected;
  final String notificationMode;
  final bool mirrorEnabled;
  final bool keepAliveEnabled;
}

class _HeroHeader extends StatelessWidget {
  const _HeroHeader();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final appBarTitleStyle = Theme.of(context).appBarTheme.titleTextStyle;

    return Padding(
      padding: const EdgeInsets.only(
        top: WatchTokens.spaceXs,
        left: 2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'WatchSync',
            style: appBarTitleStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            'iPhone companion',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _PrimaryStatusCard extends StatelessWidget {
  const _PrimaryStatusCard({
    required this.status,
    required this.subtitle,
    required this.connected,
    required this.onTap,
  });

  final String status;
  final String subtitle;
  final bool connected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      margin: const EdgeInsets.only(bottom: WatchTokens.spaceS),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(WatchTokens.radiusM),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(WatchTokens.radiusM),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: WatchTokens.spaceS,
            horizontal: WatchTokens.spaceS,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _TinyDot(
                    color: connected
                        ? const Color(0xFF4ADE80)
                        : colors.error,
                  ),
                  const SizedBox(width: WatchTokens.spaceXs),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: WatchTokens.motionFast,
                      switchInCurve: Curves.easeOut,
                      switchOutCurve: Curves.easeIn,
                      child: Text(
                        status,
                        key: ValueKey(status),
                        style: Theme.of(context).textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: WatchTokens.spaceXs),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.title,
    required this.value,
    required this.subtitle,
  });

  final String title;
  final String value;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dotColor = title == 'Notifications'
        ? _modeDotColor(value, colors)
        : const Color(0xFFFFFFFF);
    final boxed = title == 'Notifications';

    return Container(
      padding: EdgeInsets.symmetric(
        vertical: WatchTokens.spaceS,
        horizontal: boxed ? WatchTokens.spaceS : 2,
      ),
      margin: EdgeInsets.only(bottom: boxed ? WatchTokens.spaceS : 0),
      decoration: BoxDecoration(
        color: boxed ? Colors.white.withValues(alpha: 0.03) : Colors.transparent,
        borderRadius: boxed ? BorderRadius.circular(WatchTokens.radiusM) : null,
        border: boxed
            ? Border.all(color: Colors.white.withValues(alpha: 0.09))
            : Border(
                bottom: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _TinyDot(color: dotColor),
          const SizedBox(width: WatchTokens.spaceXs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title.toUpperCase(),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _modeDotColor(String mode, ColorScheme colors) {
    switch (mode) {
      case 'ANCS':
        return const Color(0xFF4ADE80);
      case 'App Bridge':
        return const Color(0xFFF59E0B);
      default:
        return colors.error;
    }
  }
}

class _SwitchCard extends StatelessWidget {
  const _SwitchCard({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(2, WatchTokens.spaceXs, 0, WatchTokens.spaceXs),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _TinyDot extends StatelessWidget {
  const _TinyDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
