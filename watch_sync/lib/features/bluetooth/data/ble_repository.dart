import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_blue_plus_platform_interface/flutter_blue_plus_platform_interface.dart';

import '../domain/ble_device_model.dart';
import '../domain/ble_debug_snapshot.dart';
import '../domain/phone_notification.dart';
import '../domain/ble_service_constants.dart';
import 'ble_connection_prefs.dart';
import 'wear_ble_logger.dart';

/// Manages scanning, connecting, and communicating with the iPhone companion
/// app over BLE.
///
/// The Galaxy Watch acts as **Central** (scanner).
/// The iPhone companion app acts as **Peripheral** (advertiser/GATT server).
class BleRepository {
  BleRepository._();
  static final BleRepository instance = BleRepository._();

  // ── Streams ──────────────────────────────────────────────────────────────

  final _devicesController = StreamController<List<BleDeviceModel>>.broadcast();
  Stream<List<BleDeviceModel>> get scanResults => _devicesController.stream;

  final _connectionStatus = StreamController<BleConnectionStatus>.broadcast();
  Stream<BleConnectionStatus> get connectionStatus => _connectionStatus.stream;

  final _receivedData = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get receivedData => _receivedData.stream;

  final _notificationController = StreamController<PhoneNotification>.broadcast();
  Stream<PhoneNotification> get notifications => _notificationController.stream;

  final _diagnosticsController = StreamController<BleDebugSnapshot>.broadcast();
  Stream<BleDebugSnapshot> get diagnostics => _diagnosticsController.stream;

  Stream<BluetoothAdapterState> get adapterState =>
      FlutterBluePlus.adapterState;

  // ── State ─────────────────────────────────────────────────────────────────

  final Map<String, BleDeviceModel> _found = {};
  BluetoothDevice? _connectedDevice;
  StreamSubscription<BluetoothConnectionState>? _connectionStateSub;
  BluetoothCharacteristic? _settingsChar;
  BluetoothCharacteristic? _ancsControlPointChar;
  String? _lastNotificationKey;
  DateTime? _lastNotificationAt;
  bool _shouldAutoReconnect = false;
  bool _hasSeenConnectedState = false;
  int _sessionCounter = 0;
  int _sessionId = 0;
  int? _currentMtu;
  bool _fee2Subscribed = false;
  bool _fee3Subscribed = false;
  DateTime? _lastFee2ReceivedAt;
  DateTime? _lastFee3ReceivedAt;
  String? _lastRawFee2;
  int _parseErrorCount = 0;
  int _receivedCountFee2 = 0;
  int _receivedCountFee3 = 0;
  int _ancsNotificationsReceived = 0;
  int _ancsParseFailures = 0;
  int _ancsControlPointWrites = 0;
  int _ancsDataFragments = 0;
  int _reconnectCount = 0;

  bool _ancsNotificationSourceSubscribed = false;
  bool _ancsDataSourceSubscribed = false;
  DateTime? _lastAncsNotificationAt;
  DateTime? _lastAncsDataAt;

  final List<int> _ancsDataBuffer = [];
  final Queue<int> _ancsUidQueue = Queue<int>();
  final Map<int, DateTime> _recentAncsUids = {};
  final Map<int, int> _ancsUidCategory = {};
  int? _activeAncsUid;
  bool _ancsControlPointBusy = false;
  Timer? _ancsResponseTimeout;

  String? _lastError;
  String? _lastDisconnectReason;
  bool _initialRecoveryDone = false;
  bool _recoveryInProgress = false;
  bool _reconnectLoopRunning = false;
  int _reconnectBackoffSeconds = 1;
  Timer? _reconnectLoopTimer;
  Timer? _backgroundWatchdogTimer;
  DateTime? _connectingSince;
  String? _connectingRemoteId;
  DateTime? _connectedAt;
  bool _backgroundRestoredLogged = false;
  DateTime? _lastLinkActivityAt;
  DateTime? _lastForcedRecoveryAt;

  BleConnectionStatus _status = BleConnectionStatus.disconnected;
  BleConnectionStatus get currentStatus => _status;
  BleDebugSnapshot get currentDiagnostics => _snapshot();
  String? get connectedRemoteId => _connectedDevice?.remoteId.str;
  String? get connectedDeviceName {
    final device = _connectedDevice;
    if (device == null) return null;
    if (device.platformName.isNotEmpty) return device.platformName;

    final known = _found[device.remoteId.str];
    if (known != null) return known.displayName;
    return device.remoteId.str;
  }

  bool get isConnected => _status == BleConnectionStatus.connected;

  /// Runs the internal health check against the active GATT connection.
  /// Returns `true` if the link is healthy, `false` if it had to be torn down.
  ///
  /// Foreground callers can use this to aggressively validate connection state
  /// so UI never stays "connected" on stale links.
  Future<bool> checkConnectionHealth({bool aggressive = true}) {
    return _ensureBackgroundConnectionHealth(
      forceRssiProbe: aggressive,
      inactivityProbeThreshold: aggressive
          ? const Duration(seconds: 20)
          : const Duration(seconds: 90),
      staleHeartbeatThreshold: aggressive
          ? const Duration(seconds: 45)
          : const Duration(seconds: 120),
      freezeAutoReconnectOnFailure: aggressive,
    );
  }

  bool _isConnectingStale({Duration threshold = const Duration(seconds: 15)}) {
    if (_status != BleConnectionStatus.connecting) return false;
    final since = _connectingSince;
    if (since == null) return false;
    return DateTime.now().difference(since) >= threshold;
  }

  Future<void> _resetStaleConnectingIfNeeded(String reason) async {
    if (!_isConnectingStale()) return;
    _log(
      'connect',
      'stale connecting reset remoteId=${_connectingRemoteId ?? 'unknown'} reason=$reason',
    );
    try {
      await _connectedDevice?.disconnect(queue: false);
    } catch (_) {
      // Ignore disconnect failures when recovering from stale state.
    }
    _clearConnectionState(reason: 'stale connecting reset');
    _setStatus(BleConnectionStatus.disconnected);
  }

  Future<void> syncReconnectLoopFromPrefs() async {
    final shouldStayConnected = await BleConnectionPrefs.desiredConnected();
    if (shouldStayConnected) {
      _ensureBackgroundWatchdogRunning();
      _shouldAutoReconnect = true;
      _startReconnectLoop('prefs desiredConnected=true');
      _scheduleReconnectTick(immediate: true, reason: 'prefs sync');
    } else {
      _shouldAutoReconnect = false;
      _stopReconnectLoop('prefs desiredConnected=false');
      _stopBackgroundWatchdog('prefs desiredConnected=false');
    }
  }

