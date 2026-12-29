package com.example.muslim_adhkar

import android.Manifest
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
import android.content.res.AssetFileDescriptor
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import android.view.KeyEvent
import android.widget.Toast
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import io.flutter.FlutterInjector
import org.json.JSONArray

class AdhanPlaybackService : Service() {

    companion object {
        const val ACTION_PLAY = "com.example.muslim_adhkar.PLAY_ADHAN"
        const val ACTION_STOP = "com.example.muslim_adhkar.STOP_ADHAN"

        const val EXTRA_PRAYER_NAME = "prayer_name"
        const val EXTRA_PRAYER_TIME = "prayer_time"
        const val EXTRA_VOLUME = "volume"

        private const val CHANNEL_ID = "adhan_playback_channel_v2"
        private const val DUA_CHANNEL_ID = "adhan_post_dua_channel"
        private const val NOTIFICATION_ID = 7301
        private const val DUA_NOTIFICATION_ID = 7309

        private const val DUPLICATE_GUARD_MS = 180_000L
        private const val TEST_GUARD_MS = 3000L

        private const val VOLUMES_PREF_PREFIX =
            "flutter.azkari_adhan_volumes_v1_"

        private const val MASTER_ENABLED_KEY =
            "flutter.azkari_adhan_master_enabled_v1"

        private const val DISABLED_PRAYERS_KEY =
            "flutter.azkari_adhan_disabled_prayers_v1"

        private const val AUDIO_ENABLED_KEY =
            "flutter.azkari_adhan_audio_enabled_v1"

        private const val LAST_SLOT_KEY =
            "flutter.azkari_last_adhan_slot_v1"

        private const val LAST_TIME_MS_KEY =
            "flutter.azkari_last_adhan_time_ms_v1"

        private const val LAST_PRAYER_NAME_KEY =
            "flutter.azkari_last_adhan_prayer_name_v1"

        private const val LAST_PRAYER_MS_KEY =
            "flutter.azkari_last_adhan_prayer_ms_v1"

        const val ACTION_FLUTTER_STOP_ADHAN =
            "com.example.muslim_adhkar.FLUTTER_STOP_ADHAN"

        private val slotLock = Any()
        private val serviceLock = Any()
        private val handoffLock = Any()

        @Volatile
        private var handoffWakeLock: PowerManager.WakeLock? = null

        @Volatile
        private var lastClaimedSlotMem: String? = null
        @Volatile
        private var lastClaimedSlotMsMem: Long = 0L
        @Volatile
        private var lastClaimedPrayerMem: String? = null
        @Volatile
        private var lastClaimedPrayerMsMem: Long = 0L

        fun acquireHandoffWakeLock(context: Context) {
            synchronized(handoffLock) {
                try {
                    if (handoffWakeLock == null) {
                        val pm = context.applicationContext.getSystemService(
                            Context.POWER_SERVICE
                        ) as? PowerManager
                        handoffWakeLock = pm?.newWakeLock(
                            PowerManager.PARTIAL_WAKE_LOCK,
                            "azkari:adhan_handoff_wl"
                        )?.apply {
                            setReferenceCounted(false)
                        }
                    }
                    handoffWakeLock?.acquire(25_000L)
                } catch (_: Exception) {
                }
            }
        }

        fun releaseHandoffWakeLock() {
            synchronized(handoffLock) {
                try {
                    if (handoffWakeLock?.isHeld == true) {
                        handoffWakeLock?.release()
                    }
                } catch (_: Exception) {
                }
            }
        }

        @Volatile
        var isPlayingNow: Boolean = false
            private set

        @Volatile
        private var activeInstance: AdhanPlaybackService? = null

        @Volatile
        private var onExternalStopListener: (() -> Unit)? = null

        @Volatile
        private var onExternalStartListener: ((String, String, Boolean) -> Unit)? = null

        fun registerExternalStopListener(listener: (() -> Unit)?) {
            onExternalStopListener = listener
        }

        fun registerExternalStartListener(listener: ((String, String, Boolean) -> Unit)?) {
            onExternalStartListener = listener
        }

        fun notifyFlutterStart(
            prayerName: String,
            prayerTime: String,
            playAudio: Boolean
        ) {
            try {
                onExternalStartListener?.invoke(prayerName, prayerTime, playAudio)
            } catch (_: Exception) {
            }
        }

        fun stopActiveInstance(
            showPostDua: Boolean = true,
            notifyFlutter: Boolean = true
        ): Boolean {
            val inst = activeInstance ?: return false

            inst.mainHandler.post {
                inst.stopAdhan(
                    showPostDua = showPostDua,
                    notifyFlutter = notifyFlutter
                )
            }

            return true
        }

        fun stopExternalAlarmPluginServices(context: Context) {
            try {
                context.stopService(
                    Intent().setClassName(
                        context.packageName,
                        "com.gdelataillade.alarm.alarm.AlarmService"
                    )
                )
            } catch (_: Exception) {
            }

            cancelAdhanNotifications(context)
        }

        fun cancelAdhanNotifications(context: Context) {
            try {
                val manager =
                    context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                manager.cancel(NOTIFICATION_ID)
                manager.cancel(7302)
                manager.cancel(AdhanAlarmReceiver.PRE_ADHAN_NOTIFICATION_ID)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    try {
                        for (sbn in manager.activeNotifications) {
                            if (
                                sbn.id in 8500..8999 ||
                                sbn.id == NOTIFICATION_ID ||
                                sbn.id == 7302 ||
                                sbn.id == AdhanAlarmReceiver.PRE_ADHAN_NOTIFICATION_ID
                            ) {
                                manager.cancel(sbn.tag, sbn.id)
                            }
                        }
                    } catch (_: Exception) {
                    }
                }
            } catch (_: Exception) {
            }
        }

