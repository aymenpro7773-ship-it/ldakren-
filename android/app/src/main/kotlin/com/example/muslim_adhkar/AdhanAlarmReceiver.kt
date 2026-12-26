package com.example.muslim_adhkar

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import org.json.JSONArray
import java.util.Calendar
import java.util.Locale

class AdhanAlarmReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_DISMISS_ALERT =
            "com.example.muslim_adhkar.DISMISS_ADHAN_ALERT"

        const val ACTION_DISMISS_PRE_ADHAN =
            "com.example.muslim_adhkar.DISMISS_PRE_ADHAN_ALERT"

        const val ACTION_TRIGGER_PLAY_ADHAN =
            "com.example.muslim_adhkar.TRIGGER_PLAY_ADHAN_FROM_NOTIF"

        const val ACTION_RESTORE_AFTER_SWIPE =
            "com.example.muslim_adhkar.RESTORE_ADHAN_AFTER_SWIPE"

        private const val TAG = "AdhanAlarmReceiver"

        private const val ALERT_CHANNEL_ID =
            "adhan_alert_actions_v2"

        const val ALARM_FALLBACK_RAW_CHANNEL_ID =
            "adhan_alarm_fallback_raw_v4"

        const val ALARM_FALLBACK_TONE_CHANNEL_ID =
            "adhan_alarm_fallback_tone_v4"

        const val ALARM_FALLBACK_CHANNEL_ID =
            ALARM_FALLBACK_RAW_CHANNEL_ID

        const val PRE_ADHAN_CHANNEL_ID =
            "adhan_pre_alert_v1"

        private const val ALERT_NOTIFICATION_ID = 7302
        const val PRE_ADHAN_NOTIFICATION_ID = 7330

        private const val MASTER_KEY =
            "flutter.azkari_adhan_master_enabled_v1"

        private const val AUDIO_KEY =
            "flutter.azkari_adhan_audio_enabled_v1"

        private const val DISABLED_KEY =
            "flutter.azkari_adhan_disabled_prayers_v1"

        private const val FLUTTER_PREFS =
            "FlutterSharedPreferences"

        private const val MAX_AUTO_PLAY_DELAY_MINUTES = 3

        private const val PRE_ADHAN_STALE_AFTER_MINUTES = 5

        fun triggerFromKeepAlive(
            context: Context,
            prayerName: String,
            hour: Int,
            minute: Int
        ) {
            val intent = Intent(context, AdhanAlarmReceiver::class.java).apply {
                action = "com.example.muslim_adhkar.KEEP_ALIVE_TRIGGER_${prayerName.hashCode()}"
                putExtra(AdhanScheduler.EXTRA_PRAYER_NAME, prayerName)
                putExtra(AdhanScheduler.EXTRA_PRAYER_HOUR, hour)
                putExtra(AdhanScheduler.EXTRA_PRAYER_MINUTE, minute)
            }
            AdhanAlarmReceiver().onReceive(context.applicationContext, intent)
        }

        private fun parsePrayerTimePair(
            hour: Int,
            minute: Int,
            rawPrayerTime: String
        ): Pair<Int, Int>? {
            if (hour in 0..23 && minute in 0..59) {
                return hour to minute
            }
            val match = Regex("""^(\d{1,2}):(\d{2})$""").matchEntire(rawPrayerTime.trim())
                ?: return null
            val parsedH = match.groupValues[1].toIntOrNull() ?: return null
            val parsedM = match.groupValues[2].toIntOrNull() ?: return null
            return if (parsedH in 0..23 && parsedM in 0..59) {
                parsedH to parsedM
            } else {
                null
            }
        }

        private fun computeSignedDelayMinutes(
            prayerHour: Int,
            prayerMinute: Int
        ): Int? {
            if (prayerHour !in 0..23 || prayerMinute !in 0..59) return null
            val now = Calendar.getInstance()
            val nowMinutes = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
            val prayerMinutes = prayerHour * 60 + prayerMinute
            var diff = nowMinutes - prayerMinutes
            if (diff > 720) diff -= 1440
            if (diff < -720) diff += 1440
            return diff
        }

        private fun resolveAdhanFallbackSound(context: Context): Pair<Uri?, Boolean> {
            return try {
                val rawResId = context.resources.getIdentifier(
                    "adhan_call",
                    "raw",
                    context.packageName
                )
                if (rawResId != 0) {
                    Uri.parse("android.resource://${context.packageName}/$rawResId") to true
                } else {
                    val fallbackUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                        ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                    fallbackUri to false
                }
            } catch (_: Exception) {
                val fallbackUri = try {
                    RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                } catch (_: Exception) {
                    null
                }
                fallbackUri to false
            }
        }

        fun cancelFallbackNotification(context: Context) {
            try {
                val manager = context.getSystemService(
                    Context.NOTIFICATION_SERVICE
                ) as NotificationManager
                manager.cancel(ALERT_NOTIFICATION_ID)
            } catch (_: Exception) {
            }
        }

        fun showAlarmFallbackNotification(
            context: Context,
            prayerName: String,
            prayerTime: String,
            offerPlayButton: Boolean = true
        ): Boolean {
            if (
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.POST_NOTIFICATIONS
                ) != PackageManager.PERMISSION_GRANTED
            ) {
                return false
            }

            return try {
                val manager = context.getSystemService(
                    Context.NOTIFICATION_SERVICE
                ) as NotificationManager

                val (soundUri, hasRawAdhanSound) = resolveAdhanFallbackSound(context)
                val fallbackChannelId = if (hasRawAdhanSound) {
                    ALARM_FALLBACK_RAW_CHANNEL_ID
                } else {
                    ALARM_FALLBACK_TONE_CHANNEL_ID
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val alarmAttrs = AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()

                    val channelName = if (hasRawAdhanSound) {
                        "أذان الصلاة الاحتياطي (صوت الأذان)"
                    } else {
                        "أذان الصلاة الاحتياطي (نغمة منبّه النظام)"
                    }
                    val channel = NotificationChannel(
                        fallbackChannelId,
                        channelName,
                        NotificationManager.IMPORTANCE_HIGH
                    ).apply {
                        description = "يُستخدم تلقائياً فقط إذا منع النظام تشغيل خدمة الأذان في الخلفية"
                        enableVibration(true)
                        setBypassDnd(true)
                        setShowBadge(true)
                        lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                        if (soundUri != null) {
                            setSound(soundUri, alarmAttrs)
                        }
                    }
                    manager.createNotificationChannel(channel)
                }

                val launchIntent = context.packageManager.getLaunchIntentForPackage(
                    context.packageName
                )?.let {
                    it.addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP
                    )
                    PendingIntent.getActivity(
                        context,
                        7304,
                        it,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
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
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )

                val builder = NotificationCompat.Builder(
                    context,
                    fallbackChannelId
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
                    .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                    .setAutoCancel(false)
                    .setOngoing(true)
                    .setOnlyAlertOnce(false)
                    .addAction(
                        android.R.drawable.ic_menu_close_clear_cancel,
                        "إغلاق الأذان",
                        dismissPending
                    )

                if (soundUri != null && Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                    builder.setSound(soundUri, android.media.AudioManager.STREAM_ALARM)
                }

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
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                    builder.addAction(
                        android.R.drawable.ic_media_play,
                        "تشغيل الأذان كاملاً",
                        playPending
                    )
                }

                if (launchIntent != null) {
                    builder.setContentIntent(launchIntent)
                    try {
                        val canFullScreen = if (Build.VERSION.SDK_INT >= 34) {
                            (NotificationManager::class.java
                                .getMethod("canUseFullScreenIntent")
                                .invoke(manager) as? Boolean) ?: false
                        } else {
                            true
                        }
                        if (canFullScreen) {
                            builder.setFullScreenIntent(launchIntent, true)
                        }
                    } catch (_: Exception) {
                    }
                }

                manager.notify(ALERT_NOTIFICATION_ID, builder.build())
                Log.w(TAG, "Fallback USAGE_ALARM notification posted ($fallbackChannelId) for $prayerName $prayerTime")
                true
            } catch (e: Exception) {
                Log.e(TAG, "Failed to post fallback alarm notification", e)
                false
            }
        }
    }

    override fun onReceive(
        context: Context,
        intent: Intent
    ) {
        if (intent.action == ACTION_DISMISS_ALERT) {
            dismissAlert(context)
            return
        }

        if (intent.action == ACTION_DISMISS_PRE_ADHAN) {
            dismissPreAdhanAlert(context)
            return
        }

        if (intent.action == ACTION_TRIGGER_PLAY_ADHAN) {
            dismissPreAdhanAlert(context)
            cancelFallbackNotification(context)
            AdhanPlaybackService.acquireHandoffWakeLock(context)
            startAdhanPlayback(
                context,
                intent.getStringExtra("prayer_name") ?: "الصلاة",
                intent.getStringExtra("prayer_time") ?: "",
                releaseSlotOnTotalFailure = false
            )
            return
        }

        if (intent.action == ACTION_RESTORE_AFTER_SWIPE) {
            val pendingResult = goAsync()
            Thread {
                try {
                    AdhanScheduler.rescheduleSaved(context.applicationContext, force = true)
                    AdhanKeepAliveService.syncState(context.applicationContext)
                } catch (e: Exception) {
                    Log.e(TAG, "Failed to restore after swipe", e)
                } finally {
                    pendingResult.finish()
                }
            }.start()
            return
        }

        val isPreAdhan = intent.getBooleanExtra(AdhanScheduler.EXTRA_IS_PRE_ADHAN, false) ||
            (intent.action?.startsWith(AdhanScheduler.PRE_ADHAN_ACTION_PREFIX) == true)
        if (isPreAdhan) {
            handlePreAdhan5MinAlert(context, intent)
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

        AdhanPlaybackService.acquireHandoffWakeLock(context)

        var handoffTransferredToService = false
        var claimedSlot = false

        try {
            val prefs = context.getSharedPreferences(
                FLUTTER_PREFS,
                Context.MODE_PRIVATE
            )

            if (!prefs.getBoolean(MASTER_KEY, true)) {
                Log.d(TAG, "Adhan master disabled")
                return
            }

            if (
                isPrayerDisabled(
                    prefs.getString(DISABLED_KEY, null),
                    prayerName
                )
            ) {
                Log.d(TAG, "$prayerName disabled in Flutter")
                return
            }

            if (!AdhanScheduler.isPrayerEnabled(context, prayerName)) {
                Log.d(TAG, "$prayerName native disabled")
                return
            }

            dismissPreAdhanAlert(context)

            val isFreshSlot = AdhanPlaybackService.claimPrayerSlotIfFresh(
                context,
                prayerName,
                prayerTime
            )
            claimedSlot = isFreshSlot

            if (isFreshSlot) {
                val soundEnabled = prefs.getBoolean(AUDIO_KEY, true)
                val parsedTime = parsePrayerTimePair(hour, minute, prayerTime)
                val signedDelayMin = parsedTime?.let { (h, m) ->
                    computeSignedDelayMinutes(h, m)
                }
                val isLateDelivery =
                    signedDelayMin != null && signedDelayMin > MAX_AUTO_PLAY_DELAY_MINUTES

                if (isLateDelivery) {
                    Log.w(
                        TAG,
                        "Late adhan alarm skipped auto-play ($signedDelayMin min late) for $prayerName $prayerTime"
                    )
                    showSilentPrayerNotification(
                        context,
                        prayerName,
                        prayerTime,
                        offerPlayButton = soundEnabled,
                        lateMinutes = signedDelayMin
                    )
                } else if (soundEnabled) {
                    handoffTransferredToService = startAdhanPlayback(
                        context,
                        prayerName,
                        prayerTime,
                        releaseSlotOnTotalFailure = true
                    )
                } else {
                    showSilentPrayerNotification(
                        context,
                        prayerName,
                        prayerTime,
                        offerPlayButton = false
                    )
                    AdhanPlaybackService.notifyFlutterStart(
                        prayerName,
                        prayerTime,
                        false
                    )
                }

                if (!isLateDelivery) {
                    showOverlayIfAllowed(
                        context,
                        prayerName,
                        prayerTime
                    )
                }

                Log.d(TAG, "Adhan triggered for $prayerName at $prayerTime")
            } else {
                Log.d(TAG, "Duplicate adhan ignored: $prayerName")
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to process adhan alarm", e)
            val fallbackPosted = showAlarmFallbackNotification(
                context,
                prayerName,
                prayerTime,
                offerPlayButton = true
            )
            if (claimedSlot && !fallbackPosted) {
                AdhanPlaybackService.releasePrayerSlot(context, prayerName, prayerTime)
            }
        } finally {
            if (!handoffTransferredToService) {
                AdhanPlaybackService.releaseHandoffWakeLock()
            }
        }

        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val scheduleWakeLock: PowerManager.WakeLock? = try {
            pm?.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "azkari:adhan_reschedule"
            )?.apply {
                setReferenceCounted(false)
                acquire(12_000L)
            }
        } catch (_: Exception) {
            null
        }

        val pendingResult = goAsync()
        Thread {
            try {
                if (hour in 0..23 && minute in 0..59) {
                    AdhanScheduler.scheduleNextDay(
                        context.applicationContext,
                        prayerName,
                        hour,
                        minute
                    )
                    Log.d(TAG, "Next day alarm scheduled for $prayerName")
                } else {
                    Log.w(TAG, "Invalid prayer time; cannot schedule next day")
                }
                AdhanKeepAliveService.refreshIfRunning(context.applicationContext)
            } catch (e: Exception) {
                Log.e(TAG, "Failed to schedule next day for $prayerName", e)
            } finally {
                try {
                    if (scheduleWakeLock?.isHeld == true) {
                        scheduleWakeLock.release()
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
        prayerTime: String,
        releaseSlotOnTotalFailure: Boolean = false
    ): Boolean {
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

        return try {
            ContextCompat.startForegroundService(
                context,
                serviceIntent
            )
            true
        } catch (e: Exception) {
            Log.e(
                TAG,
                "Unable to start adhan playback service — using single alarm fallback",
                e
            )
            AdhanPlaybackService.releaseHandoffWakeLock()
            val fallbackPosted = showAlarmFallbackNotification(
                context,
                prayerName,
                prayerTime,
                offerPlayButton = true
            )
            if (releaseSlotOnTotalFailure && !fallbackPosted) {
                AdhanPlaybackService.releasePrayerSlot(context, prayerName, prayerTime)
            }
            false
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
        cancelFallbackNotification(context)
        AdhanPlaybackService.stopAllAndNotify(context, notifyFlutter = true)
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
        offerPlayButton: Boolean,
        lateMinutes: Int? = null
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
            val notificationAudioAttrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val channel = NotificationChannel(
                ALERT_CHANNEL_ID,
                "تنبيه وقت الصلاة",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                enableVibration(true)
                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                setSound(
                    RingtoneManager.getDefaultUri(
                        RingtoneManager.TYPE_NOTIFICATION
                    ),
                    notificationAudioAttrs
                )
            }
            manager.createNotificationChannel(channel)
        }

        val launchIntent =
            context.packageManager.getLaunchIntentForPackage(
                context.packageName
            )?.let {
                it.addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                )
                PendingIntent.getActivity(
                    context,
                    7304,
                    it,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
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
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = NotificationCompat.Builder(
            context,
            ALERT_CHANNEL_ID
        )
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(
                if (lateMinutes != null && lateMinutes > 0) {
                    "فات موعد أذان $prayerName"
                } else {
                    "حان الآن موعد أذان $prayerName"
                }
            )
            .setContentText(
                when {
                    lateMinutes != null && lateMinutes > 0 && prayerTime.isNotEmpty() ->
                        "موعد الصلاة كان $prayerTime (تأخر $lateMinutes د) — يمكنك التشغيل يدوياً"
                    lateMinutes != null && lateMinutes > 0 ->
                        "تأخر التنبيه $lateMinutes د بسبب توفير الطاقة — يمكنك التشغيل يدوياً"
                    prayerTime.isNotEmpty() ->
                        "وقت الصلاة: $prayerTime"
                    else ->
                        "حان وقت الصلاة"
                }
            )
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setAutoCancel(lateMinutes != null)
            .setOngoing(lateMinutes == null)
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "إغلاق",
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
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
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
        builder.setVisibility(NotificationCompat.VISIBILITY_PUBLIC)

        manager.notify(
            ALERT_NOTIFICATION_ID,
            builder.build()
        )
    }

    private fun dismissPreAdhanAlert(context: Context) {
        try {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.cancel(PRE_ADHAN_NOTIFICATION_ID)
        } catch (_: Exception) {
        }
    }

    private fun handlePreAdhan5MinAlert(context: Context, intent: Intent) {
        val prayerName = intent.getStringExtra(AdhanScheduler.EXTRA_PRAYER_NAME)
            ?: intent.getStringExtra("prayer_name")
            ?: "الصلاة"
        val hour = intent.getIntExtra(AdhanScheduler.EXTRA_PRAYER_HOUR, -1)
        val minute = intent.getIntExtra(AdhanScheduler.EXTRA_PRAYER_MINUTE, -1)
        val prayerTime = if (hour in 0..23 && minute in 0..59) {
            String.format(Locale.US, "%02d:%02d", hour, minute)
        } else {
            ""
        }

        if (prayerTime.isNotEmpty()) {
            val signedDelay = computeSignedDelayMinutes(hour, minute)
            if (signedDelay != null && signedDelay > PRE_ADHAN_STALE_AFTER_MINUTES) {
                Log.d(
                    TAG,
                    "Ignoring stale 5-min pre-adhan alert ($signedDelay min late) for $prayerName $prayerTime"
                )
                return
            }
        }

        val prefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(MASTER_KEY, true)) return
        if (isPrayerDisabled(prefs.getString(DISABLED_KEY, null), prayerName)) return
        if (!AdhanScheduler.isPrayerEnabled(context, prayerName)) return

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                PRE_ADHAN_CHANNEL_ID,
                "تنبيه قبل الأذان بـ 5 دقائق",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "إشعار ثابت قبل موعد الأذان بخمس دقائق حتى تخفيه أو يدخل وقت الأذان"
                enableVibration(true)
                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            }
            manager.createNotificationChannel(channel)
        }

        val openPending = context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
            it.addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            )
            PendingIntent.getActivity(
                context,
                7331,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        val dismissIntent = Intent(context, AdhanAlarmReceiver::class.java).apply {
            action = ACTION_DISMISS_PRE_ADHAN
        }
        val dismissPending = PendingIntent.getBroadcast(
            context,
            7332,
            dismissIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val bodyText = if (prayerTime.isNotEmpty()) {
            "موعد صلاة $prayerName الساعة $prayerTime — استعد للوضوء والصلاة"
        } else {
            "اقترب موعد صلاة $prayerName — استعد للوضوء والصلاة"
        }

        val builder = NotificationCompat.Builder(context, PRE_ADHAN_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("بقي للأذان 5 دقائق — صلاة $prayerName")
            .setContentText(bodyText)
            .setStyle(NotificationCompat.BigTextStyle().bigText(bodyText))
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setOnlyAlertOnce(false)
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "إلغاء",
                dismissPending
            )

        if (openPending != null) {
            builder.setContentIntent(openPending)
        }

        try {
            manager.notify(PRE_ADHAN_NOTIFICATION_ID, builder.build())
        } catch (e: Exception) {
            Log.e(TAG, "Failed to post 5-min pre-adhan notification", e)
        }
    }
}
