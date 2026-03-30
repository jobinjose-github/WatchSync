package com.jobin.watch_sync

import io.flutter.embedding.android.FlutterActivity

/**
 * Uses the persistent Flutter engine created by WatchSyncApplication so the
 * engine (and BleRepository) outlives this Activity.  Swiping the app from the
 * Wear OS task switcher destroys the Activity but leaves the engine running
 * inside the WatchKeepAliveService process.
 */
class MainActivity : FlutterActivity() {
    override fun getCachedEngineId(): String = WatchSyncApplication.ENGINE_ID
}
