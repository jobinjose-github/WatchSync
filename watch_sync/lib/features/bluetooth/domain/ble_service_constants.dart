import 'package:flutter_blue_plus/flutter_blue_plus.dart';

/// Custom GATT service and characteristic UUIDs shared between
/// the Galaxy Watch (Central) and the iPhone companion app (Peripheral).
///
/// ── Canonical string values ───────────────────────────────────────────────
/// These raw strings are the single source of truth.
/// The iPhone companion app must use these EXACT strings for its GATT server.
/// Copy [rawServiceUUID], [rawSettingsSyncUUID], [rawNotificationMirrorUUID],
/// [rawHeartbeatUUID], and [advertName] verbatim into the iOS repo.
///
/// ── Production note ───────────────────────────────────────────────────────
/// When ready, extract the `raw*` constants into a shared Dart package
/// (e.g. `watch_sync_shared` hosted on git) and add it as a `git:` dependency
/// in both pubspec.yaml files. Neither app should import the other's BLE lib.
/// ──────────────────────────────────────────────────────────────────────────
class BleServiceConstants {
  const BleServiceConstants._();

  // ── Raw string constants — copy these into the iOS companion app ──────────

  /// Primary WatchSync GATT service UUID.
  /// The iPhone app must advertise this in its primary service list.
  static const String rawServiceUUID = '0000FEED-0000-1000-8000-00805F9B34FB';

  /// Settings sync characteristic UUID.
  /// Required properties on iPhone side: Read + Write + Notify.
  /// Payload: UTF-8 JSON — `Map&lt;String, dynamic&gt;`.
  static const String rawSettingsSyncUUID =
      '0000FEE1-0000-1000-8000-00805F9B34FB';

  /// Notification mirror characteristic UUID.
  /// Required properties on iPhone side: Read + Notify.
  /// Payload: UTF-8 JSON notification object.
  static const String rawNotificationMirrorUUID =
      '0000FEE2-0000-1000-8000-00805F9B34FB';

  /// Heartbeat characteristic UUID.
  /// Required properties on iPhone side: Read + Notify.
  /// Payload: Unix timestamp as 8-byte little-endian int64.
  /// iPhone must send a notify every 30 seconds while connected.
  static const String rawHeartbeatUUID = '0000FEE3-0000-1000-8000-00805F9B34FB';

  /// BLE advertisement name. Watch scan filters by this name AND [rawServiceUUID].
  static const String advertName = 'WatchSync-iPhone';

  /// Client Characteristic Configuration Descriptor UUID.
  static const String rawCccdUUID = '00002902-0000-1000-8000-00805F9B34FB';

    // ── ANCS channel (iOS system notifications) ──────────────────────────────

    /// Apple Notification Center Service UUID.
    static const String rawAncsServiceUUID =
      '7905F431-B5CE-4E99-A40F-4B1E122D00D0';

    /// ANCS Notification Source characteristic (notify).
    static const String rawAncsNotificationSourceUUID =
      '9FBF120D-6301-42D9-8C58-25E699A21DBD';

    /// ANCS Control Point characteristic (write).
    static const String rawAncsControlPointUUID =
      '69D1D8F3-45E1-49A8-9821-9BBDFDAAD9D9';

    /// ANCS Data Source characteristic (notify).
    static const String rawAncsDataSourceUUID =
      '22EAC6E9-24D6-4BB5-BE44-B36ACE7C7BFB';

  // ── Typed Guid wrappers — watch app internal use only ────────────────────

  /// Primary WatchSync GATT service.
  static final Guid watchSyncService = Guid(rawServiceUUID);

  /// Settings sync characteristic (read / write / notify).
  static final Guid settingsSyncChar = Guid(rawSettingsSyncUUID);

  /// Notification mirror characteristic (read / notify).
  static final Guid notificationMirrorChar = Guid(rawNotificationMirrorUUID);

  /// Heartbeat / ping characteristic (read / notify).
  static final Guid heartbeatChar = Guid(rawHeartbeatUUID);

  /// ANCS service.
  static final Guid ancsService = Guid(rawAncsServiceUUID);

  /// ANCS Notification Source characteristic.
  static final Guid ancsNotificationSourceChar =
      Guid(rawAncsNotificationSourceUUID);

  /// ANCS Control Point characteristic.
  static final Guid ancsControlPointChar = Guid(rawAncsControlPointUUID);

  /// ANCS Data Source characteristic.
  static final Guid ancsDataSourceChar = Guid(rawAncsDataSourceUUID);

  /// CCCD descriptor used to enable notifications.
  static final Guid cccdDescriptor = Guid(rawCccdUUID);
}
