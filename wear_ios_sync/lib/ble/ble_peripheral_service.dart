import 'dart:async';
import 'dart:convert';

import 'package:bluetooth_low_energy/bluetooth_low_energy.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/notification_service.dart';
import 'ble_constants.dart';

/// The logical connection state from the iPhone's peripheral perspective.
enum WatchSyncStatus {
  /// Bluetooth is off or unavailable.
  off,

  /// Advertising and waiting for the watch to connect.
  advertising,

  /// At least one central (the watch) has subscribed to a characteristic.
  connected,
}

enum NotificationTransportMode {
  ancsPrimary,
  appBridge,
}

enum FeedLifecycleState {
  uninitialized,
  waitingBluetoothOn,
  publishingServices,
  advertising,
  error,
}

/// Singleton ChangeNotifier that owns the [PeripheralManager] and exposes
/// BLE state to the UI.
///
/// Lifecycle:
///   1. Call [initialize] once from [main] after [WidgetsFlutterBinding].
///   2. Dispose is called automatically when the app is removed from scope.
class BlePeripheralService extends ChangeNotifier with WidgetsBindingObserver {
  BlePeripheralService._();
  static final BlePeripheralService instance = BlePeripheralService._();

  static const _prefsBackgroundRunKey = 'watchsync.background_run_enabled';
  static const _prefsTransportModeKey = 'watchsync.notification_transport_mode';

  // ---------------------------------------------------------------------------
  // Private BLE objects
  // ---------------------------------------------------------------------------

  final PeripheralManager _manager = PeripheralManager();

  late final GATTCharacteristic _settingsSyncChar;
  late final GATTCharacteristic _notificationMirrorChar;
  late final GATTCharacteristic _heartbeatChar;

  // Stream subscriptions – kept so we can cancel on dispose.
  StreamSubscription<BluetoothLowEnergyStateChangedEventArgs>? _stateSub;
  StreamSubscription<GATTCharacteristicReadRequestedEventArgs>? _readSub;
  StreamSubscription<GATTCharacteristicWriteRequestedEventArgs>? _writeSub;
  StreamSubscription<GATTCharacteristicNotifyStateChangedEventArgs>?
      _notifyStateSub;
  StreamSubscription<NotificationInfo>? _notificationSub;

  // ---------------------------------------------------------------------------
  // State visible to the UI
  // ---------------------------------------------------------------------------

  WatchSyncStatus _status = WatchSyncStatus.off;
  WatchSyncStatus get status => _status;

  BluetoothLowEnergyState _bleState = BluetoothLowEnergyState.unknown;
  BluetoothLowEnergyState get bleState => _bleState;

  DateTime? _lastHeartbeatSent;
  DateTime? get lastHeartbeatSent => _lastHeartbeatSent;

  DateTime? _lastMirrorAttemptAt;
  DateTime? get lastMirrorAttemptAt => _lastMirrorAttemptAt;

  int _mirrorNotifySuccessCount = 0;
  int get mirrorNotifySuccessCount => _mirrorNotifySuccessCount;

  int _mirrorNotifyFailureCount = 0;
  int get mirrorNotifyFailureCount => _mirrorNotifyFailureCount;

  String? _lastMirrorPayloadPreview;
  String? get lastMirrorPayloadPreview => _lastMirrorPayloadPreview;

  String? _lastMirrorError;
  String? get lastMirrorError => _lastMirrorError;

  String _ancsStatusSummary = 'ANCS status unknown';
  String get ancsStatusSummary => _ancsStatusSummary;

  String _feedStatusSummary = 'FEED status unknown';
  String get feedStatusSummary => _feedStatusSummary;

  FeedLifecycleState _feedLifecycleState = FeedLifecycleState.uninitialized;
  FeedLifecycleState get feedLifecycleState => _feedLifecycleState;

  Map<String, dynamic> _currentSettings = {};
  Map<String, dynamic> get currentSettings => Map.unmodifiable(_currentSettings);

  /// All centrals currently subscribed to at least one characteristic.
  Set<Central> get connectedCentrals {
    final all = <Central>{};
    for (final entry in _subscribers.values) {
      all.addAll(entry.values);
    }
    return all;
  }

    int get notificationMirrorSubscriberCount =>
      (_subscribers[_uuidKey(kNotificationMirrorUUID)] ?? {}).length;