        fun stopAllAndNotify(
            context: Context,
            notifyFlutter: Boolean = true
        ) {
            cancelAdhanNotifications(context)

            val active = stopActiveInstance(
                showPostDua = true,
                notifyFlutter = notifyFlutter
            )

            if (!active) {
                isPlayingNow = false
                try {
                    context.stopService(
                        Intent(context, AdhanPlaybackService::class.java)
                    )
                } catch (_: Exception) {
                }
            }

            stopExternalAlarmPluginServices(context)

            try {
                DhikrOverlayService.hideActiveOverlay()
            } catch (_: Exception) {
            }

            try {
                DhikrOverlayReceiver.hideBannerOverlay(force = true)
            } catch (_: Exception) {
            }

            if (!active && notifyFlutter) {
                notifyFlutterStop(context)
            }
        }

        private fun notifyFlutterStop(context: Context) {
            try {
                onExternalStopListener?.invoke()
            } catch (_: Exception) {
            }
            try {
                val broadcast = Intent(ACTION_FLUTTER_STOP_ADHAN).apply {
                    setPackage(context.packageName)
                }
                context.sendBroadcast(broadcast)
            } catch (_: Exception) {
            }
        }

        fun isSlotRecentlyTriggered(
            context: Context,
            prayerName: String,
            prayerTime: String = ""
        ): Boolean {
            if (prayerName.isBlank()) return false
            synchronized(slotLock) {
                val nowMs = System.currentTimeMillis()
                if (prayerTime.isNotBlank()) {
                    val slotKey = "$prayerName|$prayerTime"
                    if (lastClaimedSlotMem == slotKey && (nowMs - lastClaimedSlotMsMem) in 0L until DUPLICATE_GUARD_MS) {
                        return true
                    }
                } else {
                    if (lastClaimedPrayerMem == prayerName && (nowMs - lastClaimedPrayerMsMem) in 0L until DUPLICATE_GUARD_MS) {
                        return true
                    }
                }

                return try {
                    val prefs = context.getSharedPreferences(
                        "FlutterSharedPreferences",
                        Context.MODE_PRIVATE
                    )
                    if (prayerTime.isNotBlank()) {
                        val slotKey = "$prayerName|$prayerTime"
                        val lastKey = prefs.getString(LAST_SLOT_KEY, null)
                        val lastMs = prefs.getLong(LAST_TIME_MS_KEY, 0L)
                        lastKey == slotKey && (nowMs - lastMs) in 0L until DUPLICATE_GUARD_MS
                    } else {
                        val lastName = prefs.getString(LAST_PRAYER_NAME_KEY, null)
                        val lastPrayerMs = prefs.getLong(LAST_PRAYER_MS_KEY, 0L)
                        val elapsed = nowMs - lastPrayerMs
                        lastName == prayerName && elapsed in 0L until DUPLICATE_GUARD_MS
                    }
                } catch (_: Exception) {
                    false
                }
            }
        }

