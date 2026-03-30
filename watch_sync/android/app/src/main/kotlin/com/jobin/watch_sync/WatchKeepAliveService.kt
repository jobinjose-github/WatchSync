package com.jobin.watch_sync

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

class WatchKeepAliveService : Service() {
    private val tag = "WatchSync [WEAR]"

    override fun onCreate() {
        super.onCreate()
        if (!canRunConnectedDeviceForegroundService()) {
            Log.w(tag, "KeepAliveService missing BLE permission; stopping self")
            setKeepAlivePrefEnabled(false)
            isRunning = false
            stopSelf()
            return
        }

        createChannel()
        try {
            startForeground(NOTIFICATION_ID, buildNotification())
            isRunning = true
            Log.i(tag, "KeepAliveService onCreate")
        } catch (securityException: SecurityException) {
            Log.e(tag, "KeepAliveService startForeground failed", securityException)
            setKeepAlivePrefEnabled(false)
            isRunning = false
            stopSelf()
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        isRunning = true
        Log.i(tag, "KeepAliveService onStartCommand")
        cancelRestartAlarm()
        return START_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        Log.i(tag, "KeepAliveService onDestroy")
        cancelRestartAlarm()
        super.onDestroy()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Keep service and app host alive even if task is swiped away.
        Log.i(tag, "KeepAliveService onTaskRemoved -> scheduling restart alarm")
        scheduleRestartAlarm()
        super.onTaskRemoved(rootIntent)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = CHANNEL_DESCRIPTION
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            1001,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("WatchSync Running")
            .setContentText("Keeping iPhone link active")
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .build()
    }

    private fun scheduleRestartAlarm() {
        Log.i(tag, "KeepAliveService scheduleRestartAlarm")
        val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val restartIntent = Intent(this, WatchKeepAliveRestartReceiver::class.java)
        val pendingIntent = PendingIntent.getBroadcast(
            this,
            1901,
            restartIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val triggerAtMs = SystemClock.elapsedRealtime() + 1500L
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                // Avoid exact alarms here: many devices require special permission and
                // will throw SecurityException on task-removal path.
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.ELAPSED_REALTIME_WAKEUP,
                    triggerAtMs,
                    pendingIntent
                )
            } else {
                alarmManager.set(
                    AlarmManager.ELAPSED_REALTIME_WAKEUP,
                    triggerAtMs,
                    pendingIntent
                )
            }
        } catch (securityException: SecurityException) {
            Log.e(tag, "KeepAliveService alarm schedule failed", securityException)
        }
    }

    private fun cancelRestartAlarm() {
        Log.i(tag, "KeepAliveService cancelRestartAlarm")
        val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val restartIntent = Intent(this, WatchKeepAliveRestartReceiver::class.java)
        val pendingIntent = PendingIntent.getBroadcast(
            this,
            1901,
            restartIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        alarmManager.cancel(pendingIntent)
    }

    private fun canRunConnectedDeviceForegroundService(): Boolean {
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

    private fun setKeepAlivePrefEnabled(enabled: Boolean) {
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        prefs.edit()
            .putBoolean("flutter.watch.keep_alive.enabled", enabled)
            .putBoolean("watch.keep_alive.enabled", enabled)
            .apply()
    }

    companion object {
        const val CHANNEL_ID = "watch_sync_keepalive"
        const val CHANNEL_NAME = "WatchSync Keep Alive"
        const val CHANNEL_DESCRIPTION = "Keeps BLE sync alive in background"
        const val NOTIFICATION_ID = 1401

        @Volatile
        var isRunning: Boolean = false
    }
}