---
name: ancs-notifications
description: "Use when designing notification delivery for iPhone->watch where realtime notifications/calls must continue even when the iOS app is closed; prioritize ANCS and avoid app-level mirroring assumptions."
---

# ANCS Notifications (Production Path)

## Purpose
Use ANCS as the primary strategy for iPhone-wide notification and call delivery to watch.

## Rules
1. Do not rely on iOS app APIs to read third-party app notifications.
2. ANCS is watch-side/system-accessory path; app-bridge mirroring is secondary/test-only.
3. Preserve dual-channel model:
- ANCS for iPhone-wide notifications/calls.
- FEED for app-owned settings/heartbeat/data.

## iOS app alignment
- Expose ANCS prerequisite status to UI/logs (auth, readiness summaries).
- Keep app-level notification forwarding optional and clearly labeled test mode.

## Files of interest
- `lib/services/notification_service.dart`
- `lib/ble/ble_peripheral_service.dart`
- `lib/screens/home_screen.dart`
- `ios/Runner/SceneDelegate.swift`
- `ios/Runner/AppDelegate.swift`

## UX guidance
- Default mode should be ANCS-first for production reliability.
- Explain to users that ANCS path supports notifications when app is closed.
- Keep advanced bridge/test options hidden or collapsed by default.

## Validation checklist
- ANCS mode shown active in UI.
- App bridge disabled by default.
- Watch receives iPhone notifications in ANCS path.
- FEED features continue to work independently.
