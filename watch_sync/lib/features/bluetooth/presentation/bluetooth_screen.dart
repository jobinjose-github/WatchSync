import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../../../core/widgets/round_watch_scaffold.dart';
import '../data/ble_connection_prefs.dart';
import '../data/ble_repository.dart';
import '../domain/ble_device_model.dart';
import 'widgets/device_tile.dart';

class BluetoothScreen extends StatefulWidget {
  const BluetoothScreen({super.key});

  @override
  State<BluetoothScreen> createState() => _BluetoothScreenState();
}

class _BluetoothScreenState extends State<BluetoothScreen> {
  final _ble = BleRepository.instance;
  Timer? _scanUiDebounce;
  Timer? _healthPollTimer;

  List<BleDeviceModel> _devices = [];
  BleConnectionStatus _connectionStatus = BleConnectionStatus.disconnected;
  BluetoothAdapterState _adapterState = BluetoothAdapterState.unknown;
  String? _connectedRemoteId;
  String? _connectedDeviceName;
  String? _savedRemoteId;
  String? _savedDeviceName;
  bool _loadingSavedSession = true;

  // remoteId of the device we initiated a connection to
  String? _connectingId;

  bool? _healthResult;      // null=not checked, true=healthy, false=unhealthy
  bool _isCheckingHealth = false;

  late final StreamSubscription<List<BleDeviceModel>> _scanSub;
  late final StreamSubscription<BleConnectionStatus> _connSub;
  late final StreamSubscription<BluetoothAdapterState> _adapterSub;

