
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
import java.util.Locale

class AdhanAlarmReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_DISMISS_ALERT =
            "com.example.muslim_adhkar.DISMISS_ADHAN_ALERT"

        const val ACTION_TRIGGER_PLAY_ADHAN =
            "com.example.muslim_adhkar.TRIGGER_PLAY_ADHAN_FROM_NOTIF"

        private const val TAG = "AdhanAlarmReceiver"

        private const val ALERT_CHANNEL_ID =
            "adhan_alert_actions_v2"

        private const val ALERT_NOTIFICATION_ID = 7302

        private const val MASTER_KEY =
            "flutter.azkari_adhan_master_enabled_v1"

        private const val AUDIO_KEY =
            "flutter.azkari_adhan_audio_enabled_v1"

        private const val DISABLED_KEY =
            "flutter.azkari_adhan_disabled_prayers_v1"

        private const val FLUTTER_PREFS =
            "FlutterSharedPreferences"
    }

    override fun onReceive(
        context: Context,
        intent: Intent
    ) {
        if (intent.action == ACTION_DISMISS_ALERT) {
            dismissAlert(context)
            return
        }

        if (intent.action == ACTION_TRIGGER_PLAY_ADHAN) {
            startAdhanPlayback(
                context,
                intent.getStringExtra("prayer_name") ?: "الصلاة",
                intent.getStringExtra("prayer_time") ?: ""
            )
            return
        }

        val prayerName = intent.getStringExtra(
            AdhanScheduler.EXTRA_PRAYER_NAME
        ) ?: intent.getStringExtra("prayer_name")
            ?: "الصلاة"

        val hour = intent.getIntExtra(
            AdhanScheduler.EXTRA_PRAYER_HOUR,
            -1
        )

        val minute = intent.getIntExtra(
            AdhanScheduler.EXTRA_PRAYER_MINUTE,
            -1
        )

        val prayerTime = if (hour in 0..23 && minute in 0..59) {
            String.format(
                Locale.US,
                "%02d:%02d",
                hour,
                minute
            )
        } else {
            intent.getStringExtra("prayer_time") ?: ""
        }

        val pendingResult = goAsync()

        Thread {
            var wakeLock: PowerManager.WakeLock? = null

            try {
                val pm = context.getSystemService(
                    Context.POWER_SERVICE
                ) as? PowerManager

                wakeLock = pm?.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK,
                    "azkari:adhan_receiver"
                )?.apply {
                    setReferenceCounted(false)
                    acquire(15000L)
                }

                val prefs = context.getSharedPreferences(
                    FLUTTER_PREFS,
                    Context.MODE_PRIVATE
                )

                // التحقق من تفعيل الأذان العام
                if (!prefs.getBoolean(MASTER_KEY, true)) {
                    Log.d(TAG, "Adhan master disabled")
                    return@Thread
                }

                // التحقق من أن الصلاة غير معطّلة من Flutter
                if (
                    isPrayerDisabled(
                        prefs.getString(DISABLED_KEY, null),
                        prayerName
                    )
                ) {
                    Log.d(TAG, "$prayerName disabled in Flutter")
                    return@Thread
                }

                // التحقق من إعدادات الجدولة الأصلية في Android
                if (
                    !AdhanScheduler.isPrayerEnabled(
                        context,
                        prayerName
                    )
                ) {
                    Log.d(TAG, "$prayerName native disabled")
                    return@Thread
                }

                /*
                 * إعادة جدولة الصلاة لليوم التالي قبل فحص التكرار.
                 *
                 * هذا مهم حتى لو كان التنبيه الحالي مكررًا،
                 * لأن المنبّه الحالي قد يكون آخر Alarm مجدول.
                 *
                 * يشترط توفر الساعة والدقيقة الصحيحتين.
                 */
                if (hour in 0..23 && minute in 0..59) {
                    try {
                        AdhanScheduler.scheduleNextDay(
                            context,
                            prayerName,
                            hour,
                            minute
                        )

                        Log.d(
                            TAG,
                            "Next day alarm scheduled for $prayerName"
                        )
                    } catch (e: Exception) {
                        Log.e(
                            TAG,
                            "Failed to schedule next day for $prayerName",
                            e
                        )
                    }
                } else {
                    Log.w(
                        TAG,
                        "Invalid prayer time; cannot schedule next day"
                    )
                }

                // منع تكرار نفس الأذان خلال فترة الحماية
                if (
                    !AdhanPlaybackService.claimPrayerSlotIfFresh(
                        context,
                        prayerName,
                        prayerTime
                    )
                ) {
                    Log.d(
                        TAG,
                        "Duplicate adhan ignored: $prayerName"
                    )
                    return@Thread
                }

                val soundEnabled = prefs.getBoolean(
                    AUDIO_KEY,
                    true
                )

                if (soundEnabled) {
                    startAdhanPlayback(
                        context,
                        prayerName,
                        prayerTime
                    )
                } else {
                    showSilentPrayerNotification(
                        context,
                        prayerName,
                        prayerTime,
                        offerPlayButton = false
                    )
                }

                // عرض التنبيه العائم إذا كانت الصلاحية متاحة
                showOverlayIfAllowed(
                    context,
                    prayerName,
                    prayerTime
                )

                Log.d(
                    TAG,
                    "Adhan triggered for $prayerName at $prayerTime"
                )

            } catch (e: Exception) {
                Log.e(
                    TAG,
                    "Failed to process adhan alarm",
                    e
                )

                showSilentPrayerNotification(
                    context,
                    prayerName,
                    prayerTime,
                    offerPlayButton = true
                )

            } finally {
                try {
                    if (wakeLock?.isHeld == true) {
                        wakeLock.release()
                    }
                } catch (_: Exception) {
                }

                pendingResult.finish()
            }
        }.start()
    }

    private fun startAdhanPlayback(
        context: Context,
        prayerName: String,
        prayerTime: String
    ) {
        val serviceIntent = Intent(
            context,
            AdhanPlaybackService::class.java
        ).apply {
            action = AdhanPlaybackService.ACTION_PLAY

            putExtra(
                AdhanPlaybackService.EXTRA_PRAYER_NAME,
                prayerName
            )

            putExtra(
                AdhanPlaybackService.EXTRA_PRAYER_TIME,
                prayerTime
            )
        }

        try {
            ContextCompat.startForegroundService(
                context,
                serviceIntent
            )
        } catch (e: Exception) {
            Log.e(
                TAG,
                "Unable to start adhan playback service",
                e
            )

            showSilentPrayerNotification(
                context,
                prayerName,
                prayerTime,
                offerPlayButton = true
            )
        }
    }

    private fun showOverlayIfAllowed(
        context: Context,
        prayerName: String,
        prayerTime: String
    ) {
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            !Settings.canDrawOverlays(context)
        ) {
            return
        }

        val overlayIntent = Intent(
            context,
            DhikrOverlayService::class.java
        ).apply {
            action = DhikrOverlayService.ACTION_SHOW

            putExtra(
                "title",
                if (prayerTime.isNotEmpty()) {
                    "أذان $prayerName ($prayerTime)"
                } else {
                    "أذان $prayerName"
                }
            )

            putExtra(
                "body",
                "حَيَّ عَلَى الصَّلَاةِ • حَيَّ عَلَى الْفَلَاحِ\n" +
                    "استعد للصلاة واغتنم أجر الوقت والذكر."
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
                ContextCompat.startForegroundService(
                    context,
                    overlayIntent
                )
            } else {
                context.startService(overlayIntent)
            }
        } catch (e: Exception) {
            Log.e(
                TAG,
                "Unable to show adhan overlay",
                e
            )
        }
    }

    private fun dismissAlert(context: Context) {
        try {
            val manager = context.getSystemService(
                Context.NOTIFICATION_SERVICE
            ) as NotificationManager

            manager.cancel(ALERT_NOTIFICATION_ID)
        } catch (_: Exception) {
        }

        AdhanPlaybackService.stopActiveInstance()

        try {
            DhikrOverlayService.hideActiveOverlay()
        } catch (_: Exception) {
        }
    }

    private fun isPrayerDisabled(
        raw: String?,
        prayerName: String
    ): Boolean {
        if (raw.isNullOrBlank()) return false

        return try {
            val array = JSONArray(raw)

            (0 until array.length()).any {
                array.optString(it) == prayerName
            }
        } catch (e: Exception) {
            Log.e(
                TAG,
                "Failed to read disabled prayers list",
                e
            )

            false
        }
    }

    private fun showSilentPrayerNotification(
        context: Context,
        prayerName: String,
        prayerTime: String,
        offerPlayButton: Boolean
    ) {
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        val manager = context.getSystemService(
            Context.NOTIFICATION_SERVICE
        ) as NotificationManager

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                ALERT_CHANNEL_ID,
                "تنبيه وقت الصلاة",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                enableVibration(true)

                setSound(
                    RingtoneManager.getDefaultUri(
                        RingtoneManager.TYPE_NOTIFICATION
                    ),
                    audioAttributes
                )
            }

            manager.createNotificationChannel(channel)
        }

        val launchIntent =
            context.packageManager.getLaunchIntentForPackage(
                context.packageName
            )?.let {
                PendingIntent.getActivity(
                    context,
                    7304,
                    it,
                    PendingIntent.FLAG_UPDATE_CURRENT or
                        PendingIntent.FLAG_IMMUTABLE
                )
            }

        val dismissIntent = Intent(
            context,
            AdhanAlarmReceiver::class.java
        ).apply {
            action = ACTION_DISMISS_ALERT
        }

        val dismissPending = PendingIntent.getBroadcast(
            context,
            7305,
            dismissIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or
                PendingIntent.FLAG_IMMUTABLE
        )

        val builder = NotificationCompat.Builder(
            context,
            ALERT_CHANNEL_ID
        )
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("حان الآن موعد أذان $prayerName")
            .setContentText(
                if (prayerTime.isNotEmpty()) {
                    "وقت الصلاة: $prayerTime"
                } else {
                    "حان وقت الصلاة"
                }
            )
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setAutoCancel(false)
            .setOngoing(true)
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "إغلاق التنبيه",
                dismissPending
            )

        if (offerPlayButton) {
            val playIntent = Intent(
                context,
                AdhanAlarmReceiver::class.java
            ).apply {
                action = ACTION_TRIGGER_PLAY_ADHAN

                putExtra("prayer_name", prayerName)
                putExtra("prayer_time", prayerTime)
            }

            val playPending = PendingIntent.getBroadcast(
                context,
                7306,
                playIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or
                    PendingIntent.FLAG_IMMUTABLE
            )

            builder.addAction(
                android.R.drawable.ic_media_play,
                "تشغيل الأذان",
                playPending
            )
        }

        if (launchIntent != null) {
            builder.setContentIntent(launchIntent)
        }

        manager.notify(
            ALERT_NOTIFICATION_ID,
            builder.build()
        )
    }
}