  Future<void> recoverConnectionIfNeeded() async {
    if (_initialRecoveryDone) return;
    _initialRecoveryDone = true;
    await syncReconnectLoopFromPrefs();
    await ensureDesiredConnection();
  }

  void _ensureBackgroundWatchdogRunning() {
    if (_backgroundWatchdogTimer != null) return;
    _log('service', 'background watchdog started');
    _backgroundWatchdogTimer = Timer.periodic(const Duration(seconds: 12), (
      _,
    ) async {
      try {
        final desired = await BleConnectionPrefs.desiredConnected();
        if (!desired) {
          if (_reconnectLoopRunning) {
            _stopReconnectLoop('background watchdog desiredConnected=false');
          }
          return;
        }

        _shouldAutoReconnect = true;
        _startReconnectLoop('background watchdog desiredConnected=true');

        if (isConnected) {
          final healthy = await _ensureBackgroundConnectionHealth();
          if (healthy && !_backgroundRestoredLogged && _fee2Subscribed && _fee3Subscribed) {
            _backgroundRestoredLogged = true;
            _log('restore', 'background reconnect restored');
          }
          if (!healthy) {
            _scheduleReconnectTick(
              immediate: true,
              reason: 'background watchdog health recovery',
            );
          }
          return;
        }

        if (_status != BleConnectionStatus.connecting &&
            _status != BleConnectionStatus.scanning &&
            !_recoveryInProgress) {
          _scheduleReconnectTick(
            immediate: true,
            reason: 'background watchdog reconnect tick',
          );
        }
      } catch (e) {
        _recordError('background watchdog tick failed: $e');
      }
    });
  }

  void _stopBackgroundWatchdog(String reason) {
    if (_backgroundWatchdogTimer == null) return;
    _backgroundWatchdogTimer?.cancel();
    _backgroundWatchdogTimer = null;
    _log('service', 'background watchdog stopped reason=$reason');
  }

  void _startReconnectLoop(String reason) {
    if (_reconnectLoopRunning) return;
    _reconnectLoopRunning = true;
    _reconnectBackoffSeconds = 1;
    _log('reconnect', 'loop started reason=$reason');
  }

  void _stopReconnectLoop(String reason) {
    if (!_reconnectLoopRunning) return;
    _reconnectLoopRunning = false;
    _reconnectBackoffSeconds = 1;
    _reconnectLoopTimer?.cancel();
    _reconnectLoopTimer = null;
    _log('reconnect', 'loop stopped reason=$reason');
  }

  void _scheduleReconnectTick({
    required bool immediate,
    required String reason,
    int? delaySeconds,
  }) {
    if (!_reconnectLoopRunning) return;
    _reconnectLoopTimer?.cancel();
    final seconds = immediate ? 0 : (delaySeconds ?? _reconnectBackoffSeconds);
    final delay = Duration(seconds: seconds);
    _log(
      'reconnect',
      'next attempt in ${delay.inSeconds}s backoff=${_reconnectBackoffSeconds}s reason=$reason',
    );
    _reconnectLoopTimer = Timer(delay, () {
      _runReconnectTick();
    });
  }

  Future<void> _runReconnectTick() async {
    _reconnectLoopTimer = null;
    if (!_reconnectLoopRunning) return;
    if (!_shouldAutoReconnect) {
      _stopReconnectLoop('auto reconnect disabled');
      return;
    }
    if (isConnected) {
      final healthy = await _ensureBackgroundConnectionHealth();
      if (!healthy) {
        _log('reconnect', 'health watchdog marked connection unhealthy');
        _scheduleReconnectTick(immediate: true, reason: 'health watchdog recovery');
        return;
      }
      _reconnectBackoffSeconds = 1;
      _log('reconnect', 'loop idle already connected');
      _scheduleReconnectTick(
        immediate: false,
        delaySeconds: 30,
        reason: 'connected watchdog',
      );
      return;
    }

    _reconnectCount++;
    _emitDiagnostics();
    await ensureDesiredConnection();

    if (!_reconnectLoopRunning || !_shouldAutoReconnect) return;
    if (isConnected) {
      _reconnectBackoffSeconds = 1;
      _log('reconnect', 'loop satisfied connected=true');
      _scheduleReconnectTick(
        immediate: false,
        delaySeconds: 30,
        reason: 'connected watchdog',
      );
      return;
    }

    _reconnectBackoffSeconds = (_reconnectBackoffSeconds * 2).clamp(1, 15);
    _scheduleReconnectTick(immediate: false, reason: 'retry after disconnect');
  }

  Future<bool> _ensureBackgroundConnectionHealth({
    bool forceRssiProbe = false,
    Duration inactivityProbeThreshold = const Duration(seconds: 90),
    Duration staleHeartbeatThreshold = const Duration(seconds: 120),
    bool freezeAutoReconnectOnFailure = false,
  }) async {
    final device = _connectedDevice;
    if (device == null) {
      await _markConnectionUnhealthy(
        reason: 'health watchdog missing device',
        freezeAutoReconnect: freezeAutoReconnectOnFailure,
      );
      return false;
    }

    if (!device.isConnected) {
      _log('health', 'device reports disconnected while status=connected');
      await _markConnectionUnhealthy(
        reason: 'health watchdog physical disconnect',
        freezeAutoReconnect: freezeAutoReconnectOnFailure,
      );
      return false;
    }

    final now = DateTime.now();
    final connectedAt = _connectedAt;
    final connectedFor = connectedAt == null
        ? Duration.zero
        : now.difference(connectedAt);

    final hasAnyDataChannel =
        _fee2Subscribed || _fee3Subscribed || _ancsNotificationSourceSubscribed;
    final lastActivityAt = _lastLinkActivityAt;
    final inactivity = lastActivityAt == null
        ? const Duration(days: 1)
        : now.difference(lastActivityAt);

    if (forceRssiProbe || inactivity >= inactivityProbeThreshold) {
      _log(
        'health',
        'link inactivity ageMs=${inactivity.inMilliseconds}; probing RSSI before reconnect decision '
        'forceProbe=$forceRssiProbe thresholdMs=${inactivityProbeThreshold.inMilliseconds}',
      );
      try {
        await device.readRssi().timeout(const Duration(seconds: 5));
      } catch (e) {
        _log('health', 'RSSI probe failed; forcing reconnect error=$e');
        await _markConnectionUnhealthy(
          reason: 'health watchdog rssi probe failed',
          freezeAutoReconnect: freezeAutoReconnectOnFailure,
        );
        return false;
      }
    }

    if (!hasAnyDataChannel && connectedFor >= const Duration(seconds: 20)) {
      _log('health', 'no active FEED/ANCS channels after ${connectedFor.inSeconds}s; rediscovering');
      try {
        await _discoverServices(device, retryOnMissing: true);
      } catch (e) {
        _recordError('health rediscover failed: $e');
      }

      final recovered =
          _fee2Subscribed || _fee3Subscribed || _ancsNotificationSourceSubscribed;
      if (!recovered) {
        await _markConnectionUnhealthy(
          reason: 'health watchdog no channels',
          freezeAutoReconnect: freezeAutoReconnectOnFailure,
        );
        return false;
      }
    }

    if (_fee3Subscribed && _lastFee3ReceivedAt != null) {
      final age = now.difference(_lastFee3ReceivedAt!);
      if (age >= staleHeartbeatThreshold) {
        _log(
          'health',
          'stale FEE3 heartbeat ageMs=${age.inMilliseconds}; '
          'evaluating forced recovery thresholdMs=${staleHeartbeatThreshold.inMilliseconds}',
        );
        final lastForced = _lastForcedRecoveryAt;
        final canForceRecovery =
            lastForced == null ||
            now.difference(lastForced) >= const Duration(seconds: 90);
        if (canForceRecovery) {
          _lastForcedRecoveryAt = now;
          await _markConnectionUnhealthy(
            reason: 'health watchdog stale heartbeat',
            freezeAutoReconnect: freezeAutoReconnectOnFailure,
          );
          return false;
        }
      }
    }

    return true;
  }

