package com.example.muslim_adhkar

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import java.util.Calendar
import java.util.Locale

class AdhanKeepAliveService : Service() {

    companion object {
        private const val TAG = "AdhanKeepAliveService"
        private const val CHANNEL_ID = "adhan_next_prayer_persistent_v1"
        private const val NOTIFICATION_ID = 7350

        const val ACTION_START_OR_REFRESH =
            "com.example.muslim_adhkar.KEEP_ALIVE_REFRESH"
        const val ACTION_STOP_KEEP_ALIVE =
            "com.example.muslim_adhkar.KEEP_ALIVE_STOP"

        @Volatile
        var isRunningNow: Boolean = false
            private set

        @Volatile
        private var lastSyncCheckMs: Long = 0L

        fun isServiceDeclared(context: Context): Boolean {
            return try {
                val intent = Intent(context, AdhanKeepAliveService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    context.packageManager.resolveService(
                        intent,
                        PackageManager.ResolveInfoFlags.of(0L)
                    ) != null
                } else {
                    @Suppress("DEPRECATION")
                    context.packageManager.resolveService(intent, 0) != null
                }
            } catch (_: Exception) {
                false
            }
        }

        fun syncState(context: Context) {
            val appCtx = context.applicationContext
            if (!isServiceDeclared(appCtx)) return

            val shouldRun = AdhanScheduler.isMasterEnabled(appCtx) &&
                AdhanScheduler.isKeepAliveEnabled(appCtx) &&
                AdhanScheduler.loadPrayers(appCtx).size == AdhanScheduler.FIVE_PRAYERS.size

            if (shouldRun) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                    ContextCompat.checkSelfPermission(
                        appCtx,
                        Manifest.permission.POST_NOTIFICATIONS
                    ) != PackageManager.PERMISSION_GRANTED
                ) {
                    return
                }
                val intent = Intent(appCtx, AdhanKeepAliveService::class.java).apply {
                    action = ACTION_START_OR_REFRESH
                }
                try {
                    ContextCompat.startForegroundService(appCtx, intent)
                } catch (e: Exception) {
                    Log.w(TAG, "Cannot start keep-alive service right now: ${e.message}")
                }
            } else {
                stop(appCtx)
            }
        }

        fun refreshIfRunning(context: Context) {
            if (!isRunningNow) return
            syncState(context)
        }

        fun stop(context: Context) {
            val appCtx = context.applicationContext
            if (!isServiceDeclared(appCtx)) {
                isRunningNow = false
                return
            }
            try {
                appCtx.stopService(Intent(appCtx, AdhanKeepAliveService::class.java))
            } catch (_: Exception) {
            }
            isRunningNow = false
        }
    }

    private var tickReceiver: BroadcastReceiver? = null
    private var lastNotificationText: String = ""

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        registerSystemWatchers()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP_KEEP_ALIVE ||
            !AdhanScheduler.isMasterEnabled(this) ||
            !AdhanScheduler.isKeepAliveEnabled(this)
        ) {
            stopSelfCleanly()
            return START_NOT_STICKY
        }

        createNotificationChannel()
        val notification = buildNextPrayerNotification()

        val started = try {
            if (Build.VERSION.SDK_INT >= 34) {
                val specialUseType = try {
                    ServiceInfo::class.java
                        .getField("FOREGROUND_SERVICE_TYPE_SPECIAL_USE")
                        .getInt(null)
                } catch (_: Exception) {
                    0
                }
                if (specialUseType != 0) {
                    startForeground(NOTIFICATION_ID, notification, specialUseType)
                } else {
                    startForeground(NOTIFICATION_ID, notification)
                }
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            true
        } catch (e: Exception) {
            try {
                startForeground(NOTIFICATION_ID, notification)
                true
            } catch (_: Exception) {
                Log.w(TAG, "KeepAlive startForeground blocked: ${e.message}")
                false
            }
        }

        if (!started) {
            stopSelfCleanly()
            return START_NOT_STICKY
        }

        isRunningNow = true
        checkDuePrayerSafetyNet()
        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        try {
            if (AdhanScheduler.isMasterEnabled(this)) {
                val am = getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                val restoreIntent = Intent(this, AdhanAlarmReceiver::class.java).apply {
                    action = AdhanAlarmReceiver.ACTION_RESTORE_AFTER_SWIPE
                    addFlags(Intent.FLAG_RECEIVER_FOREGROUND or Intent.FLAG_INCLUDE_STOPPED_PACKAGES)
                }
                val pi = PendingIntent.getBroadcast(
                    this,
                    7355,
                    restoreIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                val triggerAt = SystemClock.elapsedRealtime() + 1500L
                if (am != null) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        am.setExactAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, triggerAt, pi)
                    } else {
                        am.set(AlarmManager.ELAPSED_REALTIME_WAKEUP, triggerAt, pi)
                    }
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun stopSelfCleanly() {
        isRunningNow = false
        try {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        } catch (_: Exception) {
        }
        stopSelf()
    }

    private fun registerSystemWatchers() {
        unregisterSystemWatchers()
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context?, intent: Intent?) {
                if (!AdhanScheduler.isMasterEnabled(this@AdhanKeepAliveService) ||
                    !AdhanScheduler.isKeepAliveEnabled(this@AdhanKeepAliveService)
                ) {
                    stopSelfCleanly()
                    return
                }
                when (intent?.action) {
                    Intent.ACTION_DATE_CHANGED,
                    Intent.ACTION_TIME_CHANGED,
                    Intent.ACTION_TIMEZONE_CHANGED -> {
                        AdhanScheduler.rescheduleSavedAsync(applicationContext, force = true)
                    }
                }
                updateNotificationIfNeeded()
                checkDuePrayerSafetyNet()
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_TIME_TICK)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
            addAction(Intent.ACTION_DATE_CHANGED)
            addAction(Intent.ACTION_TIME_CHANGED)
            addAction(Intent.ACTION_TIMEZONE_CHANGED)
        }
        try {
            ContextCompat.registerReceiver(
                this,
                receiver,
                filter,
                ContextCompat.RECEIVER_NOT_EXPORTED
            )
            tickReceiver = receiver
        } catch (_: Exception) {
        }
    }

    private fun unregisterSystemWatchers() {
        tickReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: Exception) {
            }
            tickReceiver = null
        }
    }

    private fun checkDuePrayerSafetyNet() {
        val nowMs = System.currentTimeMillis()
        if ((nowMs - lastSyncCheckMs) < 15_000L) return
        lastSyncCheckMs = nowMs

        if (!AdhanScheduler.isMasterEnabled(this)) return
        val now = Calendar.getInstance()
        val nowTotalMin = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
        val todayPrayers = AdhanScheduler.loadPrayersForDate(this, now)

        for (prayer in todayPrayers) {
            if (!AdhanScheduler.isPrayerEnabled(this, prayer.name)) continue
            val prayerTotalMin = prayer.hour * 60 + prayer.minute
            val diffMin = nowTotalMin - prayerTotalMin
            if (diffMin in 0..2) {
                val formatted = String.format(Locale.US, "%02d:%02d", prayer.hour, prayer.minute)
                if (!AdhanPlaybackService.isSlotRecentlyTriggered(this, prayer.name, formatted)) {
                    Log.w(TAG, "KeepAlive safety-net firing ${prayer.name} ($formatted, diff=${diffMin}m)")
                    AdhanAlarmReceiver.triggerFromKeepAlive(this, prayer.name, prayer.hour, prayer.minute)
                }
                break
            }
        }
    }

    private fun computeNextPrayerSummary(): Pair<String, String> {
        val now = Calendar.getInstance()
        val nowTotalMin = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
        val todayPrayers = AdhanScheduler.loadPrayersForDate(this, now)
            .filter { AdhanScheduler.isPrayerEnabled(this, it.name) }

        val nextToday = todayPrayers
            .filter { (it.hour * 60 + it.minute) > nowTotalMin }
            .minByOrNull { it.hour * 60 + it.minute }

        val target = if (nextToday != null) {
            nextToday
        } else {
            val tomorrow = (now.clone() as Calendar).apply { add(Calendar.DAY_OF_YEAR, 1) }
            AdhanScheduler.loadPrayersForDate(this, tomorrow)
                .firstOrNull { AdhanScheduler.isPrayerEnabled(this, it.name) }
        }

        if (target == null) {
            return "تنبيهات الأذان مفعّلة" to "الأذان يعمل في الخلفية"
        }

        val timeFormatted = formatArabic12h(target.hour, target.minute)
        var diffMin = (target.hour * 60 + target.minute) - nowTotalMin
        if (diffMin <= 0) diffMin += 1440
        val h = diffMin / 60
        val m = diffMin % 60
        val remainText = when {
            h > 0 && m > 0 -> "بعد $h س و $m د"
            h > 0 -> "بعد $h ساعة"
            else -> "بعد $m دقيقة"
        }
        return "الصلاة القادمة: ${target.name} ($timeFormatted)" to
            "متبقي $remainText • منبهات الأذان نشطة"
    }

    private fun formatArabic12h(hour24: Int, minute: Int): String {
        val period = if (hour24 < 12) "ص" else "م"
        val h12 = when {
            hour24 == 0 -> 12
            hour24 > 12 -> hour24 - 12
            else -> hour24
        }
        return String.format(Locale.US, "%d:%02d %s", h12, minute, period)
    }

    private fun updateNotificationIfNeeded() {
        try {
            val (title, body) = computeNextPrayerSummary()
            val sig = "$title|$body"
            if (sig == lastNotificationText) return
            lastNotificationText = sig
            val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIFICATION_ID, buildNextPrayerNotification(title, body))
        } catch (_: Exception) {
        }
    }

    private fun buildNextPrayerNotification(
        customTitle: String? = null,
        customBody: String? = null
    ): Notification {
        val (title, body) = if (customTitle != null && customBody != null) {
            customTitle to customBody
        } else {
            computeNextPrayerSummary()
        }
        lastNotificationText = "$title|$body"

        val openPending = packageManager.getLaunchIntentForPackage(packageName)?.let {
            it.addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            )
            PendingIntent.getActivity(
                this,
                7351,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setOngoing(true)
            .setSilent(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .apply {
                if (openPending != null) setContentIntent(openPending)
            }
            .build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            val channel = NotificationChannel(
                CHANNEL_ID,
                "متابعة الصلاة القادمة (للهواتف المقيّدة)",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "إشعار صامت يحافظ على دقة الأذان في هواتف شاومي وأوبو وفيفو وهواوي"
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            nm.createNotificationChannel(channel)
        }
    }

    override fun onDestroy() {
        isRunningNow = false
        unregisterSystemWatchers()
        super.onDestroy()
    }
}
