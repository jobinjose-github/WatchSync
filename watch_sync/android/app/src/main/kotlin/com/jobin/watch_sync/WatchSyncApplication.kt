package com.jobin.watch_sync

import android.app.Application
import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.GeneratedPluginRegistrant

/**
 * Owns the single, persistent Flutter engine for the lifetime of the app process.
 *
 * Placing the engine here (rather than in FlutterActivity) ensures it is never
 * destroyed when the watch UI task is swiped away.  The WatchKeepAliveService
 * holds the foreground notification that keeps the OS process alive, so the
 * engine—and the BleRepository running inside it—continue running and can
 * reconnect autonomously without any UI present.
 */
class WatchSyncApplication : Application() {

    companion object {
        const val ENGINE_ID = "watch_sync_main"
        private const val TAG = "WatchSync [WEAR]"
        private const val CHANNEL_KEEP_ALIVE = "com.jobin.watch_sync/keep_alive"
    }

    override fun onCreate() {
        super.onCreate()

        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(this)
        loader.ensureInitializationComplete(this, null)

        val engine = FlutterEngine(this)
        GeneratedPluginRegistrant.registerWith(engine)

        // Register the keep-alive channel before executing the Dart entrypoint so
        // the handler is already in place when Dart calls it from main().
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL_KEEP_ALIVE)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startKeepAlive" -> {
                        if (!canStartConnectedDeviceFgs()) {
                            val message = "Missing BLE runtime permission for keep-alive service"
                            Log.w(TAG, message)
                            result.error("MISSING_PERMISSION", message, null)
                            return@setMethodCallHandler
                        }
                        val intent = Intent(this, WatchKeepAliveService::class.java)
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(intent)
                            } else {
                                startService(intent)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            Log.e(TAG, "startKeepAlive failed", e)
                            result.error("START_FAILED", e.message, null)
                        }
                    }
                    "stopKeepAlive" -> {
                        stopService(Intent(this, WatchKeepAliveService::class.java))
                        result.success(true)
                    }
                    "isKeepAliveRunning" -> {
                        result.success(WatchKeepAliveService.isRunning)
                    }
                    else -> result.notImplemented()
                }
            }

        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault()
        )

        FlutterEngineCache.getInstance().put(ENGINE_ID, engine)
        Log.i(TAG, "persistent flutter engine started engineId=$ENGINE_ID")
    }

    private fun canStartConnectedDeviceFgs(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return true
        }

        val hasConnect = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.BLUETOOTH_CONNECT
        ) == PackageManager.PERMISSION_GRANTED

        val hasScan = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.BLUETOOTH_SCAN
        ) == PackageManager.PERMISSION_GRANTED

        val hasAdvertise = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.BLUETOOTH_ADVERTISE
        ) == PackageManager.PERMISSION_GRANTED

        return hasConnect || hasScan || hasAdvertise
    }
}
