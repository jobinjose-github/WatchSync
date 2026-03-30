import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../ble/ble_peripheral_service.dart';
import '../services/notification_service.dart';
import 'bluetooth_status_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final List<NotificationInfo> _recentNotifications = [];
  bool _showNotificationLog = false;

  @override
  void initState() {
    super.initState();
    // Listen to incoming notifications for the log
    NotificationService.instance.onNotificationReceived.listen(
      (notif) {
        setState(() {
          _recentNotifications.insert(0, notif);
          // Keep only last 10 notifications in log
          if (_recentNotifications.length > 10) {
            _recentNotifications.removeLast();
          }
        });
      },
      onError: (e) => debugPrint('HomeScreen: Notification error: $e'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('WatchSync'),
            Text(
              'iPhone companion',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.tonalIcon(
              onPressed: () =>
                  setState(() => _showNotificationLog = !_showNotificationLog),
              icon: Icon(_showNotificationLog ? Icons.visibility_off : Icons.history),
              label: Text(_showNotificationLog ? 'Hide Log' : 'Show Log'),
            ),
          ),
        ],
      ),
      body: Consumer<BlePeripheralService>(
        builder: (context, ble, _) {
          return Stack(
            children: [
              const _BackgroundDecor(),
              ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  _HeroSummaryCard(ble: ble),
                  const SizedBox(height: 16),
                  Text(
                    'Core Controls',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _ConnectionRecoveryCard(ble: ble),
                  const SizedBox(height: 12),
                  _WatchLinkCard(ble: ble),
                  const SizedBox(height: 12),
                  _BackgroundRunCard(ble: ble),
                  const SizedBox(height: 12),
                  _NotificationMirrorCard(ble: ble),
                  const SizedBox(height: 12),
                  _SettingsSyncCard(ble: ble),
                  const SizedBox(height: 12),
                  _HeartbeatCard(ble: ble),
                  AnimatedCrossFade(
                    firstChild: const SizedBox.shrink(),
                    secondChild: Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: _NotificationLogCard(notifications: _recentNotifications),
                    ),
                    crossFadeState: _showNotificationLog
                        ? CrossFadeState.showSecond
                        : CrossFadeState.showFirst,
                    duration: const Duration(milliseconds: 240),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _BackgroundDecor extends StatelessWidget {
  const _BackgroundDecor();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            top: -90,
            right: -40,
            child: _GlowOrb(
              size: 220,
              color: colorScheme.primary.withValues(alpha: 0.12),
            ),
          ),
          Positioned(
            top: 150,
            left: -70,
            child: _GlowOrb(
              size: 180,
              color: colorScheme.tertiary.withValues(alpha: 0.10),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlowOrb extends StatelessWidget {
  const _GlowOrb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ),
      ),
    );
  }
}

class _HeroSummaryCard extends StatelessWidget {
  const _HeroSummaryCard({required this.ble});

  final BlePeripheralService ble;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bool ancsActive =
        ble.notificationTransportMode == NotificationTransportMode.ancsPrimary;

    final (headline, accent) = switch (ble.status) {
      WatchSyncStatus.connected => ('Watch linked and active', Colors.green),
      WatchSyncStatus.advertising => ('Ready for your watch to reconnect', colorScheme.primary),
      WatchSyncStatus.off => ('Bluetooth needs attention', Colors.orange),
    };

    return _DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: LinearGradient(
                    colors: [
                      accent.withValues(alpha: 0.18),
                      accent.withValues(alpha: 0.08),
                    ],
                  ),
                ),
                child: Icon(Icons.watch_outlined, color: accent, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: Text(
                        ancsActive
                            ? 'ANCS keeps iPhone notifications flowing to the watch.'
                            : 'App Bridge testing is enabled for manual forwarding.',
                        key: ValueKey(ancsActive),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _MetricPill(
                icon: Icons.bluetooth,
                label: ble.status == WatchSyncStatus.connected
                    ? 'Connected'
                    : ble.status == WatchSyncStatus.advertising
                        ? 'Advertising'
                        : 'Bluetooth Off',
                color: accent,
              ),
              _MetricPill(
                icon: Icons.notifications_active_outlined,
                label: ancsActive ? 'ANCS Live' : 'Bridge Test',
                color: ancsActive ? Colors.green : Colors.orange,
              ),
              _MetricPill(
                icon: Icons.favorite_outline,
                label: ble.lastHeartbeatSent == null
                    ? 'No heartbeat yet'
                    : 'Heartbeat ${_formatShortTime(ble.lastHeartbeatSent!)}',
                color: Colors.redAccent,
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatShortTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}

class _MetricPill extends StatelessWidget {
  const _MetricPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Connection Recovery card
// ---------------------------------------------------------------------------

class _ConnectionRecoveryCard extends StatelessWidget {
  const _ConnectionRecoveryCard({required this.ble});
  final BlePeripheralService ble;

  @override
  Widget build(BuildContext context) {
    final ancsActive =
        ble.notificationTransportMode == NotificationTransportMode.ancsPrimary;

    return _DashboardCard(
      child: Row(
        children: [
          Icon(
            ancsActive ? Icons.notifications : Icons.sync,
            size: 32,
            color: ancsActive ? Colors.green : Colors.blue,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Notification Delivery',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  ancsActive
                      ? 'ANCS active. iPhone notifications should reach the watch directly.'
                      : 'Test mode active. Delivery depends on the iPhone app staying open.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.grey,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  ble.backgroundRunEnabled
                      ? 'Auto reconnect active on app reopen.'
                      : 'Background BLE recovery disabled by user.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: ble.backgroundRunEnabled
                            ? Colors.green
                            : Colors.orange,
                      ),
                ),
                  if (kDebugMode) ...[
                    const SizedBox(height: 4),
                    Text(
                      ble.feedStatusSummary,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Colors.blueGrey,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ble.ancsStatusSummary,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Colors.blueGrey,
                          ),
                    ),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Watch Link card
// ---------------------------------------------------------------------------

class _WatchLinkCard extends StatelessWidget {
  const _WatchLinkCard({required this.ble});
  final BlePeripheralService ble;

  @override
  Widget build(BuildContext context) {
    if (!ble.backgroundRunEnabled) {
      return _DashboardCard(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => const BluetoothStatusScreen(),
          ),
        ),
        child: Row(
          children: [
            const Icon(Icons.pause_circle_filled, size: 36, color: Colors.orange),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Watch Link',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Paused by user',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: Colors.orange),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: Colors.grey),
          ],
        ),
      );
    }

    final (icon, label, color) = switch (ble.status) {
      WatchSyncStatus.connected => (
          Icons.bluetooth_connected,
          'Connected',
          Colors.green,
        ),
      WatchSyncStatus.advertising => (
          Icons.bluetooth_searching,
          'Advertising…',
          Colors.blue,
        ),
      WatchSyncStatus.off => (
          Icons.bluetooth_disabled,
          'Bluetooth Off',
          Colors.grey,
        ),
    };

    return _DashboardCard(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => const BluetoothStatusScreen(),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 36, color: color),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Watch Link',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: color),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: Colors.grey),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Background Run card
// ---------------------------------------------------------------------------

class _BackgroundRunCard extends StatelessWidget {
  const _BackgroundRunCard({required this.ble});
  final BlePeripheralService ble;

  @override
  Widget build(BuildContext context) {
    return _DashboardCard(
      child: Row(
        children: [
          Icon(
            ble.backgroundRunEnabled ? Icons.directions_run : Icons.pause,
            size: 36,
            color: ble.backgroundRunEnabled ? Colors.green : Colors.grey,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Background BLE',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  ble.backgroundRunEnabled
                      ? 'Enabled — app advertises/connects in background'
                      : 'Disabled — BLE advertising paused',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Colors.grey,
                      ),
                ),
              ],
            ),
          ),
          Switch(
            value: ble.backgroundRunEnabled,
            onChanged: (value) => ble.setBackgroundRunEnabled(value),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Notification Mirror card (toggle stub)
// ---------------------------------------------------------------------------

class _NotificationMirrorCard extends StatefulWidget {
  const _NotificationMirrorCard({required this.ble});
  final BlePeripheralService ble;

  @override
  State<_NotificationMirrorCard> createState() =>
      _NotificationMirrorCardState();
}

class _NotificationMirrorCardState extends State<_NotificationMirrorCard> {
  bool _expanded = false;

  Future<void> _sendTestMirror() async {
    if (widget.ble.notificationTransportMode !=
        NotificationTransportMode.appBridge) {
      return;
    }

    final payload = <String, dynamic>{
      'title': 'WatchSync Test',
      'body': 'If you see this on watch, BLE notify is working.',
      'source': 'manual-test',
      'timestamp': DateTime.now().toIso8601String(),
    };

    await widget.ble.sendNotificationMirror(payload);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Test notify sent (FEE2 subscribers: ${widget.ble.notificationMirrorSubscriberCount})',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appBridgeEnabled =
        widget.ble.notificationTransportMode == NotificationTransportMode.appBridge;

    return _DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _expanded ? Icons.tune : Icons.notifications_none,
                size: 32,
                color: appBridgeEnabled ? Colors.orange : Colors.green,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Advanced Notification Options',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      appBridgeEnabled
                          ? 'App Bridge test mode is enabled.'
                          : 'ANCS production mode is active.',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Colors.grey,
                          ),
                    ),
                    if (!_expanded)
                      const SizedBox(height: 4),
                    if (!_expanded)
                      Text(
                        'Tap to view transport controls and test tools.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Colors.grey,
                            ),
                      ),
                    if (_expanded && kDebugMode) ...[
                      const SizedBox(height: 6),
                      Text(
                        'FEE2 subscribers: ${widget.ble.notificationMirrorSubscriberCount} | '
                        'sent: ${widget.ble.mirrorNotifySuccessCount} | '
                        'failed: ${widget.ble.mirrorNotifyFailureCount}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: widget.ble.notificationMirrorSubscriberCount > 0
                                  ? Colors.green
                                  : Colors.red,
                            ),
                      ),
                      if (widget.ble.lastMirrorAttemptAt != null)
                        Text(
                          'Last mirror: ${_formatTime(widget.ble.lastMirrorAttemptAt!)}',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: Colors.grey,
                              ),
                        ),
                    ],
                  ],
                ),
              ),
              IconButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  color: Colors.grey,
                ),
                tooltip: _expanded ? 'Hide advanced options' : 'Show advanced options',
              ),
            ],
          ),
          if (_expanded) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Use ANCS for everyday notifications. Enable App Bridge only for testing app-driven forwarding.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Colors.grey,
                        ),
                  ),
                ),
                const SizedBox(width: 12),
                Switch(
                  value: appBridgeEnabled,
                  onChanged: (value) {
                    widget.ble.setNotificationTransportMode(
                      value
                          ? NotificationTransportMode.appBridge
                          : NotificationTransportMode.ancsPrimary,
                    );
                  },
                ),
              ],
            ),
          ],
          if (_expanded && appBridgeEnabled) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _sendTestMirror,
                    icon: const Icon(Icons.send),
                    label: const Text('Send Test'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => widget.ble.refreshAncsPrerequisiteStatus(),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Refresh ANCS'),
                  ),
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'App Bridge mode is for app-owned testing and requires iOS app process alive.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey,
                    ),
              ),
            ),
            if ((widget.ble.lastMirrorError ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Last error: ${widget.ble.lastMirrorError}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Colors.red,
                        ),
                  ),
                ),
              ),
          ] else if (_expanded) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Recommended for everyday use.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.green,
                    ),
              ),
            ),
          ],
          if (_expanded &&
              kDebugMode &&
              (widget.ble.lastMirrorError ?? '').isNotEmpty &&
              !appBridgeEnabled) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Debug: ${widget.ble.lastMirrorError}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.red,
                    ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }
}

