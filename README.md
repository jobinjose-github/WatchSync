# WatchSync

WatchSync is a two-app Flutter project for mirroring iPhone notifications to a Wear OS watch over BLE.

## What’s included

- `watch_sync/` — Wear OS companion app
- `wear_ios_sync/` — iPhone companion app that advertises BLE services

## Features

### Wear OS app

- Scan for nearby iPhone companions
- Connect, disconnect, and reconnect to a saved device
- Check connection health
- Mirror iPhone notifications on the watch
- Keep the watch app alive in the background on Android

### iPhone companion app

- Advertise a BLE GATT service for the watch
- Forward notifications to the watch
- Support notification transport via ANCS or app bridge mode
- Run in the background when enabled
- Show Bluetooth and connected-central status

## Project structure

```text
watch_sync/      Wear OS Flutter app
wear_ios_sync/   iPhone Flutter app
```

## Notes

- Both apps are Flutter projects with their own `README.md`, `pubspec.yaml`, and platform folders.
- iPhone notification forwarding requires the relevant notification permission on device.