  Future<void> _markConnectionUnhealthy({
    required String reason,
    required bool freezeAutoReconnect,
  }) async {
    try {
      await _connectedDevice?.disconnect(queue: false);
    } catch (_) {
      // Ignore disconnect failures while transitioning unhealthy links.
    }

    _clearConnectionState(reason: reason);
    _setStatus(BleConnectionStatus.disconnected);

    if (!freezeAutoReconnect) return;

    _shouldAutoReconnect = false;
    _stopReconnectLoop('health check marked unhealthy (foreground)');
    _stopBackgroundWatchdog('health check marked unhealthy (foreground)');
    await BleConnectionPrefs.setDesiredConnected(false);
    _log('health', 'auto-reconnect frozen after unhealthy foreground health check');
  }

  Future<void> ensureDesiredConnection() async {
    await _resetStaleConnectingIfNeeded('ensureDesiredConnection pre-check');
    if (isConnected ||
        _status == BleConnectionStatus.connecting ||
        _status == BleConnectionStatus.scanning ||
        _recoveryInProgress) {
      return;
    }
    _recoveryInProgress = true;

    try {
      final shouldStayConnected = await BleConnectionPrefs.desiredConnected();
      final preferredRemoteId = await BleConnectionPrefs.preferredRemoteId();

      if (!shouldStayConnected || preferredRemoteId == null) {
        _log(
          'recover',
          'skip auto-reconnect desired=$shouldStayConnected remoteId=$preferredRemoteId',
        );
        return;
      }

      _startReconnectLoop('desired connection active');
      _log('recover', 'attempt auto-connect remoteId=$preferredRemoteId');
      var connected = false;

      // Fast path: direct connect to remembered device id.
      try {
        final directModel = BleDeviceModel(
          device: BluetoothDevice.fromId(preferredRemoteId),
          rssi: 0,
          advName: BleServiceConstants.advertName,
        );
        _log('recover', 'direct-connect attempt remoteId=$preferredRemoteId');
        await connect(directModel);
        connected = isConnected;
      } catch (e) {
        _log('recover', 'direct-connect failed remoteId=$preferredRemoteId error=$e');
      }

      // Fallback path: scan by FEED + advert name and connect.
      if (!connected) {
        await startScan(timeout: const Duration(seconds: 5));
        BleDeviceModel? candidate = _found[preferredRemoteId];
        candidate ??= _findAdvertNameCandidate();

        if (candidate == null) {
          _log('recover', 'preferred device not found in scan results');
          return;
        }

        await connect(candidate);
        connected = isConnected;
        if (connected) {
          _log('recover', 'scan-fallback connect success remoteId=${candidate.remoteId}');
        }
      }

      if (!connected) {
        _log('recover', 'connection attempt finished but still disconnected');
      }
    } catch (e) {
      _recordError('recover auto-connect failed: $e');
    } finally {
      _recoveryInProgress = false;
    }
  }

  BleDeviceModel? _findAdvertNameCandidate() {
    for (final device in _found.values) {
      if (device.displayName == BleServiceConstants.advertName ||
          device.advName == BleServiceConstants.advertName) {
        return device;
      }
    }
    return null;
  }

  // ── Public API ────────────────────────────────────────────────────────────

  /// Start scanning for the iPhone companion app. Filters by the WatchSync
  /// service UUID so only the right device shows up in results.
  Future<void> startScan({
    Duration timeout = const Duration(seconds: 15),
    bool filterWatchSyncOnly = true,
  }) async {
    if (FlutterBluePlus.isScanningNow) {
      _log('scan', 'ignored duplicate start request');
      return;
    }

    if (_sessionId == 0 || _status == BleConnectionStatus.disconnected) {
      _beginSession('scan');
    }

    _found.clear();
    _emitDevices();
    _setStatus(BleConnectionStatus.scanning);
    _log(
      'scan',
      'start filterService=${filterWatchSyncOnly ? BleServiceConstants.rawServiceUUID : 'none'} '
      'advertName=${BleServiceConstants.advertName} timeout=${timeout.inSeconds}s',
    );

    // Listen to new scan results
    final sub = FlutterBluePlus.onScanResults.listen((results) {
      for (final r in results) {
        final serviceUuidsList = r.advertisementData.serviceUuids
            .map((uuid) => uuid.toString().toUpperCase())
            .toList();
        final sawFeed = serviceUuidsList.any(
          (uuid) => uuid == BleServiceConstants.watchSyncService.toString().toUpperCase(),
        );
        final sawAncs = serviceUuidsList.any(
          (uuid) => uuid == BleServiceConstants.ancsService.toString().toUpperCase(),
        );
        if (filterWatchSyncOnly || sawFeed || sawAncs) {
          final serviceUuids = serviceUuidsList.join(', ');
          _log(
            'scan',
            'hit name=${r.device.platformName.isNotEmpty ? r.device.platformName : r.advertisementData.advName} '
            'mac=${r.device.remoteId.str} rssi=${r.rssi} '
            'advName=${r.advertisementData.advName} '
            'serviceUuids=[${serviceUuids.isEmpty ? 'none' : serviceUuids}] '
            'sawFEED=$sawFeed sawANCS=$sawAncs',
          );
        }
        _found[r.device.remoteId.str] = BleDeviceModel(
          device: r.device,
          rssi: r.rssi,
          advName: r.advertisementData.advName,
        );
      }
      _emitDevices();
    }, onError: (Object error) {
      _recordError('scan stream error: $error');
    });
    FlutterBluePlus.cancelWhenScanComplete(sub);

    if (filterWatchSyncOnly) {
      await FlutterBluePlus.startScan(
        withServices: [BleServiceConstants.watchSyncService],
        timeout: timeout,
      );
    } else {
      await FlutterBluePlus.startScan(timeout: timeout);
    }

    await FlutterBluePlus.isScanning.where((v) => !v).first;
    _log('scan', 'stop results=${_found.length}');

    // Only reset to disconnected if we haven't connected yet
    if (_status == BleConnectionStatus.scanning) {
      _setStatus(BleConnectionStatus.disconnected);
    }
  }