    int get heartbeatSubscriberCount =>
      (_subscribers[_uuidKey(kHeartbeatCharUUID)] ?? {}).length;

    int get settingsSubscriberCount =>
      (_subscribers[_uuidKey(kSettingsSyncCharUUID)] ?? {}).length;

  // ---------------------------------------------------------------------------
  // Private state
  // ---------------------------------------------------------------------------

  // charUuidString -> { centralUuidString -> Central }
  final Map<String, Map<String, Central>> _subscribers = {};

  Timer? _heartbeatTimer;
  Timer? _recoveryWatchdogTimer;
  final List<Timer> _recoveryBurstTimers = [];
  bool _initialized = false;
  bool _backgroundRunEnabled = true;
  NotificationTransportMode _notificationTransportMode =
      NotificationTransportMode.ancsPrimary;
  SharedPreferences? _prefs;
  bool _servicesPublished = false;
  bool _advertisingActive = false;
  bool _startOperationInFlight = false;
  bool _restartQueued = false;
  bool _foregroundWatchdogEnabled = true;
  String? _lastFeedError;
  DateTime? _lastFeedRecoveryAt;

  bool get backgroundRunEnabled => _backgroundRunEnabled;
  NotificationTransportMode get notificationTransportMode =>
      _notificationTransportMode;

  // ---------------------------------------------------------------------------
  // Public interface
  // ---------------------------------------------------------------------------

  /// Must be called once before the first frame.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    WidgetsBinding.instance.addObserver(this);

    _prefs = await SharedPreferences.getInstance();
    await _restorePreferences();

    _buildCharacteristics();

    _log(
      'initialize(): managerState=$_bleState '
      'service=$kWatchSyncServiceUUID '
      'chars=[$kSettingsSyncCharUUID,$kNotificationMirrorUUID,$kHeartbeatCharUUID] '
      'advName=$kAdvertisementName',
    );

    _bleState = _manager.state;
    _feedLifecycleState = _bleState == BluetoothLowEnergyState.poweredOn
      ? FeedLifecycleState.publishingServices
      : FeedLifecycleState.waitingBluetoothOn;
    _stateSub = _manager.stateChanged.listen(_onBleStateChanged);
    _readSub = _manager.characteristicReadRequested.listen(_handleRead);
    _writeSub = _manager.characteristicWriteRequested.listen(_handleWrite);
    _notifyStateSub =
        _manager.characteristicNotifyStateChanged.listen(_handleNotifyState);

    _setWatchdogEnabled(true);

    if (_backgroundRunEnabled &&
        _manager.state == BluetoothLowEnergyState.poweredOn) {
      await _ensurePeripheralReady(
        reason: 'initialize',
        forceRestart: true,
      );
      _scheduleRecoveryBurst('initialize');
    }

