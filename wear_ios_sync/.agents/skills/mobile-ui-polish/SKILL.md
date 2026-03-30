---
name: mobile-ui-polish
description: "Use when refining WatchSync UI for production quality: cleaner cards, less debug noise, responsive layout, smoother motion, and clear user-facing copy."
---

# Mobile UI Polish

## Purpose
Keep home/status experience minimal, clear, and pleasant while preserving advanced tooling.

## Principles
1. Surface only user-critical states by default.
2. Hide diagnostics behind debug mode or collapsed sections.
3. Prefer concise, non-technical labels in main flow.
4. Use responsive controls (`Wrap`, `Expanded`, `AnimatedCrossFade`) to avoid overflow.
5. Keep advanced settings available but unobtrusive.

## Current pattern in app
- Top-level summary card for connection and notification mode.
- Core control cards in simple sequence.
- Advanced notification controls collapsed by default.
- Notification log optional, toggled from app bar.

## Files of interest
- `lib/main.dart`
- `lib/screens/home_screen.dart`
- `lib/screens/bluetooth_status_screen.dart`

## Validation checklist
- No overflow on small iPhone widths.
- Main screen readable at a glance.
- Debug text mostly hidden in release-like flow.
- Status messages clearly distinguish ANCS vs App Bridge modes.