  Future<void> stopScan() async {
    _log('scan', 'manual stop requested');
    await FlutterBluePlus.stopScan();
    if (_status == BleConnectionStatus.scanning) {
      _setStatus(BleConnectionStatus.disconnected);
    }
  }

  /// Connect to the given device and discover the WatchSync GATT services.
  Future<void> connect(BleDeviceModel model) async {
    await _resetStaleConnectingIfNeeded('manual connect pre-check');
    if (_status == BleConnectionStatus.connecting ||
        _status == BleConnectionStatus.connected) {
      _log('connect', 'ignored request status=$_status target=${model.remoteId}');
      return;
    }

    if (_sessionId == 0 || _status == BleConnectionStatus.disconnected) {
      _beginSession('connect');
    }

    await FlutterBluePlus.stopScan();
    _setStatus(BleConnectionStatus.connecting);
    _connectingSince = DateTime.now();
    _connectingRemoteId = model.remoteId;
    _log(
      'connect',
      'attempt name=${model.displayName} mac=${model.remoteId} rssi=${model.rssi}',
    );

    final device = model.device;

    try {
      _shouldAutoReconnect = true;
      _startReconnectLoop('manual connect');
      _hasSeenConnectedState = false;
      _connectedDevice = device;
      await device.connect(
        license: License.free,
        mtu: null,
        timeout: const Duration(seconds: 12),
      );
      await BleConnectionPrefs.setPreferredRemoteId(model.remoteId);
      await BleConnectionPrefs.setPreferredDeviceName(model.displayName);
      await BleConnectionPrefs.setDesiredConnected(true);
      _log('connect', 'success mac=${model.remoteId}');
      await _connectionStateSub?.cancel();
      _connectionStateSub = device.connectionState.listen(
        (state) => _handleConnectionStateChanged(device, state),
      );
      device.cancelWhenDisconnected(_connectionStateSub!, delayed: true, next: true);
      await _requestMtu(device);
      await _discoverServices(device, retryOnMissing: true);
      _setStatus(BleConnectionStatus.connected);
      _connectedAt = DateTime.now();
      _lastLinkActivityAt = DateTime.now();
      _backgroundRestoredLogged = false;
      _reconnectBackoffSeconds = 1;
      _scheduleReconnectTick(
        immediate: false,
        delaySeconds: 30,
        reason: 'connection health watchdog',
      );
    } catch (e) {
      _recordError('connect failed: $e');
      try {
        await device.disconnect(queue: false);
      } catch (_) {
        // Ignore cleanup disconnect failures after connect errors.
      }
      _clearConnectionState(reason: 'connect failed');
      _setStatus(BleConnectionStatus.disconnected);
      rethrow;
    }
  }

  /// Disconnect from the currently connected device.
  Future<void> disconnect() async {
    _shouldAutoReconnect = false;
    await BleConnectionPrefs.setDesiredConnected(false);
    _stopReconnectLoop('manual disconnect');
    _stopBackgroundWatchdog('manual disconnect');
    _log('disconnect', 'manual disconnect requested');
    await _connectedDevice?.disconnect();
    await _connectionStateSub?.cancel();
    _connectionStateSub = null;
    _clearConnectionState(reason: 'manual disconnect');
    _setStatus(BleConnectionStatus.disconnected);
  }

  Future<void> reconnectPreferred() async {
    final preferredRemoteId = await BleConnectionPrefs.preferredRemoteId();
    if (preferredRemoteId == null || preferredRemoteId.isEmpty) return;

    _shouldAutoReconnect = true;
    await BleConnectionPrefs.setDesiredConnected(true);
    _startReconnectLoop('manual reconnect preferred');
    _scheduleReconnectTick(immediate: true, reason: 'manual reconnect preferred');
    await ensureDesiredConnection();
  }

  Future<void> removePreferredDeviceSession() async {
    _shouldAutoReconnect = false;
    _stopReconnectLoop('remove preferred device session');

    if (_status == BleConnectionStatus.connected ||
        _status == BleConnectionStatus.connecting) {
      try {
        await _connectedDevice?.disconnect(queue: false);
      } catch (_) {
        // Ignore disconnect failure when removing stored session.
      }
    }

    await BleConnectionPrefs.clearPreferredDevice();
    _clearConnectionState(reason: 'preferred device removed');
    _setStatus(BleConnectionStatus.disconnected);
  }

  Future<void> _handleConnectionStateChanged(
    BluetoothDevice device,
    BluetoothConnectionState state,
  ) async {
    _log('connection-state', 'state=$state mac=${device.remoteId.str}');

    if (state == BluetoothConnectionState.connected) {
      _hasSeenConnectedState = true;
      return;
    }

    if (state != BluetoothConnectionState.disconnected) {
      return;
    }

    if (!_hasSeenConnectedState) {
      _log('disconnect', 'ignoring pre-connect disconnected emission');
      return;
    }

    final reason = _shouldAutoReconnect
        ? 'link dropped unexpectedly'
        : 'manual or remote disconnect';
    _log('disconnect', 'event reason=$reason autoReconnect=$_shouldAutoReconnect');
    _clearConnectionState(reason: reason);
    _setStatus(BleConnectionStatus.disconnected);

    if (!_shouldAutoReconnect) {
      return;
    }
    _startReconnectLoop('disconnect event');
    _scheduleReconnectTick(immediate: true, reason: 'disconnect event');
  }

  /// Write a settings map to the iPhone via the settings characteristic.
  Future<void> pushSettings(Map<String, dynamic> settings) async {
    final char = _settingsChar;
    if (char == null || !isConnected) return;
    final payload = utf8.encode(jsonEncode(settings));
    await char.write(payload, withoutResponse: false);
  }

