---
name: background-recovery
description: "Use when implementing persistent app behavior for BLE settings and auto-recovery across launches/resume, including restoring user preferences and restarting FEED advertising automatically."
---

# Background Recovery and Auto-Reconnect

## Purpose
Provide smooth recovery when app is reopened/resumed, with zero manual taps for reconnect setup.

## Current strategy
1. Persist user mode settings:
- `backgroundRunEnabled`
- `notificationTransportMode`
2. Restore these values on app initialize.
3. Observe app lifecycle and on `resumed`:
- refresh ANCS prerequisite status
- auto-restart FEED advertising if Bluetooth is on and FEED is off

## iOS platform caveat
- Force-closing from Recents terminates the app process.
- Third-party app BLE background work cannot be guaranteed after force-close.
- Recovery should be immediate on next app launch/resume.

## Files of interest
- `lib/ble/ble_peripheral_service.dart`
- `pubspec.yaml` (`shared_preferences`)

## Logging expectations
- Lifecycle events logged.
- Preference restoration logged.
- Auto-restart decision logged.
- FEED status summary logged after transitions.

## Validation checklist
- Relaunch app: prior mode settings restored.
- Resume app: FEED auto-restarts without user action.
- Background toggle off: FEED remains paused.
- Background toggle on: FEED resumes automatically.