        fun claimPrayerSlotIfFresh(
            context: Context,
            prayerName: String,
            prayerTime: String
        ): Boolean {
            synchronized(slotLock) {
                val nowMs = System.currentTimeMillis()
                val slotKey = "$prayerName|$prayerTime"

                val memSameSlot = prayerTime.isNotBlank() &&
                    lastClaimedSlotMem == slotKey &&
                    (nowMs - lastClaimedSlotMsMem) in 0L until DUPLICATE_GUARD_MS
                val memRapidSamePrayer = prayerName.isNotBlank() &&
                    lastClaimedPrayerMem == prayerName &&
                    (nowMs - lastClaimedPrayerMsMem) in 0L until 10_000L

                if (memSameSlot || memRapidSamePrayer) {
                    return false
                }

                return try {
                    val prefs = context.getSharedPreferences(
                        "FlutterSharedPreferences",
                        Context.MODE_PRIVATE
                    )

                    val lastKey = prefs.getString(LAST_SLOT_KEY, null)
                    val lastMs = prefs.getLong(LAST_TIME_MS_KEY, 0L)
                    val lastPrayer = prefs.getString(LAST_PRAYER_NAME_KEY, null)
                    val lastPrayerMs = prefs.getLong(LAST_PRAYER_MS_KEY, 0L)

                    val sameSlotDuplicate = prayerTime.isNotBlank() &&
                        lastKey == slotKey &&
                        (nowMs - lastMs) in 0L until DUPLICATE_GUARD_MS

                    val samePrayerRapidDuplicate = prayerName.isNotBlank() &&
                        lastPrayer == prayerName &&
                        (nowMs - lastPrayerMs) in 0L until 10_000L

                    if (sameSlotDuplicate || samePrayerRapidDuplicate) {
                        false
                    } else {
                        lastClaimedSlotMem = slotKey
                        lastClaimedSlotMsMem = nowMs
                        lastClaimedPrayerMem = prayerName
                        lastClaimedPrayerMsMem = nowMs

                        prefs.edit()
                            .putString(LAST_SLOT_KEY, slotKey)
                            .putLong(LAST_TIME_MS_KEY, nowMs)
                            .putString(LAST_PRAYER_NAME_KEY, prayerName)
                            .putLong(LAST_PRAYER_MS_KEY, nowMs)
                            .apply()
                        true
                    }
                } catch (_: Exception) {
                    lastClaimedSlotMem = slotKey
                    lastClaimedSlotMsMem = nowMs
                    lastClaimedPrayerMem = prayerName
                    lastClaimedPrayerMsMem = nowMs
                    true
                }
            }
        }

