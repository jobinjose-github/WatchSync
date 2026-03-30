---
name: bluetooth
description: "Use when implementing or debugging WatchSync custom BLE peripheral connectivity on iOS (FEED/FEE1/FEE2/FEE3), subscriber tracking, advertising behavior, heartbeat, or reconnect logic."
---

# Bluetooth (WatchSync Custom BLE)

## Purpose
Implement and maintain the custom WatchSync BLE channel between iPhone (Peripheral) and watch (Central).

## Contract
- Service UUID: `0000FEED-0000-1000-8000-00805F9B34FB`
- Settings char (FEE1): `0000FEE1-0000-1000-8000-00805F9B34FB` (Read + Write + Notify)
- Notification mirror char (FEE2): `0000FEE2-0000-1000-8000-00805F9B34FB` (Read + Notify)
- Heartbeat char (FEE3): `0000FEE3-0000-1000-8000-00805F9B34FB` (Read + Notify)
- Advertised name: `WatchSync-iPhone`

## Key implementation points
1. Keep single characteristic instances and use those same instances for notify.
2. Always include FEED service UUID in advertisement packet.
3. Normalize UUID keys when tracking subscribers to avoid casing mismatch bugs.
4. Maintain subscriber map by characteristic UUID and central UUID.
5. Heartbeat should run only while at least one central is connected/subscribed.
6. Use robust logs with `WatchSync [iOS]` prefix for state and notify path visibility.

## Data formats
- FEE1 and FEE2 payloads: UTF-8 JSON.
- FEE3 payload: 8-byte little-endian int64 unix seconds.

## Files of interest
- `lib/ble/ble_constants.dart`
- `lib/ble/ble_peripheral_service.dart`
- `lib/screens/bluetooth_status_screen.dart`

## Validation checklist
- FEED advertising starts when Bluetooth is powered on.
- Watch can discover FEED and subscribe to FEE2/FEE3.
- FEE2 notify succeeds with non-zero subscribers.
- Heartbeat updates every 30s while connected.