  @override
  void initState() {
    super.initState();
    _connectionStatus = _ble.currentStatus;
    _connectedRemoteId = _ble.connectedRemoteId;
    _connectedDeviceName = _ble.connectedDeviceName;
    _loadSavedSession();

    _scanSub = _ble.scanResults.listen((d) {
      if (!mounted) return;
      _scanUiDebounce?.cancel();
      _scanUiDebounce = Timer(const Duration(milliseconds: 300), () {
        if (!mounted) return;
        final next = d.take(30).toList(growable: false);
        if (_sameDeviceList(_devices, next)) return;
        setState(() {
          _devices = next;
          _refreshConnectedIdentityFromScan(next);
        });
      });
    });
    _connSub = _ble.connectionStatus.listen((s) {
      var shouldCheckHealth = false;
      setState(() {
        _connectionStatus = s;
        if (s == BleConnectionStatus.disconnected ||
            s == BleConnectionStatus.connected) {
          _connectingId = null;
          _healthResult = null;
          _isCheckingHealth = false;
        }
        if (s == BleConnectionStatus.connected) {
          _connectedRemoteId = _ble.connectedRemoteId;
          _connectedDeviceName = _ble.connectedDeviceName;
          _savedRemoteId ??= _connectedRemoteId;
          _savedDeviceName ??= _connectedDeviceName;
          shouldCheckHealth = true;
        } else if (s == BleConnectionStatus.disconnected) {
          _connectedRemoteId = null;
          _connectedDeviceName = null;
        }
      });
      if (shouldCheckHealth) {
        unawaited(_checkHealth(silent: true));
      }
    });
    _adapterSub = _ble.adapterState.listen(
      (s) {
        setState(() => _adapterState = s);
      },
    );

    // Keep UI aligned with real link state while this screen is visible.
    _healthPollTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      if (!mounted) return;
      if (_connectionStatus != BleConnectionStatus.connected) return;
      if (_isCheckingHealth) return;
      unawaited(_checkHealth(silent: true));
    });

    if (_connectionStatus == BleConnectionStatus.connected) {
      unawaited(_checkHealth(silent: true));
    }
  }

  @override
  void dispose() {
    _scanUiDebounce?.cancel();
    _healthPollTimer?.cancel();
    _scanSub.cancel();
    _connSub.cancel();
    _adapterSub.cancel();
    super.dispose();
  }

  bool _sameDeviceList(List<BleDeviceModel> a, List<BleDeviceModel> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].remoteId != b[i].remoteId || a[i].rssi != b[i].rssi) {
        return false;
      }
    }
    return true;
  }

  Future<void> _loadSavedSession() async {
    final savedId = await BleConnectionPrefs.preferredRemoteId();
    final savedName = await BleConnectionPrefs.preferredDeviceName();
    if (!mounted) return;
    setState(() {
      _savedRemoteId = savedId;
      _savedDeviceName = savedName;
      _loadingSavedSession = false;
    });
  }

  void _refreshConnectedIdentityFromScan(List<BleDeviceModel> devices) {
    final id = _connectedRemoteId;
    if (id == null) return;
    for (final device in devices) {
      if (device.remoteId == id) {
        _connectedDeviceName = device.displayName;
        _savedDeviceName = device.displayName;
        return;
      }
    }
  }

  Future<void> _startScan() async {
    if (_connectionStatus == BleConnectionStatus.connected) return;
    await _ble.startScan();
  }

  Future<void> _connect(BleDeviceModel model) async {
    setState(() => _connectingId = model.remoteId);
    try {
      await _ble.connect(model);
      if (!mounted) return;
      setState(() {
        _connectedRemoteId = model.remoteId;
        _connectedDeviceName = model.displayName;
        _savedRemoteId = model.remoteId;
        _savedDeviceName = model.displayName;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _connectingId = null);
    }
  }

  Future<void> _disconnect() async {
    setState(() {
      _healthResult = null;
      _isCheckingHealth = false;
    });
    await _ble.disconnect();
  }

  Future<void> _checkHealth({bool silent = false}) async {
    if (_isCheckingHealth) return;
    if (_connectionStatus != BleConnectionStatus.connected) return;
    setState(() {
      _isCheckingHealth = true;
      if (!silent) {
        _healthResult = null;
      }
    });
    final ok = await _ble.checkConnectionHealth(aggressive: true);
    if (!mounted) return;
    setState(() {
      _isCheckingHealth = false;
      _healthResult = ok;
    });
  }

  Future<void> _reconnectSaved() async {
    await _ble.reconnectPreferred();
  }

  Future<void> _removeSavedSession() async {
    await _ble.removePreferredDeviceSession();
    if (!mounted) return;
    setState(() {
      _savedRemoteId = null;
      _savedDeviceName = null;
      _connectedRemoteId = null;
      _connectedDeviceName = null;
      _devices = [];
      _connectingId = null;
      _connectionStatus = BleConnectionStatus.disconnected;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isScanning = _connectionStatus == BleConnectionStatus.scanning;
    final isConnecting =
        _connectionStatus == BleConnectionStatus.connecting ||
        _connectingId != null;
    final isGattConnected =
      _connectionStatus == BleConnectionStatus.connected;
    final isConnected = isGattConnected && _healthResult == true;
    final isValidatingConnected =
      isGattConnected && (_healthResult == null || _isCheckingHealth);
    final btOff =
        _adapterState != BluetoothAdapterState.on &&
        _adapterState != BluetoothAdapterState.unknown;
    final hasSavedSession = (_savedRemoteId ?? '').isNotEmpty;
    final deviceName = _connectedDeviceName ?? _savedDeviceName ?? 'Saved device';
    final deviceId = _connectedRemoteId ?? _savedRemoteId ?? '';

    return RoundWatchScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back, size: 18),
                onPressed: () => Navigator.of(context).pop(),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
              Text('Bluetooth', style: Theme.of(context).textTheme.titleMedium),
              SizedBox(
                width: 28,
                height: 28,
                child: isScanning
                    ? const CircularProgressIndicator(strokeWidth: 2)
                    : const SizedBox.shrink(),
              ),
            ],
          ),
          const SizedBox(height: 8),

          if (isConnecting)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: _InlineLoader(message: 'Connecting to device…'),
            ),

          if (_loadingSavedSession)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (hasSavedSession) ...[
            if (isConnected) ...[
              _ConnectedDeviceInfo(
                name: deviceName,
                remoteId: deviceId,
                healthResult: _healthResult,
                isCheckingHealth: _isCheckingHealth,
                onCheckHealth: _checkHealth,
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _disconnect,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  foregroundColor: const Color(0xFF111111),
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
                icon: const Icon(Icons.bluetooth_disabled, size: 16),
                label: const Text('Disconnect'),
              ),
            ] else ...[
              _SavedDeviceChip(name: deviceName, remoteId: deviceId),
              if (isValidatingConnected)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: _InlineLoader(message: 'Verifying connection health…'),
                ),
              const SizedBox(height: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton.icon(
                    onPressed: btOff ||
                            isScanning ||
                            isConnecting ||
                            isValidatingConnected
                        ? null
                        : _reconnectSaved,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: const Color(0xFFFFFFFF),
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                    icon: const Icon(Icons.refresh, size: 16),
                    label: Text(
                      (isScanning || isConnecting) ? 'Reconnecting…' : 'Reconnect',
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _removeSavedSession,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      foregroundColor: const Color(0xFFFFFFFF),
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: const Text('Remove Device'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
          ] else ...[

            if (btOff)
              _Banner(
                icon: Icons.bluetooth_disabled,
                message: 'Bluetooth is off',
                color: colors.error,
              )
            else if (isScanning)
              _Banner(
                icon: Icons.radar,
                message: 'Scanning for devices…',
                color: colors.secondary,
              )
            else
              _Banner(
                icon: Icons.bluetooth,
                message: 'Tap Scan to find devices',
                color: colors.onSurfaceVariant,
              ),

            const SizedBox(height: 10),

            if (_devices.isEmpty && !isScanning)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No devices found yet',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),

            for (final device in _devices)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: DeviceTile(
                  model: device.copyWith(
                    status: _connectingId == device.remoteId
                        ? BleConnectionStatus.connecting
                        : (isConnected && _connectedRemoteId == device.remoteId)
                              ? BleConnectionStatus.connected
                              : device.status,
                  ),
                  onTap: isConnected ? null : () => _connect(device),
                ),
              ),

            const SizedBox(height: 10),

            FilledButton.icon(
              onPressed: (isScanning || btOff || isConnecting)
                  ? null
                  : _startScan,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF16A34A),
                foregroundColor: const Color(0xFFFFFFFF),
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
              icon: const Icon(Icons.search, size: 16),
              label: Text(isScanning ? 'Scanning…' : 'Scan'),
            ),

            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

class _ConnectedDeviceInfo extends StatelessWidget {
  const _ConnectedDeviceInfo({
    required this.name,
    required this.remoteId,
    this.healthResult,
    this.isCheckingHealth = false,
    this.onCheckHealth,
  });

  final String name;
  final String remoteId;
  final bool? healthResult;
  final bool isCheckingHealth;
  final VoidCallback? onCheckHealth;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Row(
        children: [
          const _Dot(color: Color(0xFF4ADE80)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  remoteId,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          if (isCheckingHealth)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 1.5),
            )
          else if (healthResult == true)
            const Icon(Icons.check_circle_outline, size: 16, color: Color(0xFF4ADE80))
          else if (healthResult == false)
            const Icon(Icons.error_outline, size: 16, color: Color(0xFFEF4444))
          else
            GestureDetector(
              onTap: onCheckHealth,
              child: const Icon(Icons.monitor_heart_outlined, size: 16, color: Color(0xFF71717A)),
            ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});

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

class _SavedDeviceChip extends StatelessWidget {
  const _SavedDeviceChip({required this.name, required this.remoteId});

  final String name;
  final String remoteId;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Row(
        children: [
          const _Dot(color: Color(0xFF71717A)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  'Not connected',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineLoader extends StatelessWidget {
  const _InlineLoader({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.message,
    required this.color,
  });

  final IconData icon;
  final String message;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withAlpha(76)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