// ---------------------------------------------------------------------------
// Settings Sync card (toggle)
// ---------------------------------------------------------------------------

class _SettingsSyncCard extends StatefulWidget {
  const _SettingsSyncCard({required this.ble});
  final BlePeripheralService ble;

  @override
  State<_SettingsSyncCard> createState() => _SettingsSyncCardState();
}

class _SettingsSyncCardState extends State<_SettingsSyncCard> {
  bool _enabled = true;

  @override
  Widget build(BuildContext context) {
    final settingsCount = widget.ble.currentSettings.length;

    return _DashboardCard(
      child: Row(
        children: [
          Icon(
            Icons.sync,
            size: 36,
            color: _enabled ? Colors.blue : Colors.grey,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Settings Sync',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  _enabled
                      ? '$settingsCount setting${settingsCount == 1 ? '' : 's'} synced'
                      : 'Off',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Colors.grey,
                      ),
                ),
              ],
            ),
          ),
          Switch(
            value: _enabled,
            onChanged: (value) => setState(() => _enabled = value),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Heartbeat card
// ---------------------------------------------------------------------------

class _HeartbeatCard extends StatelessWidget {
  const _HeartbeatCard({required this.ble});
  final BlePeripheralService ble;

  @override
  Widget build(BuildContext context) {
    final ts = ble.lastHeartbeatSent;
    final subtitle = ts == null
        ? 'No heartbeat sent yet'
        : 'Last sent: ${_formatTime(ts)}';

    return _DashboardCard(
      child: Row(
        children: [
          Icon(
            Icons.favorite,
            size: 36,
            color: ts != null ? Colors.red : Colors.grey,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Heartbeat',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Colors.grey,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }
}

// ---------------------------------------------------------------------------
// Notification Log card (debug view)
// ---------------------------------------------------------------------------

class _NotificationLogCard extends StatelessWidget {
  const _NotificationLogCard({required this.notifications});
  final List<NotificationInfo> notifications;

  @override
  Widget build(BuildContext context) {
    return _DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recent Notifications (${notifications.length})',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 12),
          if (notifications.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'No notifications received yet',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey,
                      fontStyle: FontStyle.italic,
                    ),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: notifications.length,
                itemBuilder: (context, index) {
                  final notif = notifications[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceVariant,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            notif.title,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(fontWeight: FontWeight.bold),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (notif.body.isNotEmpty)
                            Text(
                              notif.body,
                              style: Theme.of(context).textTheme.labelSmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          Text(
                            _formatTime(notif.timestamp),
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                  color: Colors.grey,
                                  fontSize: 10,
                                ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }
}

// ---------------------------------------------------------------------------
// Shared card shell
// ---------------------------------------------------------------------------

class _DashboardCard extends StatelessWidget {
  const _DashboardCard({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: colorScheme.shadow.withValues(alpha: 0.06),
            blurRadius: 24,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Card(
        margin: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.28),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
