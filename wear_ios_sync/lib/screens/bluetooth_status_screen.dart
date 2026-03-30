import 'package:bluetooth_low_energy/bluetooth_low_energy.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../ble/ble_constants.dart';
import '../ble/ble_peripheral_service.dart';

class BluetoothStatusScreen extends StatelessWidget {
  const BluetoothStatusScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Bluetooth Status'),
      ),
      body: Consumer<BlePeripheralService>(
        builder: (context, ble, _) {
          final centrals = ble.connectedCentrals.toList();

          return Stack(
            children: [
              Positioned(
                top: -70,
                right: -40,
                child: Container(
                  width: 180,
                  height: 180,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.10),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _StatusSection(
                    title: 'Peripheral State',
                    children: [
                      _StatusRow(
                        label: 'Bluetooth',
                        value: _bleStateLabel(ble.bleState),
                        color: ble.bleState == BluetoothLowEnergyState.poweredOn
                            ? Colors.green
                            : Colors.red,
                      ),
                      _StatusRow(
                        label: 'Mode',
                        value: _statusLabel(ble.status),
                        color: _statusColor(ble.status),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _StatusSection(
                    title: 'GATT Service',
                    children: [
                      _StatusRow(
                        label: 'Service UUID',
                        value: _truncateUuid(kWatchSyncServiceUUID),
                      ),
                      _StatusRow(
                        label: 'Settings Sync',
                        value: 'Read + Write + Notify',
                      ),
                      _StatusRow(
                        label: 'Notif Mirror',
                        value: 'Read + Notify',
                      ),
                      _StatusRow(
                        label: 'Heartbeat',
                        value: 'Read + Notify',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _StatusSection(
                    title: 'Connected Centrals (${centrals.length})',
                    children: centrals.isEmpty
                        ? [
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                'No centrals connected.',
                                style: TextStyle(color: Colors.grey),
                              ),
                            ),
                          ]
                        : centrals
                            .map(
                              (c) => _StatusRow(
                                label: 'Central',
                                value: c.uuid.toString(),
                              ),
                            )
                            .toList(),
                  ),
                  if (ble.lastHeartbeatSent != null) ...[
                    const SizedBox(height: 16),
                    _StatusSection(
                      title: 'Heartbeat',
                      children: [
                        _StatusRow(
                          label: 'Last Sent',
                          value: ble.lastHeartbeatSent!.toLocal().toString(),
                          color: Colors.green,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  String _bleStateLabel(BluetoothLowEnergyState state) {
    return switch (state) {
      BluetoothLowEnergyState.poweredOn => 'On',
      BluetoothLowEnergyState.poweredOff => 'Off',
      BluetoothLowEnergyState.unauthorized => 'Unauthorized',
      BluetoothLowEnergyState.unsupported => 'Unsupported',
      _ => 'Unknown',
    };
  }

  String _statusLabel(WatchSyncStatus status) {
    return switch (status) {
      WatchSyncStatus.connected => 'Connected',
      WatchSyncStatus.advertising => 'Advertising',
      WatchSyncStatus.off => 'Off',
    };
  }

  Color _statusColor(WatchSyncStatus status) {
    return switch (status) {
      WatchSyncStatus.connected => Colors.green,
      WatchSyncStatus.advertising => Colors.blue,
      WatchSyncStatus.off => Colors.grey,
    };
  }

  String _truncateUuid(String uuid) {
    if (uuid.length <= 8) return uuid;
    return '${uuid.substring(0, 8)}…';
  }
}

// ---------------------------------------------------------------------------
// Sub-widgets
// ---------------------------------------------------------------------------

class _StatusSection extends StatelessWidget {
  const _StatusSection({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: colorScheme.shadow.withValues(alpha: 0.05),
            blurRadius: 22,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 8),
              const Divider(),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.label, required this.value, this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Colors.grey),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              value,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: color,
                    fontWeight:
                        color != null ? FontWeight.bold : FontWeight.normal,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
