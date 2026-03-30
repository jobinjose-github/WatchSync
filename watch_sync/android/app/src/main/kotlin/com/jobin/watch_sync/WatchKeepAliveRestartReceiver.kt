package com.jobin.watch_sync

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat

class WatchKeepAliveRestartReceiver : BroadcastReceiver() {
    private val tag = "WatchSync [WEAR]"

    override fun onReceive(context: Context, intent: Intent?) {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val keepAliveEnabled =
            prefs.getBoolean("flutter.watch.keep_alive.enabled", false) ||
                prefs.getBoolean("watch.keep_alive.enabled", false)
        Log.i(tag, "RestartReceiver onReceive keepAliveEnabled=$keepAliveEnabled")
        if (!keepAliveEnabled) {
            Log.i(tag, "RestartReceiver skipping restart because keepAlive disabled")
            return
        }

        if (!hasConnectedDeviceRuntimePermission(context)) {
            Log.w(tag, "RestartReceiver missing BLE runtime permission; clearing keepAlive flag")
            prefs.edit()
                .putBoolean("flutter.watch.keep_alive.enabled", false)
                .putBoolean("watch.keep_alive.enabled", false)
                .apply()
            return
        }

        // Ensure foreground service comes back first.
        val serviceIntent = Intent(context, WatchKeepAliveService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(serviceIntent)
        } else {
            context.startService(serviceIntent)
        }
        Log.i(tag, "RestartReceiver requested KeepAliveService start")
    }

    private fun hasConnectedDeviceRuntimePermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return true
        }

        val hasConnect = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.BLUETOOTH_CONNECT
        ) == PackageManager.PERMISSION_GRANTED

        val hasScan = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.BLUETOOTH_SCAN
        ) == PackageManager.PERMISSION_GRANTED

        val hasAdvertise = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.BLUETOOTH_ADVERTISE
        ) == PackageManager.PERMISSION_GRANTED

        return hasConnect || hasScan || hasAdvertise
    }
}