  /// Read the current settings from the iPhone characteristic.
  Future<Map<String, dynamic>> readSettings() async {
    final char = _settingsChar;
    if (char == null || !isConnected) return {};
    final raw = await char.read();
    return jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  Future<void> _discoverServices(
    BluetoothDevice device, {
    required bool retryOnMissing,
  }) async {
    _log('discover', 'start mac=${device.remoteId.str}');
    final services = await device.discoverServices();
    _log('discover', 'servicesFound=${services.length}');
    for (final s in services) {
      _log('discover', 'service=${s.uuid.toString().toUpperCase()}');
    }
    BluetoothService? watchSyncService;
    for (final service in services) {
      if (service.uuid == BleServiceConstants.watchSyncService) {
        watchSyncService = service;
        break;
      }
    }

    var feedReady = false;
    if (watchSyncService == null) {
      final discovered = services
          .map((service) => service.uuid.toString().toUpperCase())
          .join(', ');
      _recordError('required FEED service missing discovered=[$discovered]');
      _log('restore', 'FEED unavailable, continuing in ANCS-only mode');
    } else {
      _log(
        'discover',
        'matched FEED characteristics=${watchSyncService.characteristics.length}',
      );

      BluetoothCharacteristic? settingsChar;
      BluetoothCharacteristic? fee2Char;
      BluetoothCharacteristic? fee3Char;

      for (final char in watchSyncService.characteristics) {
        final descriptors = char.descriptors
            .map((descriptor) => descriptor.descriptorUuid.toString().toUpperCase())
            .join(', ');
        _log(
          'discover',
          'char=${char.uuid.toString().toUpperCase()} '
          'read=${char.properties.read} '
          'write=${char.properties.write} '
          'notify=${char.properties.notify} '
          'descriptors=[${descriptors.isEmpty ? 'none' : descriptors}]',
        );
        if (char.uuid == BleServiceConstants.settingsSyncChar) {
          settingsChar = char;
        } else if (char.uuid == BleServiceConstants.notificationMirrorChar) {
          fee2Char = char;
        } else if (char.uuid == BleServiceConstants.heartbeatChar) {
          fee3Char = char;
        }
      }

      final missing = <String>[];
      if (settingsChar == null) missing.add('FEE1');
      if (fee2Char == null) missing.add('FEE2');
      if (fee3Char == null) missing.add('FEE3');
      if (missing.isNotEmpty) {
        final discovered = watchSyncService.characteristics
            .map((char) => char.uuid.toString().toUpperCase())
            .join(', ');
        if (retryOnMissing) {
          _log(
            'discover',
            'missing FEED chars=${missing.join(',')} discovered=[$discovered], rediscovering once',
          );
          await Future.delayed(const Duration(milliseconds: 500));
          await _discoverServices(device, retryOnMissing: false);
          return;
        }
        _recordError(
          'required characteristics missing=${missing.join(',')} discovered=[$discovered]',
        );
      } else {
        _settingsChar = settingsChar;

        try {
          await _subscribeToNotify(
            device: device,
            characteristic: fee2Char!,
            label: 'FEE2',
            onSubscribed: () {
              _fee2Subscribed = true;
              _emitDiagnostics();
            },
            onData: _handleFee2Changed,
          );
          await _subscribeToNotify(
            device: device,
            characteristic: fee3Char!,
            label: 'FEE3',
            onSubscribed: () {
              _fee3Subscribed = true;
              _emitDiagnostics();
            },
            onData: _handleFee3Changed,
          );
          feedReady = true;
          _log('restore', 'FEED restored');
        } catch (e) {
          _recordError('FEED subscribe failed: $e');
        }

        if (_settingsChar != null && _settingsChar!.properties.notify) {
          await _settingsChar!.setNotifyValue(true);
          _log('cccd', 'FEE1 notify enabled for settings sync');
          final sub = _settingsChar!.onValueReceived.listen((data) {
            if (data.isEmpty) return;
            try {
              final parsed = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
              _receivedData.add(parsed);
            } catch (e) {
              _recordError('FEE1 parse error: $e');
            }
          });
          device.cancelWhenDisconnected(sub);
        }
      }
    }

    BluetoothService? ancsService;
    for (final service in services) {
      if (service.uuid == BleServiceConstants.ancsService) {
        ancsService = service;
        break;
      }
    }

    if (ancsService == null) {
      _recordError('ANCS service missing ${BleServiceConstants.rawAncsServiceUUID}');
      return;
    }

    _log(
      'ancs',
      'service found chars=${ancsService.characteristics.length}',
    );

    BluetoothCharacteristic? notificationSource;
    BluetoothCharacteristic? controlPoint;
    BluetoothCharacteristic? dataSource;

    for (final char in ancsService.characteristics) {
      final descriptors = char.descriptors
          .map((descriptor) => descriptor.descriptorUuid.toString().toUpperCase())
          .join(', ');
      _log(
        'ancs',
        'char=${char.uuid.toString().toUpperCase()} '
        'read=${char.properties.read} '
        'write=${char.properties.write} '
        'notify=${char.properties.notify} '
        'descriptors=[${descriptors.isEmpty ? 'none' : descriptors}]',
      );
      if (char.uuid == BleServiceConstants.ancsNotificationSourceChar) {
        notificationSource = char;
      } else if (char.uuid == BleServiceConstants.ancsControlPointChar) {
        controlPoint = char;
      } else if (char.uuid == BleServiceConstants.ancsDataSourceChar) {
        dataSource = char;
      }
    }

    if (notificationSource == null || controlPoint == null || dataSource == null) {
      final discovered = ancsService.characteristics
          .map((char) => char.uuid.toString().toUpperCase())
          .join(', ');
      _recordError(
        'ANCS characteristics missing '
        'ns=${notificationSource != null} '
        'cp=${controlPoint != null} '
        'ds=${dataSource != null} '
        'discovered=[$discovered]',
      );
      return;
    }

    _ancsControlPointChar = controlPoint;

    await _subscribeToNotify(
      device: device,
      characteristic: notificationSource,
      label: 'ANCS-NS',
      onSubscribed: () {
        _ancsNotificationSourceSubscribed = true;
        _emitDiagnostics();
      },
      onData: _handleAncsNotificationSource,
    );

    await _subscribeToNotify(
      device: device,
      characteristic: dataSource,
      label: 'ANCS-DS',
      onSubscribed: () {
        _ancsDataSourceSubscribed = true;
        _emitDiagnostics();
      },
      onData: _handleAncsDataSource,
    );

    _log('restore', 'ANCS active');
    if (feedReady) {
      _log('restore', 'Dual-channel ready');
    } else {
      _log('restore', 'ANCS-only ready (waiting for FEED availability)');
    }
  }

  Future<void> _requestMtu(BluetoothDevice device) async {
    _log('mtu', 'request start requested=512 mac=${device.remoteId.str}');
    try {
      await device.requestMtu(512);
      final mtu = await device.mtu.first;
      _currentMtu = mtu;
      _log('mtu', 'request success negotiated=$mtu');
      _emitDiagnostics();
    } catch (e) {
      _recordError('mtu request failed: $e');
    }
  }

  Future<void> _subscribeToNotify({
    required BluetoothDevice device,
    required BluetoothCharacteristic characteristic,
    required String label,
    required VoidCallback onSubscribed,
    required void Function(List<int> data) onData,
  }) async {
    final descriptors = characteristic.descriptors;
    final cccd = _findCccdDescriptor(characteristic);
    final descriptorList = descriptors
        .map((descriptor) => descriptor.descriptorUuid.toString().toUpperCase())
        .join(', ');

    _log(
      'cccd',
      '$label descriptorCheck hasCccd=${cccd != null} '
      'descriptors=[${descriptorList.isEmpty ? 'none' : descriptorList}]',
    );

    if (cccd == null) {
      final message = '$label missing CCCD ${BleServiceConstants.rawCccdUUID}';
      _recordError(message);
      throw StateError(message);
    }

    BmDescriptorData? descriptorEvent;
    Object? lastError;
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        final descriptorWrite = FlutterBluePlusPlatform.instance.onDescriptorWritten
            .where((event) => event.remoteId == device.remoteId)
            .where((event) => event.serviceUuid == characteristic.serviceUuid)
            .where((event) => event.characteristicUuid == characteristic.characteristicUuid)
            .where((event) => event.instanceId == characteristic.instanceId)
            .where((event) => event.descriptorUuid == BleServiceConstants.cccdDescriptor)
            .first;

        _log('cccd', '$label write attempt=$attempt payload=01 00');
        await characteristic.setNotifyValue(true);
        descriptorEvent = await descriptorWrite.timeout(
          const Duration(seconds: 15),
          onTimeout: () {
            throw TimeoutException('$label CCCD write timed out');
          },
        );

        _log(
          'cccd',
          '$label write result success=${descriptorEvent.success} '
          'errorCode=${descriptorEvent.errorCode} '
          'value=${WearBleLogger.hexPreview(descriptorEvent.value, maxBytes: 2)} '
          'isNotifying=${characteristic.isNotifying}',
        );
        break;
      } catch (e) {
        lastError = e;
        _log('cccd', '$label write failed attempt=$attempt error=$e');
        if (attempt < 3) {
          await Future.delayed(const Duration(milliseconds: 400));
        }
      }
    }