        fun releasePrayerSlot(
            context: Context,
            prayerName: String,
            prayerTime: String
        ) {
            synchronized(slotLock) {
                try {
                    val slotKey = "$prayerName|$prayerTime"
                    if (lastClaimedSlotMem == slotKey) {
                        lastClaimedSlotMem = null
                        lastClaimedSlotMsMem = 0L
                        lastClaimedPrayerMem = null
                        lastClaimedPrayerMsMem = 0L
                    }
                    val prefs = context.getSharedPreferences(
                        "FlutterSharedPreferences",
                        Context.MODE_PRIVATE
                    )
                    if (prefs.getString(LAST_SLOT_KEY, null) == slotKey) {
                        prefs.edit()
                            .remove(LAST_SLOT_KEY)
                            .remove(LAST_TIME_MS_KEY)
                            .remove(LAST_PRAYER_NAME_KEY)
                            .remove(LAST_PRAYER_MS_KEY)
                            .apply()
                    }
                } catch (_: Exception) {
                }
            }
        }
    }

    private var mediaPlayer: MediaPlayer? = null
    private var activeAssetDescriptor: AssetFileDescriptor? = null
    private var playbackWakeLock: PowerManager.WakeLock? = null

    private val mainHandler = Handler(Looper.getMainLooper())

    private var lastStartElapsedMs: Long = -DUPLICATE_GUARD_MS
    private var lastStartedPrayer: String = ""
    private var playbackStartedElapsedMs: Long = 0L

    private var volumeBroadcastReceiver: BroadcastReceiver? = null
    private var mediaSession: MediaSession? = null
    private var audioFocusRequestObj: AudioFocusRequest? = null
    private val legacyAudioFocusListener = AudioManager.OnAudioFocusChangeListener { }

    private var initialAlarmVol = -1
    private val safetyAutoStopRunnable = Runnable {
        if (isPlayingNow || mediaPlayer != null) {
            stopAdhan(showPostDua = true)
        }
    }

    override fun onCreate() {
        super.onCreate()
        activeInstance = this
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(
        intent: Intent?,
        flags: Int,
        startId: Int
    ): Int {
        try {
            when (intent?.action) {

                ACTION_STOP -> {
                    releaseHandoffWakeLock()
                    val notifyFlutter =
                        intent.getBooleanExtra("notify_flutter", true)
                    stopAdhan(
                        showPostDua = true,
                        notifyFlutter = notifyFlutter
                    )
                    return START_NOT_STICKY
                }

                ACTION_PLAY -> {
                    acquirePlaybackWakeLock()
                    releaseHandoffWakeLock()

                    val prayerName =
                        intent.getStringExtra(EXTRA_PRAYER_NAME) ?: "الصلاة"

                    val prayerTime =
                        intent.getStringExtra(EXTRA_PRAYER_TIME) ?: ""

                    if (!isAdhanAllowed(prayerName)) {
                        stopAdhan(showPostDua = false)
                        return START_NOT_STICKY
                    }

                    val extraVol = if (intent.hasExtra(EXTRA_VOLUME)) {
                        intent.getDoubleExtra(EXTRA_VOLUME, -1.0)
                    } else {
                        -1.0
                    }

                    val resolvedVolume =
                        resolveAdhanVolume(prayerName, extraVol)

                    startAdhan(
                        prayerName,
                        prayerTime,
                        resolvedVolume
                    )
                }

                else -> {
                    releaseHandoffWakeLock()
                }
            }
        } catch (e: Exception) {
            releaseHandoffWakeLock()
            Log.e("AdhanPlaybackService", "onStartCommand error", e)
        }

        return START_NOT_STICKY
    }

    private fun isAdhanAllowed(prayerName: String): Boolean {
        return try {
            val prefs = getSharedPreferences(
                "FlutterSharedPreferences",
                Context.MODE_PRIVATE
            )

            val masterEnabled = prefs.getBoolean(
                MASTER_ENABLED_KEY,
                true
            )

            if (!masterEnabled) {
                return false
            }

            val audioEnabled = prefs.getBoolean(
                AUDIO_ENABLED_KEY,
                true
            )

            if (!audioEnabled) {
                return false
            }

            try {
                val disabledRaw = prefs.getString(
                    DISABLED_PRAYERS_KEY,
                    "[]"
                ) ?: "[]"
                val disabledArray = JSONArray(disabledRaw)
                for (i in 0 until disabledArray.length()) {
                    val disabledPrayer = disabledArray.optString(i)
                    if (disabledPrayer == prayerName) {
                        return false
                    }
                }
            } catch (_: Exception) {
            }

            true
        } catch (_: Exception) {
            true
        }
    }

    private fun resolveAdhanVolume(
        prayerName: String,
        extraVol: Double
    ): Float {

        if (extraVol in 0.0..1.0) {
            return extraVol.toFloat()
        }

        try {
            val prefs = getSharedPreferences(
                "FlutterSharedPreferences",
                Context.MODE_PRIVATE
            )

            val key = "$VOLUMES_PREF_PREFIX$prayerName"
            val raw = prefs.all[key]

            val saved = when (raw) {
                is Double -> raw
                is Float -> raw.toDouble()
                is Number -> raw.toDouble()
                is String -> raw
                    .removePrefix("VGhpcyBpcyB0aGUgcHJlZml4IGZvciBEb3VibGUu")
                    .trim()
                    .toDoubleOrNull()
                else -> null
            }

            if (saved != null && saved in 0.0..1.0) {
                return saved.toFloat()
            }
        } catch (_: Exception) {
        }

        return 0.85f
    }

    private fun openAdhanAssetDescriptor(): AssetFileDescriptor? {

        val candidates = mutableListOf<String>()

        try {
            val loader =
                FlutterInjector.instance().flutterLoader()

            loader.ensureInitializationComplete(
                applicationContext,
                null
            )

            candidates.add(
                loader.getLookupKeyForAsset(
                    "assets/audio/adhan_call.mp3"
                )
            )
        } catch (_: Exception) {
        }

        candidates.add("flutter_assets/assets/audio/adhan_call.mp3")
        candidates.add("assets/audio/adhan_call.mp3")

        for (path in candidates.distinct()) {
            try {
                return assets.openFd(path)
            } catch (_: Exception) {
            }
        }

        return null
    }

    private fun isPastVolumeGracePeriod(): Boolean {
        return (SystemClock.elapsedRealtime() - playbackStartedElapsedMs) >= 4500L
    }

    private fun acquireAdhanAudioFocus() {
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                    .setAudioAttributes(attrs)
                    .setOnAudioFocusChangeListener(legacyAudioFocusListener, mainHandler)
                    .build()
                audioFocusRequestObj = req
                am.requestAudioFocus(req)
            } else {
                @Suppress("DEPRECATION")
                am.requestAudioFocus(
                    legacyAudioFocusListener,
                    AudioManager.STREAM_ALARM,
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT
                )
            }
        } catch (_: Exception) {
        }
    }

    private fun abandonAdhanAudioFocus() {
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                audioFocusRequestObj?.let { am.abandonAudioFocusRequest(it) }
                audioFocusRequestObj = null
            } else {
                @Suppress("DEPRECATION")
                am.abandonAudioFocus(legacyAudioFocusListener)
            }
        } catch (_: Exception) {
        }
    }

    private fun acquirePlaybackWakeLock() {
        try {
            if (playbackWakeLock == null) {
                val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                playbackWakeLock = pm?.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK,
                    "azkari:adhan_playback_wl"
                )?.apply {
                    setReferenceCounted(false)
                }
            }
            if (playbackWakeLock?.isHeld != true) {
                playbackWakeLock?.acquire(6 * 60 * 1000L)
            }
        } catch (_: Exception) {
        }
    }

    private fun releasePlaybackWakeLock() {
        try {
            if (playbackWakeLock?.isHeld == true) {
                playbackWakeLock?.release()
            }
        } catch (_: Exception) {
        }
    }

    private fun registerVolumeButtonObserver() {
        unregisterVolumeButtonObserver()

        val audioManager = try {
            getSystemService(Context.AUDIO_SERVICE) as AudioManager
        } catch (_: Exception) {
            null
        }

        initialAlarmVol = try {
            audioManager?.getStreamVolume(AudioManager.STREAM_ALARM) ?: -1
        } catch (_: Exception) {
            -1
        }

        mainHandler.postDelayed({
            if (isPlayingNow && audioManager != null) {
                try {
                    initialAlarmVol = audioManager.getStreamVolume(AudioManager.STREAM_ALARM)
                } catch (_: Exception) {
                }
            }
        }, 3000L)

        try {
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(ctx: Context?, intent: Intent?) {
                    if (!isPlayingNow || !isPastVolumeGracePeriod()) return
                    val act = intent?.action ?: return
                    if (act == "android.media.VOLUME_CHANGED_ACTION") {
                        val streamType = intent.getIntExtra("android.media.EXTRA_VOLUME_STREAM_TYPE", -1)
                        if (streamType != AudioManager.STREAM_ALARM) return
                        val newVol = intent.getIntExtra("android.media.EXTRA_VOLUME_STREAM_VALUE", -1)
                        val prevVol = intent.getIntExtra("android.media.EXTRA_PREV_VOLUME_STREAM_VALUE", -1)
                        if (newVol >= 0 && prevVol >= 0 && newVol != prevVol && (initialAlarmVol < 0 || newVol != initialAlarmVol)) {
                            stopAllAndNotify(applicationContext, notifyFlutter = true)
                        }
                    }
                }
            }

            val filter = IntentFilter().apply {
                addAction("android.media.VOLUME_CHANGED_ACTION")
            }
            ContextCompat.registerReceiver(
                this,
                receiver,
                filter,
                ContextCompat.RECEIVER_EXPORTED
            )
            volumeBroadcastReceiver = receiver
        } catch (_: Exception) {
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            try {
                mediaSession?.release()
                val session = MediaSession(this, "azkari_adhan_session").apply {
                    @Suppress("DEPRECATION")
                    setFlags(
                        MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or
                            MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS
                    )
                    setPlaybackState(
                        PlaybackState.Builder()
                            .setActions(
                                PlaybackState.ACTION_STOP or
                                    PlaybackState.ACTION_PAUSE or
                                    PlaybackState.ACTION_PLAY_PAUSE
                            )
                            .setState(PlaybackState.STATE_PLAYING, 0L, 1.0f)
                            .build()
                    )
                    setCallback(object : MediaSession.Callback() {
                        override fun onStop() {
                            if (isPlayingNow && isPastVolumeGracePeriod()) {
                                stopAllAndNotify(applicationContext, notifyFlutter = true)
                            }
                        }

                        override fun onPause() {
                            if (isPlayingNow && isPastVolumeGracePeriod()) {
                                stopAllAndNotify(applicationContext, notifyFlutter = true)
                            }
                        }

                        override fun onMediaButtonEvent(mediaButtonIntent: Intent): Boolean {
                            val keyEvent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                mediaButtonIntent.getParcelableExtra(Intent.EXTRA_KEY_EVENT, KeyEvent::class.java)
                            } else {
                                @Suppress("DEPRECATION")
                                mediaButtonIntent.getParcelableExtra(Intent.EXTRA_KEY_EVENT)
                            }
                            if (
                                isPlayingNow &&
                                isPastVolumeGracePeriod() &&
                                keyEvent?.action == KeyEvent.ACTION_DOWN &&
                                (keyEvent.keyCode == KeyEvent.KEYCODE_VOLUME_UP ||
                                    keyEvent.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN ||
                                    keyEvent.keyCode == KeyEvent.KEYCODE_VOLUME_MUTE)
                            ) {
                                stopAllAndNotify(applicationContext, notifyFlutter = true)
                                return true
                            }
                            return super.onMediaButtonEvent(mediaButtonIntent)
                        }
                    }, mainHandler)
                    isActive = true
                }
                mediaSession = session
            } catch (_: Exception) {
            }
        }
    }

    private fun unregisterVolumeButtonObserver() {
        volumeBroadcastReceiver?.let { rec ->
            try {
                unregisterReceiver(rec)
            } catch (_: Exception) {
            }
            volumeBroadcastReceiver = null
        }

        mediaSession?.let { session ->
            try {
                session.isActive = false
                session.release()
            } catch (_: Exception) {
            }
            mediaSession = null
        }
    }

    private fun startAdhan(
        prayerName: String,
        prayerTime: String,
        volume: Float
    ) {

        synchronized(serviceLock) {
            val nowElapsed = SystemClock.elapsedRealtime()

            val guardWindow = if (prayerTime.isNotBlank()) {
                DUPLICATE_GUARD_MS
            } else {
                TEST_GUARD_MS
            }

            if (
                (isPlayingNow || mediaPlayer != null) &&
                prayerName == lastStartedPrayer &&
                (nowElapsed - lastStartElapsedMs) < guardWindow
            ) {
                return
            }

            if (
                prayerTime.isNotBlank() &&
                prayerName == lastStartedPrayer &&
                (nowElapsed - lastStartElapsedMs) < guardWindow
            ) {
                return
            }

            lastStartElapsedMs = nowElapsed
            lastStartedPrayer = prayerName
        }

        createNotificationChannel()

        val notification =
            createNotification(prayerName, prayerTime)

        val fgStarted = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                )
            } else {
                startForeground(
                    NOTIFICATION_ID,
                    notification
                )
            }
            true
        } catch (_: Exception) {
            try {
                startForeground(NOTIFICATION_ID, notification)
                true
            } catch (_: Exception) {
                false
            }
        }
        if (!fgStarted) {
            Log.w("AdhanPlaybackService", "startForeground blocked — triggering single USAGE_ALARM fallback for $prayerName $prayerTime")
            AdhanAlarmReceiver.showAlarmFallbackNotification(
                this,
                prayerName,
                prayerTime,
                offerPlayButton = true
            )
            stopAdhan(showPostDua = false, notifyFlutter = false, cancelFallbackAlert = false)
            return
        }

        AdhanAlarmReceiver.cancelFallbackNotification(this)
        try {
            val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIFICATION_ID, notification)
        } catch (_: Exception) {
        }

        stopPlayer(releaseWakeLock = false)

        val descriptor = try {
            openAdhanAssetDescriptor()
        } catch (_: Exception) {
            null
        }

        if (descriptor == null) {
            mainHandler.post {
                try {
                    Toast.makeText(
                        applicationContext,
                        "تعذر العثور على ملف صوت الأذان (assets/audio/adhan_call.mp3)",
                        Toast.LENGTH_SHORT
                    ).show()
                } catch (_: Exception) {
                }
            }
            AdhanAlarmReceiver.showAlarmFallbackNotification(
                this,
                prayerName,
                prayerTime,
                offerPlayButton = false
            )
            stopAdhan(showPostDua = false, notifyFlutter = false, cancelFallbackAlert = false)
            return
        }

        val safeVol = volume.coerceIn(0.0f, 1.0f)
        // منحنى سمعي طبيعي حتى يكون خفض الصوت (مثلاً 20%-50%) ملموساً بوضوح على قناة المنبّه
        val playerGain = (safeVol * safeVol).coerceIn(0.0f, 1.0f)
        if (safeVol <= 0.0f) {
            try {
                descriptor.close()
            } catch (_: Exception) {
            }
            Log.d("AdhanPlaybackService", "SKIP $prayerName vol=0")
            stopAdhan(showPostDua = false)
            return
        }

        if (descriptor.length != AssetFileDescriptor.UNKNOWN_LENGTH && descriptor.length <= 0L) {
            try {
                descriptor.close()
            } catch (_: Exception) {
            }
            Log.e("AdhanPlaybackService", "EMPTY_ADHAN_ASSET $prayerName $prayerTime")
            AdhanAlarmReceiver.showAlarmFallbackNotification(
                this,
                prayerName,
                prayerTime,
                offerPlayButton = false
            )
            stopAdhan(showPostDua = false, notifyFlutter = false, cancelFallbackAlert = false)
            return
        }

        acquirePlaybackWakeLock()

        mainHandler.post {
            closeActiveAssetDescriptor()
            activeAssetDescriptor = descriptor

            var player: MediaPlayer? = null
            try {
                player = MediaPlayer().apply {
                    setWakeMode(applicationContext, PowerManager.PARTIAL_WAKE_LOCK)

                    setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                            .build()
                    )

                    setDataSource(
                        descriptor.fileDescriptor,
                        descriptor.startOffset,
                        descriptor.length
                    )

                    setVolume(playerGain, playerGain)

                    setOnCompletionListener {
                        closeActiveAssetDescriptor()
                        stopAdhan(showPostDua = true)
                    }

                    setOnErrorListener { mp, _, _ ->
                        if (activeAssetDescriptor === descriptor) {
                            closeActiveAssetDescriptor()
                        }
                        if (mediaPlayer === mp) {
                            AdhanAlarmReceiver.showAlarmFallbackNotification(
                                this@AdhanPlaybackService,
                                prayerName,
                                prayerTime,
                                offerPlayButton = true
                            )
                            stopAdhan(showPostDua = false, notifyFlutter = false, cancelFallbackAlert = false)
                        }
                        true
                    }

                    setOnPreparedListener { mp ->
                        if (activeAssetDescriptor === descriptor) {
                            closeActiveAssetDescriptor()
                        }
                        if (mediaPlayer !== mp) {
                            try {
                                mp.release()
                            } catch (_: Exception) {
                            }
                            return@setOnPreparedListener
                        }
                        try {
                            mp.setVolume(playerGain, playerGain)
                            isPlayingNow = true
                            playbackStartedElapsedMs = SystemClock.elapsedRealtime()
                            acquireAdhanAudioFocus()
                            registerVolumeButtonObserver()
                            mp.start()
                            Log.d("AdhanPlaybackService", "PLAYING $prayerName $prayerTime vol=$safeVol")
                            mainHandler.removeCallbacks(safetyAutoStopRunnable)
                            mainHandler.postDelayed(safetyAutoStopRunnable, 5 * 60 * 1000L)
                            notifyFlutterStart(prayerName, prayerTime, true)
                        } catch (e: Exception) {
                            Log.e("AdhanPlaybackService", "START_ERR ${e.message}", e)
                            AdhanAlarmReceiver.showAlarmFallbackNotification(
                                this@AdhanPlaybackService,
                                prayerName,
                                prayerTime,
                                offerPlayButton = true
                            )
                            stopAdhan(showPostDua = false, notifyFlutter = false, cancelFallbackAlert = false)
                        }
                    }
                }

                mediaPlayer = player
                player.prepareAsync()
            } catch (e: Exception) {
                Log.e("AdhanPlaybackService", "PREP_ERR ${e.message}", e)
                if (mediaPlayer === player) {
                    mediaPlayer = null
                }
                try {
                    player?.release()
                } catch (_: Exception) {
                }
                if (activeAssetDescriptor === descriptor) {
                    closeActiveAssetDescriptor()
                } else {
                    try {
                        descriptor.close()
                    } catch (_: Exception) {
                    }
                }
                AdhanAlarmReceiver.showAlarmFallbackNotification(
                    this@AdhanPlaybackService,
                    prayerName,
                    prayerTime,
                    offerPlayButton = true
                )
                stopAdhan(showPostDua = false, notifyFlutter = false, cancelFallbackAlert = false)
            }
        }
    }

    private fun createNotification(
        prayerName: String,
        prayerTime: String
    ): Notification {

        val stopIntent = Intent(
            this,
            DhikrMediaActionReceiver::class.java
        ).apply {
            action = DhikrMediaActionReceiver.ACTION_STOP_ADHAN
        }

        val stopPendingIntent = PendingIntent.getBroadcast(
            this,
            7302,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or
                PendingIntent.FLAG_IMMUTABLE
        )

        val openIntent =
            packageManager.getLaunchIntentForPackage(packageName)

        val openPendingIntent = openIntent?.let {
            it.addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            )
            PendingIntent.getActivity(
                this,
                7303,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or
                    PendingIntent.FLAG_IMMUTABLE
            )
        }

        return NotificationCompat.Builder(this, CHANNEL_ID)

            .setSmallIcon(R.mipmap.ic_launcher)

            .setContentTitle("حان الآن موعد أذان $prayerName")

            .setContentText(
                if (prayerTime.isNotEmpty()) {
                    "وقت الصلاة: $prayerTime — اضغط إيقاف الأذان أو فتح التطبيق"
                } else {
                    "حان وقت الصلاة — اضغط إيقاف الأذان أو فتح التطبيق"
                }
            )

            .setPriority(NotificationCompat.PRIORITY_MAX)

            .setCategory(NotificationCompat.CATEGORY_ALARM)

            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)

            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)

            .setOngoing(true)

            .setAutoCancel(false)

            .setOnlyAlertOnce(false)

            .addAction(
                android.R.drawable.ic_media_pause,
                "إيقاف الأذان",
                stopPendingIntent
            )

            .apply {
                if (openPendingIntent != null) {
                    addAction(
                        android.R.drawable.ic_menu_view,
                        "فتح التطبيق",
                        openPendingIntent
                    )
                    setContentIntent(openPendingIntent)
                }
            }

            .build()
    }

    private fun showPostAdhanDuaNotification() {

        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        try {

            val manager =
                getSystemService(NOTIFICATION_SERVICE) as NotificationManager

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {

                manager.createNotificationChannel(
                    NotificationChannel(
                        DUA_CHANNEL_ID,
                        "دعاء ما بعد الأذان",
                        NotificationManager.IMPORTANCE_DEFAULT
                    )
                )
            }

            val duaText =
                "اللهم رب هذه الدعوة التامة والصلاة القائمة آت محمداً الوسيلة والفضيلة وابعثه مقاماً محموداً الذي وعدته"

            val openIntent =
                packageManager.getLaunchIntentForPackage(packageName)?.let {

                    PendingIntent.getActivity(
                        this,
                        7319,
                        it,
                        PendingIntent.FLAG_UPDATE_CURRENT or
                            PendingIntent.FLAG_IMMUTABLE
                    )
                }

            val notif = NotificationCompat.Builder(
                this,
                DUA_CHANNEL_ID
            )

                .setSmallIcon(R.mipmap.ic_launcher)

                .setContentTitle("دعاء بعد الأذان")

                .setContentText(duaText)

                .setStyle(
                    NotificationCompat.BigTextStyle()
                        .bigText(duaText)
                )

                .setPriority(NotificationCompat.PRIORITY_DEFAULT)

                .setAutoCancel(true)

                .apply {
                    if (openIntent != null) {
                        setContentIntent(openIntent)
                    }
                }

                .build()

            manager.notify(
                DUA_NOTIFICATION_ID,
                notif
            )

        } catch (_: Exception) {
        }
    }

    private fun createNotificationChannel() {

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {

            val channel = NotificationChannel(
                CHANNEL_ID,
                "أذان الصلاة",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {

                description = "إشعار تشغيل الأذان مع زر الإيقاف وفتح التطبيق"

                setSound(null, null)

                enableVibration(true)

                setShowBadge(true)

                setBypassDnd(true)

                lockscreenVisibility =
                    Notification.VISIBILITY_PUBLIC
            }

            val manager =
                getSystemService(NotificationManager::class.java)

            manager.createNotificationChannel(channel)
        }
    }

    private fun stopPlayer(releaseWakeLock: Boolean = true) {

        isPlayingNow = false
        mainHandler.removeCallbacks(safetyAutoStopRunnable)

        unregisterVolumeButtonObserver()
        abandonAdhanAudioFocus()
        if (releaseWakeLock) {
            releasePlaybackWakeLock()
        }

        try {
            mediaPlayer?.stop()
        } catch (_: Exception) {
        }

        try {
            mediaPlayer?.release()
        } catch (_: Exception) {
        }

        mediaPlayer = null
        closeActiveAssetDescriptor()
    }

    private fun closeActiveAssetDescriptor() {
        val desc = activeAssetDescriptor ?: return
        activeAssetDescriptor = null
        try {
            desc.close()
        } catch (_: Exception) {
        }
    }

    private fun stopAdhan(
        showPostDua: Boolean = true,
        notifyFlutter: Boolean = true,
        cancelFallbackAlert: Boolean = true
    ) {

        val wasActive =
            isPlayingNow || mediaPlayer != null

        lastStartedPrayer = ""

        stopPlayer(releaseWakeLock = true)

        try {
            DhikrOverlayService.hideActiveOverlay()
        } catch (_: Exception) {
        }

        try {
            DhikrOverlayReceiver.hideBannerOverlay(force = true)
        } catch (_: Exception) {
        }

        if (cancelFallbackAlert) {
            stopExternalAlarmPluginServices(applicationContext)
        } else {
            try {
                val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                nm.cancel(NOTIFICATION_ID)
            } catch (_: Exception) {
            }
        }

        if (showPostDua && wasActive) {
            showPostAdhanDuaNotification()
        }

        if (notifyFlutter) {
            notifyFlutterStop(applicationContext)
        }

        try {
            ServiceCompat.stopForeground(
                this,
                ServiceCompat.STOP_FOREGROUND_REMOVE
            )
        } catch (_: Exception) {
        }

        stopSelf()
    }

    override fun onDestroy() {

        stopPlayer(releaseWakeLock = true)
        releaseHandoffWakeLock()

        if (activeInstance === this) {
            activeInstance = null
        }

        super.onDestroy()
    }
}
