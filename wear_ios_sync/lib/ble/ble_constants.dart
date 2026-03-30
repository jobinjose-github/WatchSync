// IMPORTANT: These UUIDs must match exactly what is defined in the Galaxy
// Watch 4 companion app. Update them here if the watch app uses different values.

/// The primary WatchSync GATT service UUID.
/// The watch scans for peripherals advertising this service UUID.
const String kWatchSyncServiceUUID = '0000FEED-0000-1000-8000-00805F9B34FB';

/// Settings Sync characteristic — Read + Write + Notify.
/// Payload: UTF-8 JSON `Map<String, dynamic>`.
/// Bidirectional: watch writes settings to phone; phone notifies watch of changes.
const String kSettingsSyncCharUUID = '0000FEE1-0000-1000-8000-00805F9B34FB';

/// Notification Mirror characteristic — Read + Notify.
/// Payload: UTF-8 JSON object representing a notification.
/// Direction: phone → watch only.
const String kNotificationMirrorUUID = '0000FEE2-0000-1000-8000-00805F9B34FB';

/// Heartbeat characteristic — Read + Notify.
/// Payload: Unix timestamp as 8-byte little-endian int64.
/// Direction: phone → watch every 30 seconds while connected.
const String kHeartbeatCharUUID = '0000FEE3-0000-1000-8000-00805F9B34FB';

/// BLE advertisement name. Watch scan filter matches on this name AND [kWatchSyncServiceUUID].
const String kAdvertisementName = 'WatchSync-iPhone';

/// How often the phone sends a heartbeat notification to the watch.
const Duration kHeartbeatInterval = Duration(seconds: 30);