    if (descriptorEvent == null) {
      throw StateError('$label CCCD failed after retries: $lastError');
    }

    onSubscribed();

    final sub = characteristic.onValueReceived.listen(
      onData,
      onError: (Object error) {
        _recordError('$label notification stream error: $error');
      },
    );
    device.cancelWhenDisconnected(sub);
  }

  BluetoothDescriptor? _findCccdDescriptor(BluetoothCharacteristic characteristic) {
    for (final descriptor in characteristic.descriptors) {
      if (descriptor.descriptorUuid == BleServiceConstants.cccdDescriptor) {
        return descriptor;
      }
    }
    return null;
  }

  void _handleFee2Changed(List<int> data) {
    _lastLinkActivityAt = DateTime.now();
    _receivedCountFee2++;
    _lastFee2ReceivedAt = DateTime.now();
    _emitDiagnostics();

    _log(
      'notify',
      'FEE2 changed uuid=${BleServiceConstants.rawNotificationMirrorUUID} '
      'bytes=${data.length} hex=${WearBleLogger.hexPreview(data)}',
    );

    final expectedBytes = (_currentMtu ?? 23) - 3;
    if (data.length > expectedBytes) {
      _log(
        'notify',
        'FEE2 warning payload bytes=${data.length} exceeds mtuPayload=$expectedBytes',
      );
    }

    if (data.isEmpty) {
      _recordError('FEE2 empty payload');
      return;
    }

    String rawString;
    try {
      rawString = utf8.decode(data);
      _log('decode', 'FEE2 UTF-8 decode success');
    } catch (e) {
      _parseErrorCount++;
      rawString = utf8.decode(data, allowMalformed: true);
      _lastRawFee2 = rawString;
      _recordError('FEE2 UTF-8 decode failed: $e raw=$rawString');
      _emitFallbackNotification(rawString);
      return;
    }

    _lastRawFee2 = rawString;
    _emitDiagnostics();

    try {
      final parsed = jsonDecode(rawString) as Map<String, dynamic>;
      _log('decode', 'FEE2 JSON parse success keys=${parsed.keys.join(',')}');
      _receivedData.add({'_type': 'notification', ...parsed});
      final notification = PhoneNotification.fromJson(parsed);
      if (notification == null) {
        _parseErrorCount++;
        _recordError('FEE2 JSON parsed but notification model was null raw=$rawString');
        _emitFallbackNotification(rawString);
        return;
      }
      if (_isDuplicateNotification(notification)) {
        _log('dedupe', 'FEE2 skipped duplicate title=${notification.displayTitle}');
        return;
      }
      _log(
        'state',
        'notification model emitted title=${notification.displayTitle} '
        'timestamp=${notification.timestamp.toIso8601String()}',
      );
      _notificationController.add(notification);
    } catch (e) {
      _parseErrorCount++;
      _recordError('FEE2 JSON parse failed: $e raw=$rawString');
      _emitFallbackNotification(rawString);
    }
  }

  void _handleFee3Changed(List<int> data) {
    _lastLinkActivityAt = DateTime.now();
    final now = DateTime.now();
    final previousHeartbeatAt = _lastFee3ReceivedAt;
    _receivedCountFee3++;
    _lastFee3ReceivedAt = now;
    _emitDiagnostics();

    _log(
      'notify',
      'FEE3 changed uuid=${BleServiceConstants.rawHeartbeatUUID} '
      'bytes=${data.length} hex=${WearBleLogger.hexPreview(data)}',
    );

    if (data.length != 8) {
      _parseErrorCount++;
      _recordError('FEE3 invalid heartbeat length=${data.length} expected=8');
      return;
    }

    final byteData = ByteData.sublistView(Uint8List.fromList(data));
    final seconds = byteData.getInt64(0, Endian.little);
    final heartbeatAt = DateTime.fromMillisecondsSinceEpoch(
      seconds * 1000,
      isUtc: true,
    ).toLocal();
    final payloadAge = now.difference(heartbeatAt);
    final drift = previousHeartbeatAt == null
        ? null
        : now.difference(previousHeartbeatAt) - const Duration(seconds: 30);

    _log(
      'heartbeat',
      'received sentAt=${heartbeatAt.toIso8601String()} '
      'ageMs=${payloadAge.inMilliseconds} '
      'driftMs=${drift?.inMilliseconds ?? 0}',
    );
  }

  void _handleAncsNotificationSource(List<int> data) {
    _lastLinkActivityAt = DateTime.now();
    _ancsNotificationsReceived++;
    _lastAncsNotificationAt = DateTime.now();
    _emitDiagnostics();

    _log(
      'ancs-ns',
      'packet bytes=${data.length} hex=${WearBleLogger.hexPreview(data)}',
    );

    if (data.length < 8) {
      _ancsParseFailures++;
      _recordError('ANCS NS packet too short bytes=${data.length}');
      return;
    }

    final eventId = data[0];
    final categoryId = data[2];
    final uid = _readUint32Le(data, 4);
    _ancsUidCategory[uid] = categoryId;

    _log(
      'ancs-ns',
      'eventId=$eventId category=$categoryId uid=$uid',
    );

    final now = DateTime.now();
    final previous = _recentAncsUids[uid];
    if (previous != null && now.difference(previous) <= const Duration(seconds: 2)) {
      _log('ancs-ns', 'dedupe skip uid=$uid');
      return;
    }
    _recentAncsUids[uid] = now;

    _enqueueAncsAttributeRequest(uid);
    _trimRecentAncsUids(now);
  }

  void _enqueueAncsAttributeRequest(int uid) {
    _ancsUidQueue.add(uid);
    _maybeWriteNextAncsRequest();
  }

  Future<void> _maybeWriteNextAncsRequest() async {
    if (_ancsControlPointBusy) return;
    final controlPoint = _ancsControlPointChar;
    if (controlPoint == null) return;
    if (_ancsUidQueue.isEmpty) return;

    final uid = _ancsUidQueue.removeFirst();
    final payload = _buildGetNotificationAttributesRequest(uid);
    _ancsControlPointBusy = true;
    _activeAncsUid = uid;
    _ancsControlPointWrites++;
    _emitDiagnostics();

    _log(
      'ancs-cp',
      'write uid=$uid attrs=app,title,subtitle,message,date bytes=${payload.length}',
    );

    try {
      await controlPoint.write(payload, withoutResponse: false);
      _ancsResponseTimeout?.cancel();
      _ancsResponseTimeout = Timer(const Duration(seconds: 10), () {
        _ancsParseFailures++;
        _recordError('ANCS response timeout uid=$uid');
        _ancsControlPointBusy = false;
        _activeAncsUid = null;
        _ancsDataBuffer.clear();
        _emitDiagnostics();
        _maybeWriteNextAncsRequest();
      });
    } catch (e) {
      _ancsControlPointBusy = false;
      _activeAncsUid = null;
      _ancsParseFailures++;
      _recordError('ANCS control point write failed uid=$uid error=$e');
      _emitDiagnostics();
      _maybeWriteNextAncsRequest();
    }
  }

  List<int> _buildGetNotificationAttributesRequest(int uid) {
    // CommandID=0 (Get Notification Attributes)
    // Attributes requested: AppIdentifier(0), Title(1,80), Subtitle(2,80), Message(3,180), Date(5)
    final out = <int>[0, ..._uint32ToLe(uid), 0, 1, 80, 0, 2, 80, 0, 3, 180, 0, 5];
    return out;
  }

  void _handleAncsDataSource(List<int> data) {
    _lastLinkActivityAt = DateTime.now();
    _ancsDataFragments++;
    _lastAncsDataAt = DateTime.now();
    _emitDiagnostics();

    _log(
      'ancs-ds',
      'fragment bytes=${data.length} hex=${WearBleLogger.hexPreview(data)}',
    );

    _ancsDataBuffer.addAll(data);
    _tryParseAncsBuffer();
  }

  void _tryParseAncsBuffer() {
    while (true) {
      if (_ancsDataBuffer.length < 5) return;
      if (_ancsDataBuffer[0] != 0) {
        _ancsParseFailures++;
        _recordError('ANCS DS invalid commandId=${_ancsDataBuffer[0]}');
        _ancsDataBuffer.removeAt(0);
        continue;
      }

      var index = 5;
      final uid = _readUint32Le(_ancsDataBuffer, 1);
      if (_activeAncsUid != null && uid != _activeAncsUid) {
        _log('ancs-ds', 'uid mismatch active=$_activeAncsUid fragmentUid=$uid');
      }
      final attrs = <int, String>{};

      var incomplete = false;
      while (index < _ancsDataBuffer.length) {
        if (_ancsDataBuffer.length - index < 3) {
          incomplete = true;
          break;
        }
        final attrId = _ancsDataBuffer[index];
        final attrLen = _readUint16Le(_ancsDataBuffer, index + 1);
        if (_ancsDataBuffer.length - (index + 3) < attrLen) {
          incomplete = true;
          break;
        }
        final bytes = _ancsDataBuffer.sublist(index + 3, index + 3 + attrLen);
        attrs[attrId] = utf8.decode(bytes, allowMalformed: true);
        index += 3 + attrLen;
      }

      if (incomplete) {
        _log('ancs-ds', 'awaiting more fragments uid=$uid buffered=${_ancsDataBuffer.length}');
        return;
      }

      _ancsDataBuffer.removeRange(0, index);
      _onAncsAttributesComplete(uid, attrs);
    }
  }

  void _onAncsAttributesComplete(int uid, Map<int, String> attrs) {
    _ancsResponseTimeout?.cancel();
    _ancsControlPointBusy = false;
    _activeAncsUid = null;
    _emitDiagnostics();

    final appId = attrs[0] ?? 'ANCS';
    final title = attrs[1] ?? attrs[2] ?? appId;
    final subtitle = attrs[2];
    final message = attrs[3] ?? '';
    final dateRaw = attrs[5];
    final category = _ancsUidCategory[uid] ?? -1;

    _log(
      'ancs-ds',
      'parse success uid=$uid category=$category app=$appId title=${title.trim()}',
    );

    var mappedTitle = title;
    if (category == 1 && !title.toLowerCase().contains('call')) {
      mappedTitle = 'Incoming Call • $title';
    }

    final notification = PhoneNotification(
      title: mappedTitle,
      subtitle: subtitle,
      body: message,
      timestamp: _parseAncsDate(dateRaw),
      bundleId: appId,
    );

    if (!_isDuplicateNotification(notification)) {
      _receivedData.add({
        '_type': 'ancs',
        'uid': uid,
        'category': category,
        'appId': appId,
        'title': mappedTitle,
        'subtitle': subtitle,
        'body': message,
        'date': dateRaw,
      });
      _notificationController.add(notification);
      _log('state', 'ui insert success source=ANCS uid=$uid title=${notification.displayTitle}');
    }

    _maybeWriteNextAncsRequest();
  }

  DateTime _parseAncsDate(String? value) {
    if (value == null || value.isEmpty) return DateTime.now();
    // ANCS date format is commonly YYYYMMDDTHHMMSS.
    if (value.length >= 15) {
      try {
        final year = int.parse(value.substring(0, 4));
        final month = int.parse(value.substring(4, 6));
        final day = int.parse(value.substring(6, 8));
        final hour = int.parse(value.substring(9, 11));
        final minute = int.parse(value.substring(11, 13));
        final second = int.parse(value.substring(13, 15));
        return DateTime(year, month, day, hour, minute, second);
      } catch (_) {}
    }
    return DateTime.tryParse(value) ?? DateTime.now();
  }

  void _trimRecentAncsUids(DateTime now) {
    final stale = <int>[];
    _recentAncsUids.forEach((uid, timestamp) {
      if (now.difference(timestamp) > const Duration(minutes: 2)) {
        stale.add(uid);
      }
    });
    for (final uid in stale) {
      _recentAncsUids.remove(uid);
    }
  }

  int _readUint16Le(List<int> bytes, int offset) {
    return bytes[offset] | (bytes[offset + 1] << 8);
  }

  int _readUint32Le(List<int> bytes, int offset) {
    return bytes[offset] |
        (bytes[offset + 1] << 8) |
        (bytes[offset + 2] << 16) |
        (bytes[offset + 3] << 24);
  }

  List<int> _uint32ToLe(int value) {
    return [
      value & 0xFF,
      (value >> 8) & 0xFF,
      (value >> 16) & 0xFF,
      (value >> 24) & 0xFF,
    ];
  }

  void _setStatus(BleConnectionStatus status) {
    _status = status;
    _connectionStatus.add(status);
    _emitDiagnostics();
  }

  void _emitDevices() {
    _devicesController.add(_found.values.toList());
  }

  bool _isDuplicateNotification(PhoneNotification notification) {
    final now = DateTime.now();
    final key = '${notification.fingerprint}|${notification.timestamp.toIso8601String()}';
    final samePayload = _lastNotificationKey != null && _lastNotificationKey == key;
    final inWindow =
        _lastNotificationAt != null &&
        now.difference(_lastNotificationAt!) <= const Duration(seconds: 2);

    _lastNotificationKey = key;
    _lastNotificationAt = now;

    return samePayload && inWindow;
  }

  void _emitFallbackNotification(String rawString) {
    final notification = PhoneNotification(
      title: 'Raw Payload',
      body: rawString,
      timestamp: DateTime.now(),
    );
    if (_isDuplicateNotification(notification)) {
      _log('dedupe', 'fallback notification skipped duplicate');
      return;
    }
    _log('state', 'fallback notification emitted rawLength=${rawString.length}');
    _notificationController.add(notification);
  }

  void _clearConnectionState({required String reason}) {
    _connectedDevice = null;
    _settingsChar = null;
    _ancsControlPointChar = null;
    _hasSeenConnectedState = false;
    _fee2Subscribed = false;
    _fee3Subscribed = false;
    _ancsNotificationSourceSubscribed = false;
    _ancsDataSourceSubscribed = false;
    _currentMtu = null;
    _lastNotificationKey = null;
    _lastNotificationAt = null;
    _lastAncsNotificationAt = null;
    _lastAncsDataAt = null;
    _ancsResponseTimeout?.cancel();
    _ancsResponseTimeout = null;
    _ancsControlPointBusy = false;
    _activeAncsUid = null;
    _ancsDataBuffer.clear();
    _ancsUidQueue.clear();
    _ancsUidCategory.clear();
    _recentAncsUids.clear();
    _connectingSince = null;
    _connectingRemoteId = null;
    _connectedAt = null;
    _lastLinkActivityAt = null;
    _backgroundRestoredLogged = false;
    _lastDisconnectReason = reason;
    _emitDiagnostics();
  }

  void _recordError(String message) {
    _lastError = message;
    _log('error', message);
    _emitDiagnostics();
  }

  void _beginSession(String reason) {
    _sessionId = ++_sessionCounter;
    _log('session', 'start reason=$reason');
    _emitDiagnostics();
  }

  BleDebugSnapshot _snapshot() {
    return BleDebugSnapshot(
      sessionId: _sessionId,
      connectionStatus: _status,
      mtu: _currentMtu,
      fee2Subscribed: _fee2Subscribed,
      fee3Subscribed: _fee3Subscribed,
      ancsNotificationSourceSubscribed: _ancsNotificationSourceSubscribed,
      ancsDataSourceSubscribed: _ancsDataSourceSubscribed,
      lastFee2ReceivedAt: _lastFee2ReceivedAt,
      lastFee3ReceivedAt: _lastFee3ReceivedAt,
      lastAncsNotificationAt: _lastAncsNotificationAt,
      lastAncsDataAt: _lastAncsDataAt,
      lastRawFee2: _lastRawFee2,
      parseErrorCount: _parseErrorCount,
      receivedCountFee2: _receivedCountFee2,
      receivedCountFee3: _receivedCountFee3,
      ancsNotificationsReceived: _ancsNotificationsReceived,
      ancsParseFailures: _ancsParseFailures,
      ancsControlPointWrites: _ancsControlPointWrites,
      ancsDataFragments: _ancsDataFragments,
      reconnectCount: _reconnectCount,
      lastError: _lastError,
      lastDisconnectReason: _lastDisconnectReason,
    );
  }

  void _emitDiagnostics() {
    if (!_diagnosticsController.isClosed && _diagnosticsController.hasListener) {
      _diagnosticsController.add(_snapshot());
    }
  }

  void _log(String stage, String message) {
    WearBleLogger.log(stage, message, sessionId: _sessionId);
  }

  void dispose() {
    _backgroundWatchdogTimer?.cancel();
    _ancsResponseTimeout?.cancel();
    _connectionStateSub?.cancel();
    _devicesController.close();
    _connectionStatus.close();
    _receivedData.close();
    _notificationController.close();
    _diagnosticsController.close();
  }
}
