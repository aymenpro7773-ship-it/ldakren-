package com.example.muslim_adhkar

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.RingtoneManager
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import org.json.JSONArray

class AdhanAlarmReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_DISMISS_ALERT = "com.example.muslim_adhkar.DISMISS_ADHAN_ALERT"
        const val ACTION_TRIGGER_PLAY_ADHAN = "com.example.muslim_adhkar.TRIGGER_PLAY_ADHAN_FROM_NOTIF"
        private const val ALERT_CHANNEL_ID = "adhan_alert_actions_v2"
        private const val ALERT_NOTIFICATION_ID = 7302
        private const val MASTER_KEY = "flutter.azkari_adhan_master_enabled_v1"
        private const val AUDIO_KEY = "flutter.azkari_adhan_audio_enabled_v1"
        private const val DISABLED_KEY = "flutter.azkari_adhan_disabled_prayers_v1"
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_DISMISS_ALERT) {
            (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .cancel(ALERT_NOTIFICATION_ID)
            AdhanPlaybackService.stopActiveInstance()
            DhikrOverlayService.hideActiveOverlay()
            return
        }

        val prayerName = intent.getStringExtra("prayer_name") ?: "الصلاة"
        val prayerTime = intent.getStringExtra("prayer_time") ?: ""
        val prayerIndex = intent.getIntExtra("prayer_index", -1)

        if (intent.action == ACTION_TRIGGER_PLAY_ADHAN) {
            val serviceIntent = Intent(context, AdhanPlaybackService::class.java).apply {
                action = AdhanPlaybackService.ACTION_PLAY
                putExtra(AdhanPlaybackService.EXTRA_PRAYER_NAME, prayerName)
                putExtra(AdhanPlaybackService.EXTRA_PRAYER_TIME, prayerTime)
            }
            try {
                ContextCompat.startForegroundService(context, serviceIntent)
            } catch (_: Exception) {
                try { context.startService(serviceIntent) } catch (_: Exception) {}
            }
            return
        }

        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val wakeLock = try {
            pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "azkari:adhan_receiver")?.apply {
                setReferenceCounted(false)
                acquire(10_000L)
            }
        } catch (_: Exception) {
            null
        }

        try {
            val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            if (!prefs.getBoolean(MASTER_KEY, true)) return
            if (isPrayerDisabled(prefs.getString(DISABLED_KEY, null), prayerName)) {
                if (prayerIndex in 0..4) AdhanScheduler.scheduleNextDay(context, prayerIndex)
                return
            }

            if (!AdhanPlaybackService.claimPrayerSlotIfFresh(context, prayerName, prayerTime)) {
                if (prayerIndex in 0..4) AdhanScheduler.scheduleNextDay(context, prayerIndex)
                return
            }

            val soundEnabled = prefs.getBoolean(AUDIO_KEY, true)
            if (soundEnabled) {
                val serviceIntent = Intent(context, AdhanPlaybackService::class.java).apply {
                    action = AdhanPlaybackService.ACTION_PLAY
                    putExtra(AdhanPlaybackService.EXTRA_PRAYER_NAME, prayerName)
                    putExtra(AdhanPlaybackService.EXTRA_PRAYER_TIME, prayerTime)
                }
                try {
                    ContextCompat.startForegroundService(context, serviceIntent)
                } catch (_: Exception) {
                    showSilentPrayerNotification(context, prayerName, prayerTime, offerPlayButton = true)
                }
            } else {
                showSilentPrayerNotification(context, prayerName, prayerTime, offerPlayButton = false)
            }

            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context)) {
                val overlayIntent = Intent(
                    context,
                    DhikrOverlayService::class.java
                ).apply {
                    action = DhikrOverlayService.ACTION_SHOW
                    putExtra(
                        "title",
                        if (prayerTime.isNotEmpty()) "أذان $prayerName ($prayerTime)" else "أذان $prayerName"
                    )
                    putExtra(
                        "body",
                        "حَيَّ عَلَى الصَّلَاةِ • حَيَّ عَلَى الْفَلَاحِ\nاستعد للصلاة واغتنم أجر الوقت والذكر."
                    )
                    putExtra("isAdhan", true)
                    putExtra("prayerName", prayerName)
                    putExtra("prayerTime", prayerTime)
                    putExtra("iconShapeName", "مسجد")
                    putExtra("placement", "أعلى الشاشة")
                    putExtra("shapeIndex", 1)
                }
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        context.startForegroundService(overlayIntent)
                    } else {
                        context.startService(overlayIntent)
                    }
                } catch (_: Exception) {
                }
            }

            if (prayerIndex in 0..4) {
                AdhanScheduler.scheduleNextDay(
                    context,
                    prayerIndex
                )
            }
        } catch (e: Exception) {
            Log.e(
                "AdhanAlarmReceiver",
                "Failed to start Adhan",
                e
            )
            showSilentPrayerNotification(context, prayerName, prayerTime, offerPlayButton = true)
        } finally {
            try {
                if (wakeLock?.isHeld == true) wakeLock.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun isPrayerDisabled(raw: String?, prayerName: String): Boolean {
        if (raw.isNullOrBlank()) return false
        return try {
            val array = JSONArray(raw)
            (0 until array.length()).any { array.optString(it) == prayerName }
        } catch (_: Exception) {
            false
        }
    }

    private fun showSilentPrayerNotification(
        context: Context,
        prayerName: String,
        prayerTime: String,
        offerPlayButton: Boolean
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) return

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                ALERT_CHANNEL_ID,
                "تنبيه وقت الصلاة",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                enableVibration(true)
                setSound(
                    RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION),
                    audioAttributes
                )
            }
            manager.createNotificationChannel(channel)
        }
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
            PendingIntent.getActivity(
                context, 7304, it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
        val dismissIntent = Intent(context, AdhanAlarmReceiver::class.java).apply {
            action = ACTION_DISMISS_ALERT
        }
        val dismiss = PendingIntent.getBroadcast(
            context, 7305, dismissIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = NotificationCompat.Builder(context, ALERT_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("حان الآن موعد أذان $prayerName")
            .setContentText(if (prayerTime.isNotEmpty()) "وقت الصلاة: $prayerTime" else "حان وقت الصلاة")
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setAutoCancel(false)
            .setOngoing(true)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "إغلاق التنبيه", dismiss)

        if (offerPlayButton) {
            val playIntent = Intent(context, AdhanAlarmReceiver::class.java).apply {
                action = ACTION_TRIGGER_PLAY_ADHAN
                putExtra("prayer_name", prayerName)
                putExtra("prayer_time", prayerTime)
            }
            val playPending = PendingIntent.getBroadcast(
                context, 7306, playIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            builder.addAction(android.R.drawable.ic_media_play, "تشغيل الأذان", playPending)
        }

        if (launch != null) builder.setContentIntent(launch)
        manager.notify(ALERT_NOTIFICATION_ID, builder.build())
    }
}