    // Bring up notification bridge after FEED is already advertising so
    // BLE discoverServices() can succeed immediately after app relaunch.
    await NotificationService.instance.initialize();
    _updateStatusSummary();
    _notificationSub =
        NotificationService.instance.onNotificationReceived.listen(
      (notification) => _onNotificationReceived(notification),
      onError: (e) => debugPrint(
        'BlePeripheralService: Error in notification stream: $e',
      ),
    );
  }

  Future<void> setBackgroundRunEnabled(bool enabled) async {
    if (_backgroundRunEnabled == enabled) return;
    _backgroundRunEnabled = enabled;
    await _prefs?.setBool(_prefsBackgroundRunKey, enabled);

    _log('setBackgroundRunEnabled(): enabled=$enabled');

    if (enabled) {
      _setWatchdogEnabled(true);
      if (_bleState == BluetoothLowEnergyState.poweredOn) {
        await _ensurePeripheralReady(
          reason: 'background-run-enabled',
          forceRestart: true,
        );
        _scheduleRecoveryBurst('background-run-enabled');
      }
    } else {
      _setWatchdogEnabled(false);
      _cancelRecoveryBurst();
      await _stopPeripheral();
    }

    _updateStatusSummary();
    notifyListeners();
  }

  Future<void> setNotificationTransportMode(
      NotificationTransportMode mode) async {
    if (_notificationTransportMode == mode) return;

    _notificationTransportMode = mode;
    await _prefs?.setString(_prefsTransportModeKey, mode.name);
    _log('setNotificationTransportMode(): mode=$mode');

    if (mode == NotificationTransportMode.appBridge) {
      await NotificationService.instance.requestPermission();
    }

    _updateStatusSummary();
    notifyListeners();
  }

  Future<void> _restorePreferences() async {
    final backgroundEnabled = _prefs?.getBool(_prefsBackgroundRunKey);
    final transportRaw = _prefs?.getString(_prefsTransportModeKey);

    if (backgroundEnabled != null) {
      _backgroundRunEnabled = backgroundEnabled;
    }

    if (transportRaw != null) {
      _notificationTransportMode = NotificationTransportMode.values.firstWhere(
        (mode) => mode.name == transportRaw,
        orElse: () => NotificationTransportMode.ancsPrimary,
      );
    }

    _log(
      'restorePreferences(): '
      'backgroundRunEnabled=$_backgroundRunEnabled '
      'notificationTransportMode=$_notificationTransportMode',
    );
  }

  Future<void> refreshAncsPrerequisiteStatus() async {
    await NotificationService.instance.refreshAuthorizationStatus();
    _updateStatusSummary();
    notifyListeners();
  }

  /// Send updated settings to all subscribed watch centrals via notify.
  Future<void> notifySettingsChanged(Map<String, dynamic> settings) async {
    _currentSettings = settings;
    final bytes = _encodeJson(settings);
    await _notifyAll(
      kSettingsSyncCharUUID,
      _settingsSyncChar,
      bytes,
      context: 'settings-sync',
    );
    notifyListeners();
  }

  /// Forward an iOS notification to the watch (stub – full impl requires
  /// UserNotifications entitlement).
  Future<void> sendNotificationMirror(Map<String, dynamic> notification) async {
    if (_notificationTransportMode != NotificationTransportMode.appBridge) {
      _lastMirrorError =
          'Skipped: ANCS mode active. iPhone-wide notifications should arrive via ANCS on watch.';
      _log('sendNotificationMirror(): skipped in ANCS mode');
      notifyListeners();
      return;
    }

    final enrichedNotification = _enrichNotificationPayload(notification);
    _lastMirrorAttemptAt = DateTime.now();
    _lastMirrorPayloadPreview = _jsonPreview(enrichedNotification);

    final bytes = _encodeJson(enrichedNotification);
    _log(
      'sendNotificationMirror(): bytes=${bytes.length} '
      'subscribers=$notificationMirrorSubscriberCount '
      'payload=$_lastMirrorPayloadPreview',
    );

    final stats = await _notifyAll(
      kNotificationMirrorUUID,
      _notificationMirrorChar,
      bytes,
      context: 'notification-mirror',
    );

    _mirrorNotifySuccessCount += stats.sent;
    if (stats.failed > 0 || stats.attempted == 0) {
      _mirrorNotifyFailureCount += (stats.failed > 0 ? stats.failed : 1);
      if (stats.attempted == 0) {
        _lastMirrorError =
            'No FEE2 subscribers. Watch must enable notifications on FEE2.';
      }
    }
    notifyListeners();
  }

  /// Called when a new iOS notification arrives. Forwards it to the watch
  /// if it's connected.
  Future<void> _onNotificationReceived(NotificationInfo notification) async {
    _log('onNotificationReceived(): $notification');
    if (_notificationTransportMode != NotificationTransportMode.appBridge) {
      _log('onNotificationReceived(): ignored in ANCS mode');
      return;
    }
    await sendNotificationMirror(notification.toJson());
  }

  Map<String, dynamic> _enrichNotificationPayload(
    Map<String, dynamic> payload,
  ) {
    final enriched = Map<String, dynamic>.from(payload);

    final bundleIdRaw = enriched['bundleId'];
    final bundleId = bundleIdRaw == null ? null : bundleIdRaw.toString().trim();
    final appNameRaw = enriched['appName'];
    final existingAppName = appNameRaw == null ? '' : appNameRaw.toString().trim();

    if (existingAppName.isNotEmpty) {
      return enriched;
    }

    enriched['appName'] = _resolveAppName(bundleId: bundleId);
    return enriched;
  }

  String _resolveAppName({String? bundleId}) {
    if (bundleId == null || bundleId.isEmpty) {
      return '';
    }

    const curatedNames = <String, String>{
      'com.apple.mobilesms': 'Messages',
      'in.ipstox.app': 'Upstox',
    };

    final key = bundleId.toLowerCase();
    final curated = curatedNames[key];
    if (curated != null) {
      return curated;
    }

    final parts = bundleId.split('.').where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty) {
      return '';
    }

    String candidate = parts.last;
    if (candidate.toLowerCase() == 'app' && parts.length >= 2) {
      candidate = parts[parts.length - 2];
    }

    if (candidate.isEmpty) {
      return '';
    }

    return '${candidate[0].toUpperCase()}${candidate.substring(1)}';
  }

  // ---------------------------------------------------------------------------
  // Setup
  // ---------------------------------------------------------------------------

  void _buildCharacteristics() {
    _settingsSyncChar = GATTCharacteristic.mutable(
      uuid: UUID.fromString(kSettingsSyncCharUUID),
      properties: [
        GATTCharacteristicProperty.read,
        GATTCharacteristicProperty.write,
        GATTCharacteristicProperty.notify,
      ],
      permissions: [
        GATTCharacteristicPermission.read,
        GATTCharacteristicPermission.write,
      ],
      descriptors: [],
    );

    _notificationMirrorChar = GATTCharacteristic.mutable(
      uuid: UUID.fromString(kNotificationMirrorUUID),
      properties: [
        GATTCharacteristicProperty.read,
        GATTCharacteristicProperty.notify,
      ],
      permissions: [
        GATTCharacteristicPermission.read,
      ],
      descriptors: [],
    );

    _heartbeatChar = GATTCharacteristic.mutable(
      uuid: UUID.fromString(kHeartbeatCharUUID),
      properties: [
        GATTCharacteristicProperty.read,
        GATTCharacteristicProperty.notify,
      ],
      permissions: [
        GATTCharacteristicPermission.read,
      ],
      descriptors: [],
    );
  }

  Future<void> _ensurePeripheralReady({
    required String reason,
    bool forceRestart = false,
  }) async {
    if (!_backgroundRunEnabled) {
      _log('ensurePeripheralReady($reason): skipped, background run disabled');
      return;
    }

    if (_bleState != BluetoothLowEnergyState.poweredOn) {
      _feedLifecycleState = FeedLifecycleState.waitingBluetoothOn;
      _log('ensurePeripheralReady($reason): waiting for Bluetooth poweredOn');
      _updateStatusSummary();
      notifyListeners();
      return;
    }

    final alreadyHealthy = _servicesPublished &&
        (_advertisingActive || connectedCentrals.isNotEmpty) &&
        _feedLifecycleState != FeedLifecycleState.error;

    if (!forceRestart && alreadyHealthy) {
      _log('ensurePeripheralReady($reason): FEED already healthy, skipping restart');
      return;
    }

    if (_startOperationInFlight) {
      _restartQueued = true;
      _log('ensurePeripheralReady($reason): start already in flight, queueing restart');
      return;
    }

    _startOperationInFlight = true;
    _feedLifecycleState = FeedLifecycleState.publishingServices;
    _lastFeedError = null;
    _updateStatusSummary();
    notifyListeners();

    try {
      _log('ensurePeripheralReady($reason): restarting FEED stack force=$forceRestart');
      await _resetPeripheralStack(reason);

      final service = GATTService(
        uuid: UUID.fromString(kWatchSyncServiceUUID),
        isPrimary: true,
        includedServices: [],
        characteristics: [
          _settingsSyncChar,
          _notificationMirrorChar,
          _heartbeatChar,
        ],
      );

      await _manager.addService(service);
      _servicesPublished = true;
      _log('ensurePeripheralReady($reason): service added uuid=$kWatchSyncServiceUUID');

      await _manager.startAdvertising(
        Advertisement(
          name: kAdvertisementName,
          serviceUUIDs: [UUID.fromString(kWatchSyncServiceUUID)],
        ),
      );
      _advertisingActive = true;
      _lastFeedRecoveryAt = DateTime.now();

      _log(
        'ensurePeripheralReady($reason): advertising started '
        'name=$kAdvertisementName serviceUUID=$kWatchSyncServiceUUID',
      );

      _status = WatchSyncStatus.advertising;
      _feedLifecycleState = FeedLifecycleState.advertising;
      _updateStatusSummary();
      notifyListeners();
    } catch (e) {
      _servicesPublished = false;
      _advertisingActive = false;
      _feedLifecycleState = FeedLifecycleState.error;
      _lastFeedError = '$reason: $e';
      _log('ensurePeripheralReady($reason) error: $e');
      _updateStatusSummary();
      notifyListeners();
    } finally {
      _startOperationInFlight = false;

      if (_restartQueued) {
        _restartQueued = false;
        unawaited(
          _ensurePeripheralReady(
            reason: 'queued-restart',
            forceRestart: true,
          ),
        );
      }
    }
  }

  // ---------------------------------------------------------------------------
  // BLE state change
  // ---------------------------------------------------------------------------

  void _onBleStateChanged(BluetoothLowEnergyStateChangedEventArgs args) {
    final prev = _bleState;
    _bleState = args.state;
    _log('onBleStateChanged(): $prev -> ${args.state}');
    if (args.state == BluetoothLowEnergyState.poweredOn) {
      if (!_backgroundRunEnabled) {
        _status = WatchSyncStatus.off;
        _feedLifecycleState = FeedLifecycleState.uninitialized;
        _updateStatusSummary();
        notifyListeners();
        return;
      }
      unawaited(
        _ensurePeripheralReady(
          reason: 'bluetooth-powered-on',
          forceRestart: true,
        ),
      );
    } else {
      _status = WatchSyncStatus.off;
      _feedLifecycleState = FeedLifecycleState.waitingBluetoothOn;
      _servicesPublished = false;
      _advertisingActive = false;
      _stopHeartbeat();
      _subscribers.clear();
      _log('onBleStateChanged(): cleared subscribers and stopped heartbeat');
      _updateStatusSummary();
      notifyListeners();
    }
  }

  Future<void> _stopPeripheral() async {
    _log('stopPeripheral(): stopping advertising and clearing session state');
    _stopHeartbeat();
    _subscribers.clear();
    _servicesPublished = false;
    _advertisingActive = false;
    _feedLifecycleState = FeedLifecycleState.uninitialized;

    try {
      await _manager.stopAdvertising();
    } catch (e) {
      _log('stopPeripheral() stopAdvertising error: $e');
    }

    try {
      await _manager.removeAllServices();
    } catch (e) {
      _log('stopPeripheral() removeAllServices error: $e');
    }

    _status = WatchSyncStatus.off;
    _updateStatusSummary();
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _log('didChangeAppLifecycleState(): $state');

    if (state == AppLifecycleState.resumed) {
      _foregroundWatchdogEnabled = true;
      _setWatchdogEnabled(true);
      unawaited(refreshAncsPrerequisiteStatus());
      unawaited(
        _ensurePeripheralReady(
          reason: 'app-resumed',
          forceRestart: _status != WatchSyncStatus.connected,
        ),
      );
      _scheduleRecoveryBurst('app-resumed');
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _foregroundWatchdogEnabled = false;
      _setWatchdogEnabled(false);
      _cancelRecoveryBurst();
    }
  }

  // ---------------------------------------------------------------------------
  // GATT read handler
  // ---------------------------------------------------------------------------

  void _handleRead(GATTCharacteristicReadRequestedEventArgs args) {
    final charUuid = args.characteristic.uuid;
    _log('handleRead(): char=${_shortUuid(charUuid.toString())}');

    if (charUuid == UUID.fromString(kSettingsSyncCharUUID)) {
      _manager.respondReadRequestWithValue(
        args.request,
        value: _encodeJson(_currentSettings),
      );
    } else if (charUuid == UUID.fromString(kNotificationMirrorUUID)) {
      _manager.respondReadRequestWithValue(
        args.request,
        value: _encodeJson({}),
      );
    } else if (charUuid == UUID.fromString(kHeartbeatCharUUID)) {
      _manager.respondReadRequestWithValue(
        args.request,
        value: _encodeTimestamp(),
      );
    } else {
      _manager.respondReadRequestWithError(
        args.request,
        error: GATTError.requestNotSupported,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // GATT write handler (settings sync only)
  // ---------------------------------------------------------------------------

  void _handleWrite(GATTCharacteristicWriteRequestedEventArgs args) {
    final charUuid = args.characteristic.uuid;
    _log(
      'handleWrite(): char=${_shortUuid(charUuid.toString())} '
      'bytes=${args.request.value.length}',
    );

    if (charUuid == UUID.fromString(kSettingsSyncCharUUID)) {
      try {
        final decoded = jsonDecode(utf8.decode(args.request.value));
        if (decoded is Map<String, dynamic>) {
          _currentSettings = decoded;
          _log('handleWrite(): applied settings keys=${decoded.keys.toList()}');
          _manager.respondWriteRequest(args.request);
          notifyListeners();
        } else {
          _manager.respondWriteRequestWithError(
            args.request,
            error: GATTError.invalidAttributeValueLength,
          );
        }
      } catch (_) {
        _log('handleWrite(): invalid JSON payload for settings write');
        _manager.respondWriteRequestWithError(
          args.request,
          error: GATTError.invalidAttributeValueLength,
        );
      }
    } else {
      _manager.respondWriteRequestWithError(
        args.request,
        error: GATTError.writeNotPermitted,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Notify state (CCCD) handler — used to detect connect / disconnect
  // ---------------------------------------------------------------------------

  void _handleNotifyState(
      GATTCharacteristicNotifyStateChangedEventArgs args) {
    final rawCharUuid = args.characteristic.uuid.toString();
    final charKey = _uuidKey(rawCharUuid);
    final centralKey = args.central.uuid.toString();

    _subscribers.putIfAbsent(charKey, () => {});

    if (args.state) {
      _subscribers[charKey]![centralKey] = args.central;
    } else {
      _subscribers[charKey]!.remove(centralKey);
    }

    _log(
      'handleNotifyState(): '
      'central=${_shortUuid(centralKey)} '
      'charRaw=${_shortUuid(rawCharUuid)} '
      'charNorm=${_shortUuid(charKey)} '
      'subscribed=${args.state} '
      'fee2Subs=$notificationMirrorSubscriberCount '
      'fee3Subs=$heartbeatSubscriberCount '
      'settingsSubs=$settingsSubscriberCount',
    );

    final isConnected = connectedCentrals.isNotEmpty;
    final wasConnected = _status == WatchSyncStatus.connected;

    if (isConnected && !wasConnected) {
      _status = WatchSyncStatus.connected;
      _feedLifecycleState = FeedLifecycleState.advertising;
      _advertisingActive = true;
      _servicesPublished = true;
      _startHeartbeat();
    } else if (!isConnected && wasConnected) {
      _status = WatchSyncStatus.advertising;
      _advertisingActive = true;
      _stopHeartbeat();
    }

    final isHeartbeatChar = charKey == _uuidKey(kHeartbeatCharUUID);
    if (isHeartbeatChar && args.state && _heartbeatTimer == null) {
      _log('handleNotifyState(): FEE3 subscribed, heartbeat starting immediately');
      _startHeartbeat();
    }

    if (isHeartbeatChar && !args.state && heartbeatSubscriberCount == 0) {
      _log('handleNotifyState(): FEE3 has no subscribers, heartbeat stopping');
      _stopHeartbeat();
    }

    _updateStatusSummary();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Heartbeat
  // ---------------------------------------------------------------------------

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _log('startHeartbeat(): starting periodic ${kHeartbeatInterval.inSeconds}s');
    _sendHeartbeat(); // immediate on connect
    _heartbeatTimer =
        Timer.periodic(kHeartbeatInterval, (_) => _sendHeartbeat());
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _log('stopHeartbeat(): stopped');
  }

  Future<void> _sendHeartbeat() async {
    final value = _encodeTimestamp();
    _lastHeartbeatSent = DateTime.now();
    final stats = await _notifyAll(
      kHeartbeatCharUUID,
      _heartbeatChar,
      value,
      context: 'heartbeat',
    );
    _log(
      'sendHeartbeat(): bytes=${value.length} attempted=${stats.attempted} '
      'sent=${stats.sent} failed=${stats.failed}',
    );
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  Future<_NotifyStats> _notifyAll(
    String charUuidStr,
    GATTCharacteristic characteristic,
    Uint8List value,
    {required String context}
  ) async {
    final key = _uuidKey(charUuidStr);
    final subs = _subscribers[key] ?? {};
    var sent = 0;
    var failed = 0;

    _log(
      'notifyAll($context): char=${_shortUuid(charUuidStr)} '
      'charNorm=${_shortUuid(key)} '
      'subscribers=${subs.length} bytes=${value.length} '
      'hex=${_hexPreview(value)}',
    );

    for (final central in subs.values) {
      try {
        await _manager.notifyCharacteristic(
          central,
          characteristic,
          value: value,
        );
        sent += 1;
        _log(
          'notifyAll($context): success central=${_shortUuid(central.uuid.toString())}',
        );
      } catch (e) {
        failed += 1;
        _lastMirrorError = '$context notify error: $e';
        _log(
          'notifyAll($context) error central=${_shortUuid(central.uuid.toString())}: $e',
        );
      }
    }

    return _NotifyStats(attempted: subs.length, sent: sent, failed: failed);
  }

  Uint8List _encodeJson(Map<String, dynamic> map) {
    return Uint8List.fromList(utf8.encode(jsonEncode(map)));
  }

  Uint8List _encodeTimestamp() {
    final seconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final buf = ByteData(8);
    buf.setInt64(0, seconds, Endian.little);
    return buf.buffer.asUint8List();
  }

  String _jsonPreview(Map<String, dynamic> payload) {
    final raw = jsonEncode(payload);
    if (raw.length <= 140) return raw;
    return '${raw.substring(0, 140)}...';
  }

  String _hexPreview(Uint8List value) {
    const maxBytes = 20;
    final view = value.length > maxBytes ? value.sublist(0, maxBytes) : value;
    final hex = view
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join(' ');
    if (value.length > maxBytes) {
      return '$hex ...';
    }
    return hex;
  }

  String _shortUuid(String uuid) {
    if (uuid.length < 8) return uuid;
    return uuid.substring(0, 8);
  }

  String _uuidKey(String uuid) {
    return uuid.trim().toLowerCase();
  }

  Future<void> _resetPeripheralStack(String reason) async {
    _log('resetPeripheralStack($reason): stopAdvertising -> removeAllServices');
    _stopHeartbeat();
    _subscribers.clear();

    try {
      await _manager.stopAdvertising();
    } catch (e) {
      _log('resetPeripheralStack($reason) stopAdvertising error: $e');
    }

    try {
      await _manager.removeAllServices();
    } catch (e) {
      _log('resetPeripheralStack($reason) removeAllServices error: $e');
    }

    _servicesPublished = false;
    _advertisingActive = false;
    _status = WatchSyncStatus.off;
  }

  void _setWatchdogEnabled(bool enabled) {
    if (enabled) {
      if (_recoveryWatchdogTimer != null) return;
      _recoveryWatchdogTimer = Timer.periodic(
        const Duration(seconds: 4),
        (_) => _runRecoveryWatchdog(),
      );
      _log('watchdog: started');
    } else {
      _recoveryWatchdogTimer?.cancel();
      _recoveryWatchdogTimer = null;
      _log('watchdog: stopped');
    }
  }

  void _scheduleRecoveryBurst(String reason) {
    _cancelRecoveryBurst();

    if (!_backgroundRunEnabled ||
        _bleState != BluetoothLowEnergyState.poweredOn) {
      _log('recoveryBurst($reason): skipped backgroundEnabled=$_backgroundRunEnabled state=$_bleState');
      return;
    }

    const delays = <Duration>[
      Duration.zero,
      Duration(seconds: 2),
      Duration(seconds: 5),
    ];

    for (final delay in delays) {
      _recoveryBurstTimers.add(
        Timer(delay, () {
          _log('recoveryBurst($reason): tick=${delay.inSeconds}s');
          unawaited(
            _ensurePeripheralReady(
              reason: 'recovery-burst-$reason-${delay.inSeconds}s',
              forceRestart: false,
            ),
          );
        }),
      );
    }
  }

  void _cancelRecoveryBurst() {
    for (final timer in _recoveryBurstTimers) {
      timer.cancel();
    }
    _recoveryBurstTimers.clear();
  }

  void _runRecoveryWatchdog() {
    if (!_foregroundWatchdogEnabled || !_backgroundRunEnabled) {
      return;
    }

    if (_bleState != BluetoothLowEnergyState.poweredOn) {
      _log('watchdog: Bluetooth not poweredOn, skipping');
      return;
    }

    final shouldRecover = !_servicesPublished ||
        (!_advertisingActive && connectedCentrals.isEmpty) ||
        _feedLifecycleState == FeedLifecycleState.error ||
        _status == WatchSyncStatus.off;

    if (!shouldRecover) {
      _log(
        'watchdog: FEED healthy '
        'services=$_servicesPublished advertising=$_advertisingActive status=$_status',
      );
      return;
    }

    _log(
      'watchdog: unhealthy FEED detected '
      'services=$_servicesPublished advertising=$_advertisingActive '
      'status=$_status lifecycle=$_feedLifecycleState',
    );
    unawaited(
      _ensurePeripheralReady(
        reason: 'watchdog',
        forceRestart: true,
      ),
    );
  }

  void _log(String message) {
    debugPrint('WatchSync [iOS] $message');
  }

  void _updateStatusSummary() {
    if (!_backgroundRunEnabled) {
      _feedStatusSummary =
          'FEED paused by user (background run disabled in app).';

      final auth = NotificationService.instance.authStatus;
      final reason = switch (auth) {
        NotificationAuthStatus.authorized => 'authorized',
        NotificationAuthStatus.provisional => 'provisional authorization',
        NotificationAuthStatus.ephemeral => 'ephemeral authorization',
        NotificationAuthStatus.denied =>
          'notification permission denied on iPhone',
        NotificationAuthStatus.notDetermined =>
          'notification permission not granted yet',
        NotificationAuthStatus.unknown => 'notification auth status unknown',
      };

      _ancsStatusSummary =
          'ANCS is system-level and independent of this toggle ($reason).';
      _log('statusSummary: $_feedStatusSummary | $_ancsStatusSummary');
      return;
    }

    final feedReady =
        _bleState == BluetoothLowEnergyState.poweredOn &&
        (_status == WatchSyncStatus.advertising ||
            _status == WatchSyncStatus.connected);

    _feedStatusSummary = feedReady
      ? 'FEED ready (lifecycle=$_feedLifecycleState, state=$_bleState, mode=$_status, adv=$_advertisingActive, subs FEE2=$notificationMirrorSubscriberCount FEE3=$heartbeatSubscriberCount${_lastFeedRecoveryAt != null ? ', lastRecovery=' + _lastFeedRecoveryAt!.toIso8601String() : ''})'
      : 'FEED not ready (lifecycle=$_feedLifecycleState, state=$_bleState, mode=$_status, adv=$_advertisingActive${_lastFeedError != null ? ', error=' + _lastFeedError! : ''})';

    final auth = NotificationService.instance.authStatus;
    final ancsReady = NotificationService.instance.isAuthorized;
    final reason = switch (auth) {
      NotificationAuthStatus.authorized => 'authorized',
      NotificationAuthStatus.provisional => 'provisional authorization',
      NotificationAuthStatus.ephemeral => 'ephemeral authorization',
      NotificationAuthStatus.denied =>
        'notification permission denied on iPhone',
      NotificationAuthStatus.notDetermined =>
        'notification permission not granted yet',
      NotificationAuthStatus.unknown => 'notification auth status unknown',
    };

    _ancsStatusSummary = ancsReady
        ? 'ANCS prerequisites likely available ($reason). Ensure watch is paired/trusted in iOS Bluetooth settings.'
        : 'ANCS not available ($reason). ANCS to watch will be blocked until resolved.';

    if (_notificationTransportMode == NotificationTransportMode.ancsPrimary) {
      _ancsStatusSummary =
          'ANCS mode active. Realtime iPhone notifications/calls should come directly to watch even if app is closed. $reason.';
    } else {
      _ancsStatusSummary =
          'App Bridge mode active. Notifications are forwarded only while iOS app process is running. $reason.';
    }

    _log('statusSummary: $_feedStatusSummary | $_ancsStatusSummary');
  }

  // ---------------------------------------------------------------------------
  // Dispose
  // ---------------------------------------------------------------------------

  @override
  void dispose() {
    _log('dispose(): stopping peripheral service');
    WidgetsBinding.instance.removeObserver(this);
    _setWatchdogEnabled(false);
    _cancelRecoveryBurst();
    _stopHeartbeat();
    _stateSub?.cancel();
    _readSub?.cancel();
    _writeSub?.cancel();
    _notifyStateSub?.cancel();
    _notificationSub?.cancel();
    NotificationService.instance.dispose();
    _manager.stopAdvertising().ignore();
    super.dispose();
  }
}

class _NotifyStats {
  final int attempted;
  final int sent;
  final int failed;

  const _NotifyStats({
    required this.attempted,
    required this.sent,
    required this.failed,
  });
}
