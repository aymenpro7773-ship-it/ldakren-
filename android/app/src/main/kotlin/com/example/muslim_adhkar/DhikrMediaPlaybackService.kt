package com.example.muslim_adhkar

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.content.res.AssetFileDescriptor
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.MediaPlayer
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.view.KeyEvent
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import io.flutter.FlutterInjector
import java.io.File

class DhikrMediaPlaybackService : Service() {

    companion object {
        const val ACTION_PLAY = "com.example.muslim_adhkar.MEDIA_PLAY"
        const val ACTION_TOGGLE = "com.example.muslim_adhkar.MEDIA_TOGGLE"
        const val ACTION_STOP = "com.example.muslim_adhkar.MEDIA_STOP"
        const val ACTION_BACK = "com.example.muslim_adhkar.MEDIA_BACK"
        const val ACTION_FORWARD = "com.example.muslim_adhkar.MEDIA_FORWARD"
        const val ACTION_HIDE_NOTIFICATION = "com.example.muslim_adhkar.MEDIA_HIDE_NOTIFICATION"

        private const val CHANNEL_ID = "dhikr_media_playback_channel_v2"
        private const val NOTIFICATION_ID = 7310
        private const val SEEK_STEP_MS = 15_000
        private const val WAKE_LOCK_TIMEOUT_MS = 90 * 60 * 1000L

        @Volatile
        private var activeInstance: DhikrMediaPlaybackService? = null

        @Volatile
        private var hasSession: Boolean = false

        @Volatile
        private var isPlayingFlag: Boolean = false

        @Volatile
        private var isBufferingFlag: Boolean = false

        @Volatile
        private var lastPlaybackFailed: Boolean = false

        @Volatile
        private var lastKnownPositionMs: Int = 0

        @Volatile
        private var lastKnownDurationMs: Int = 0

        @Volatile
        private var notificationHiddenByUser: Boolean = false

        fun readProgress(): Map<String, Int>? {
            val inst = activeInstance
            if (inst == null || !hasSession) return null
            val pos = try {
                val mp = inst.mediaPlayer
                if (mp != null && inst.isPrepared) {
                    val raw = mp.currentPosition.coerceAtLeast(0)
                    lastKnownPositionMs = raw
                    raw
                } else {
                    lastKnownPositionMs
                }
            } catch (_: Exception) {
                lastKnownPositionMs
            }
            val dur = try {
                val mp = inst.mediaPlayer
                if (mp != null && inst.isPrepared) {
                    val raw = mp.duration.coerceAtLeast(0)
                    if (raw > 0) lastKnownDurationMs = raw
                    lastKnownDurationMs
                } else {
                    lastKnownDurationMs
                }
            } catch (_: Exception) {
                lastKnownDurationMs
            }
            return mapOf(
                "positionMs" to pos.coerceIn(0, 86_400_000),
                "durationMs" to dur.coerceIn(0, 86_400_000),
                "isPlaying" to if (isPlayingFlag) 1 else 0,
                "isBuffering" to if (isBufferingFlag) 1 else 0
            )
        }

        fun seekTo(positionMs: Int): Boolean {
            val inst = activeInstance ?: return false
            val target = positionMs.coerceIn(0, 86_400_000)
            inst.mainHandler.post {
                inst.performSeek(target)
            }
            return true
        }

        fun didLastPlaybackFail(): Boolean = lastPlaybackFailed

        fun handleActionFromReceiver(action: String): Boolean {
            val inst = activeInstance ?: return false
            inst.mainHandler.post {
                inst.dispatchControlAction(action)
            }
            return true
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var mediaPlayer: MediaPlayer? = null
    private var activeAfd: AssetFileDescriptor? = null
    private var isPrepared: Boolean = false
    private var currentTitle: String = "مشغل الأذكار"
    private var currentTrackId: String = ""
    private var currentSource: String = ""
    private var playRequestSeq: Int = 0
    private var resumeAfterFocusGain: Boolean = false
    private var hasAudioFocus: Boolean = false

    private var wakeLock: PowerManager.WakeLock? = null
    private var mediaSession: MediaSession? = null
    private var audioFocusRequest: AudioFocusRequest? = null
    private var noisyReceiverRegistered: Boolean = false

    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY && isPlayingFlag) {
                pausePlayback()
            }
        }
    }

    private val audioFocusListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        when (focusChange) {
            AudioManager.AUDIOFOCUS_GAIN -> {
                try {
                    mediaPlayer?.setVolume(1.0f, 1.0f)
                } catch (_: Exception) {
                }
                if (resumeAfterFocusGain) {
                    resumeAfterFocusGain = false
                    resumePlayback()
                }
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                try {
                    mediaPlayer?.setVolume(0.28f, 0.28f)
                } catch (_: Exception) {
                }
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                if (isPlayingFlag) {
                    resumeAfterFocusGain = true
                    pausePlayback(keepFocus = true)
                }
            }
            AudioManager.AUDIOFOCUS_LOSS -> {
                resumeAfterFocusGain = false
                hasAudioFocus = false
                if (isPlayingFlag) {
                    pausePlayback(keepFocus = true)
                }
            }
        }
    }

    private val sessionTicker = object : Runnable {
        override fun run() {
            if (!hasSession || mediaPlayer == null) return
            try {
                if (isPrepared) {
                    lastKnownPositionMs = mediaPlayer?.currentPosition?.coerceAtLeast(0) ?: lastKnownPositionMs
                    updateMediaSessionState()
                }
            } catch (_: Exception) {
            }
            if (isPlayingFlag) {
                mainHandler.postDelayed(this, 1500L)
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        activeInstance = this
        createNotificationChannel()
        initMediaSession()
        registerNoisyReceiver()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: ACTION_TOGGLE

        if (action == ACTION_STOP) {
            if (!hasSession) {
                promoteToForeground()
            }
            stopEverythingAndSelf()
            return START_NOT_STICKY
        }

        if (action == ACTION_PLAY) {
            val assetPath = intent?.getStringExtra("assetPath")?.trim().orEmpty()
            val title = intent?.getStringExtra("title")?.trim().orEmpty().ifEmpty { "مشغل الأذكار" }
            val trackId = intent?.getStringExtra("trackId")?.trim().orEmpty()
            notificationHiddenByUser = false
            currentTitle = title
            currentTrackId = trackId

            // تشغيل الخدمة الأمامية فوراً قبل تجهيز الصوت لمنع استثناء Android 12–15
            if (!promoteToForeground()) {
                lastPlaybackFailed = true
                hasSession = false
                isBufferingFlag = false
                isPlayingFlag = false
                stopSelf()
                return START_NOT_STICKY
            }

            if (assetPath.isEmpty()) {
                lastPlaybackFailed = true
                stopEverythingAndSelf()
                return START_NOT_STICKY
            }

            startNewTrack(assetPath)
            return START_NOT_STICKY
        }

        if (!notificationHiddenByUser && hasSession) {
            promoteToForeground()
        } else if (!hasSession && (action == ACTION_TOGGLE || action == ACTION_BACK || action == ACTION_FORWARD)) {
            if (currentSource.isNotEmpty()) {
                promoteToForeground()
                startNewTrack(currentSource)
                return START_NOT_STICKY
            }
            // استدعاء startForeground قبل stopSelf يمنع استثناء ForegroundServiceDidNotStartInTimeException على Android 12+
            promoteToForeground()
            stopEverythingAndSelf()
            return START_NOT_STICKY
        }

        dispatchControlAction(action)
        return START_NOT_STICKY
    }

    private fun dispatchControlAction(action: String) {
        when (action) {
            ACTION_TOGGLE -> {
                if (isPlayingFlag) {
                    resumeAfterFocusGain = false
                    pausePlayback()
                } else {
                    resumePlayback()
                }
            }
            ACTION_BACK -> performSeekBy(-SEEK_STEP_MS)
            ACTION_FORWARD -> performSeekBy(SEEK_STEP_MS)
            ACTION_HIDE_NOTIFICATION -> hideNotificationOnly()
            ACTION_STOP -> stopEverythingAndSelf()
        }
    }

    private fun promoteToForeground(): Boolean {
        val notification = buildNotification()
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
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
    }

    private fun startNewTrack(source: String) {
        val reqSeq = ++playRequestSeq
        currentSource = source
        lastPlaybackFailed = false
        isPrepared = false
        isBufferingFlag = true
        isPlayingFlag = false
        hasSession = true
        lastKnownPositionMs = 0
        lastKnownDurationMs = 0
        resumeAfterFocusGain = false

        releasePlayerOnly()
        updateMediaSessionMetadata()
        updateMediaSessionState()
        refreshNotification()

        val isRemote = source.startsWith("http://", ignoreCase = true) ||
            source.startsWith("https://", ignoreCase = true)
        val isLocalFile = !isRemote && (
            source.startsWith("/") ||
                source.startsWith("file://", ignoreCase = true)
            )

        val mp = MediaPlayer()
        mediaPlayer = mp

        try {
            mp.setWakeMode(applicationContext, PowerManager.PARTIAL_WAKE_LOCK)
            mp.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
            )

            mp.setOnPreparedListener { player ->
                if (reqSeq != playRequestSeq || player !== mediaPlayer) return@setOnPreparedListener
                isPrepared = true
                isBufferingFlag = false
                lastKnownDurationMs = try {
                    player.duration.coerceAtLeast(0)
                } catch (_: Exception) {
                    0
                }
                updateMediaSessionMetadata()
                if (requestAudioFocus()) {
                    acquireWakeLock()
                    try {
                        player.setVolume(1.0f, 1.0f)
                        player.start()
                        isPlayingFlag = true
                    } catch (_: Exception) {
                        lastPlaybackFailed = true
                        stopEverythingAndSelf()
                        return@setOnPreparedListener
                    }
                    updateMediaSessionState()
                    refreshNotification()
                    scheduleTicker()
                } else {
                    isPlayingFlag = false
                    updateMediaSessionState()
                    refreshNotification()
                }
            }

            mp.setOnCompletionListener { player ->
                if (reqSeq != playRequestSeq || player !== mediaPlayer) return@setOnCompletionListener
                isPlayingFlag = false
                isBufferingFlag = false
                resumeAfterFocusGain = false
                lastKnownPositionMs = lastKnownDurationMs
                releaseWakeLock()
                abandonAudioFocus()
                mainHandler.removeCallbacks(sessionTicker)
                updateMediaSessionState()
                refreshNotification()
            }

            mp.setOnErrorListener { player, _, _ ->
                if (reqSeq != playRequestSeq || player !== mediaPlayer) return@setOnErrorListener true
                lastPlaybackFailed = true
                stopEverythingAndSelf()
                true
            }

            mp.setOnInfoListener { _, what, _ ->
                when (what) {
                    MediaPlayer.MEDIA_INFO_BUFFERING_START -> {
                        isBufferingFlag = true
                        updateMediaSessionState()
                        true
                    }
                    MediaPlayer.MEDIA_INFO_BUFFERING_END -> {
                        isBufferingFlag = false
                        updateMediaSessionState()
                        true
                    }
                    else -> false
                }
            }

            when {
                isRemote -> {
                    mp.setDataSource(source)
                }
                isLocalFile -> {
                    val cleanPath = if (source.startsWith("file://", ignoreCase = true)) {
                        android.net.Uri.parse(source).path ?: source.removePrefix("file://")
                    } else {
                        source
                    }
                    val file = File(cleanPath)
                    if (!file.exists() || !file.canRead()) {
                        throw IllegalStateException("Audio file not accessible")
                    }
                    mp.setDataSource(file.absolutePath)
                }
                else -> {
                    val afd = openFlutterAssetDescriptor(source)
                        ?: throw IllegalStateException("Asset not found: $source")
                    activeAfd = afd
                    mp.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
                }
            }

            mp.prepareAsync()
        } catch (_: Exception) {
            if (reqSeq == playRequestSeq) {
                lastPlaybackFailed = true
                stopEverythingAndSelf()
            }
        }
    }

    private fun openFlutterAssetDescriptor(rawPath: String): AssetFileDescriptor? {
        val clean = rawPath.trim().removePrefix("/").removePrefix("assets/")
        val candidates = linkedSetOf<String>()

        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.ensureInitializationComplete(applicationContext, null)
            candidates.add(loader.getLookupKeyForAsset("assets/$clean"))
            candidates.add(loader.getLookupKeyForAsset(clean))
        } catch (_: Exception) {
        }

        candidates.add("flutter_assets/assets/$clean")
        candidates.add("flutter_assets/$clean")
        candidates.add("assets/$clean")
        candidates.add(rawPath.trim())

        for (path in candidates) {
            if (path.isBlank()) continue
            try {
                return assets.openFd(path)
            } catch (_: Exception) {
            }
        }
        return null
    }

    private fun pausePlayback(keepFocus: Boolean = false) {
        val mp = mediaPlayer ?: return
        if (!isPrepared) return
        try {
            if (mp.isPlaying) {
                lastKnownPositionMs = mp.currentPosition.coerceAtLeast(0)
                mp.pause()
            }
        } catch (_: Exception) {
        }
        isPlayingFlag = false
        mainHandler.removeCallbacks(sessionTicker)
        releaseWakeLock()
        if (!keepFocus) {
            abandonAudioFocus()
        }
        updateMediaSessionState()
        refreshNotification()
    }

    private fun resumePlayback() {
        val mp = mediaPlayer
        if (mp == null) {
            if (currentSource.isNotEmpty()) {
                notificationHiddenByUser = false
                promoteToForeground()
                startNewTrack(currentSource)
            }
            return
        }
        if (!isPrepared) return

        if (requestAudioFocus()) {
            acquireWakeLock()
            try {
                if (lastKnownDurationMs > 0 && lastKnownPositionMs >= lastKnownDurationMs - 800) {
                    mp.seekTo(0)
                    lastKnownPositionMs = 0
                }
                mp.setVolume(1.0f, 1.0f)
                mp.start()
                isPlayingFlag = true
                if (!notificationHiddenByUser) {
                    promoteToForeground()
                }
            } catch (_: Exception) {
                lastPlaybackFailed = true
                stopEverythingAndSelf()
                return
            }
            updateMediaSessionState()
            refreshNotification()
            scheduleTicker()
        }
    }

    private fun performSeekBy(deltaMs: Int) {
        val mp = mediaPlayer ?: return
        if (!isPrepared) return
        val cur = try {
            mp.currentPosition.coerceAtLeast(0)
        } catch (_: Exception) {
            lastKnownPositionMs
        }
        performSeek(cur + deltaMs)
    }

    private fun performSeek(targetMs: Int) {
        val mp = mediaPlayer ?: return
        if (!isPrepared) return
        val maxDur = if (lastKnownDurationMs > 0) lastKnownDurationMs else targetMs.coerceAtLeast(0)
        val clamped = targetMs.coerceIn(0, maxDur)
        try {
            mp.seekTo(clamped)
            lastKnownPositionMs = clamped
        } catch (_: Exception) {
        }
        updateMediaSessionState()
        refreshNotification()
    }

    private fun hideNotificationOnly() {
        notificationHiddenByUser = true
        try {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_DETACH)
        } catch (_: Exception) {
        }
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(NOTIFICATION_ID)
        } catch (_: Exception) {
        }
    }

    private fun scheduleTicker() {
        mainHandler.removeCallbacks(sessionTicker)
        if (isPlayingFlag) {
            mainHandler.postDelayed(sessionTicker, 1500L)
        }
    }

    private fun requestAudioFocus(): Boolean {
        if (hasAudioFocus) return true
        return try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val res = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
                val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                    .setAudioAttributes(attrs)
                    .setAcceptsDelayedFocusGain(true)
                    .setOnAudioFocusChangeListener(audioFocusListener, mainHandler)
                    .build()
                audioFocusRequest = req
                am.requestAudioFocus(req)
            } else {
                @Suppress("DEPRECATION")
                am.requestAudioFocus(
                    audioFocusListener,
                    AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN
                )
            }
            hasAudioFocus = (res == AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
            hasAudioFocus
        } catch (_: Exception) {
            true
        }
    }

    private fun abandonAudioFocus() {
        hasAudioFocus = false
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                audioFocusRequest?.let { am.abandonAudioFocusRequest(it) }
                audioFocusRequest = null
            } else {
                @Suppress("DEPRECATION")
                am.abandonAudioFocus(audioFocusListener)
            }
        } catch (_: Exception) {
        }
    }

    private fun acquireWakeLock() {
        try {
            if (wakeLock == null) {
                val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                wakeLock = pm?.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK,
                    "azkari:dhikr_media_wl"
                )?.apply {
                    setReferenceCounted(false)
                }
            }
            if (wakeLock?.isHeld != true) {
                wakeLock?.acquire(WAKE_LOCK_TIMEOUT_MS)
            }
        } catch (_: Exception) {
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Exception) {
        }
    }

    private fun registerNoisyReceiver() {
        if (noisyReceiverRegistered) return
        try {
            ContextCompat.registerReceiver(
                this,
                noisyReceiver,
                IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY),
                ContextCompat.RECEIVER_NOT_EXPORTED
            )
            noisyReceiverRegistered = true
        } catch (_: Exception) {
        }
    }

    private fun unregisterNoisyReceiver() {
        if (!noisyReceiverRegistered) return
        try {
            unregisterReceiver(noisyReceiver)
        } catch (_: Exception) {
        }
        noisyReceiverRegistered = false
    }

    private fun initMediaSession() {
        try {
            val session = MediaSession(this, "azkari_dhikr_media_session").apply {
                @Suppress("DEPRECATION")
                setFlags(
                    MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or
                        MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS
                )
                setCallback(object : MediaSession.Callback() {
                    override fun onPlay() {
                        resumePlayback()
                    }

                    override fun onPause() {
                        resumeAfterFocusGain = false
                        pausePlayback()
                    }

                    override fun onStop() {
                        stopEverythingAndSelf()
                    }

                    override fun onSeekTo(pos: Long) {
                        performSeek(pos.coerceIn(0L, 86_400_000L).toInt())
                    }

                    override fun onRewind() {
                        performSeekBy(-SEEK_STEP_MS)
                    }

                    override fun onFastForward() {
                        performSeekBy(SEEK_STEP_MS)
                    }

                    override fun onMediaButtonEvent(mediaButtonIntent: Intent): Boolean {
                        val keyEvent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            mediaButtonIntent.getParcelableExtra(Intent.EXTRA_KEY_EVENT, KeyEvent::class.java)
                        } else {
                            @Suppress("DEPRECATION")
                            mediaButtonIntent.getParcelableExtra(Intent.EXTRA_KEY_EVENT)
                        }
                        if (keyEvent?.action == KeyEvent.ACTION_DOWN) {
                            when (keyEvent.keyCode) {
                                KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> {
                                    dispatchControlAction(ACTION_TOGGLE)
                                    return true
                                }
                                KeyEvent.KEYCODE_MEDIA_PLAY -> {
                                    resumePlayback()
                                    return true
                                }
                                KeyEvent.KEYCODE_MEDIA_PAUSE -> {
                                    resumeAfterFocusGain = false
                                    pausePlayback()
                                    return true
                                }
                                KeyEvent.KEYCODE_MEDIA_STOP -> {
                                    stopEverythingAndSelf()
                                    return true
                                }
                            }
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

    private fun updateMediaSessionMetadata() {
        val session = mediaSession ?: return
        try {
            session.setMetadata(
                MediaMetadata.Builder()
                    .putString(MediaMetadata.METADATA_KEY_TITLE, currentTitle)
                    .putString(MediaMetadata.METADATA_KEY_ARTIST, "أذكاري")
                    .putLong(MediaMetadata.METADATA_KEY_DURATION, lastKnownDurationMs.toLong())
                    .build()
            )
        } catch (_: Exception) {
        }
    }

    private fun updateMediaSessionState() {
        val session = mediaSession ?: return
        try {
            val stateCode = when {
                isBufferingFlag -> PlaybackState.STATE_BUFFERING
                isPlayingFlag -> PlaybackState.STATE_PLAYING
                hasSession -> PlaybackState.STATE_PAUSED
                else -> PlaybackState.STATE_STOPPED
            }
            session.setPlaybackState(
                PlaybackState.Builder()
                    .setActions(
                        PlaybackState.ACTION_PLAY or
                            PlaybackState.ACTION_PAUSE or
                            PlaybackState.ACTION_PLAY_PAUSE or
                            PlaybackState.ACTION_STOP or
                            PlaybackState.ACTION_SEEK_TO or
                            PlaybackState.ACTION_REWIND or
                            PlaybackState.ACTION_FAST_FORWARD
                    )
                    .setState(
                        stateCode,
                        lastKnownPositionMs.toLong(),
                        if (isPlayingFlag) 1.0f else 0.0f
                    )
                    .build()
            )
        } catch (_: Exception) {
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "مشغل الأذكار الصوتي",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "التحكم بتشغيل الأذكار من شريط الإشعارات وشاشة القفل"
                    setSound(null, null)
                    enableVibration(false)
                    setShowBadge(false)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                }
                nm.createNotificationChannel(channel)
            } catch (_: Exception) {
            }
        }
    }

    private fun buildActionPendingIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, DhikrMediaActionReceiver::class.java).apply {
            this.action = action
        }
        return PendingIntent.getBroadcast(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun buildNotification(): Notification {
        val openPending = packageManager.getLaunchIntentForPackage(packageName)?.let {
            it.addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            )
            PendingIntent.getActivity(
                this,
                7315,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        val backPi = buildActionPendingIntent(DhikrMediaActionReceiver.ACTION_MEDIA_BACK, 7311)
        val togglePi = buildActionPendingIntent(DhikrMediaActionReceiver.ACTION_MEDIA_TOGGLE, 7312)
        val fwdPi = buildActionPendingIntent(DhikrMediaActionReceiver.ACTION_MEDIA_FORWARD, 7313)
        val stopPi = buildActionPendingIntent(DhikrMediaActionReceiver.ACTION_MEDIA_STOP, 7314)

        val statusText = when {
            isBufferingFlag -> "جاري التحضير..."
            isPlayingFlag -> "جاري التشغيل في الخلفية"
            else -> "متوقف مؤقتاً"
        }

        val toggleIcon = if (isPlayingFlag) {
            android.R.drawable.ic_media_pause
        } else {
            android.R.drawable.ic_media_play
        }
        val toggleLabel = if (isPlayingFlag) "إيقاف مؤقت" else "تشغيل"

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val style = Notification.MediaStyle()
                .setShowActionsInCompactView(0, 1, 2)
            mediaSession?.sessionToken?.let { style.setMediaSession(it) }

            return Notification.Builder(this, CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(currentTitle)
                .setContentText(statusText)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setOnlyAlertOnce(true)
                .setOngoing(isPlayingFlag)
                .setShowWhen(false)
                .setContentIntent(openPending)
                .setDeleteIntent(stopPi)
                .addAction(
                    Notification.Action.Builder(
                        android.R.drawable.ic_media_rew,
                        "رجوع 15ث",
                        backPi
                    ).build()
                )
                .addAction(
                    Notification.Action.Builder(
                        toggleIcon,
                        toggleLabel,
                        togglePi
                    ).build()
                )
                .addAction(
                    Notification.Action.Builder(
                        android.R.drawable.ic_media_ff,
                        "تقديم 15ث",
                        fwdPi
                    ).build()
                )
                .addAction(
                    Notification.Action.Builder(
                        android.R.drawable.ic_menu_close_clear_cancel,
                        "إغلاق",
                        stopPi
                    ).build()
                )
                .setStyle(style)
                .build()
        }

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(currentTitle)
            .setContentText(statusText)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOnlyAlertOnce(true)
            .setOngoing(isPlayingFlag)
            .setShowWhen(false)
            .setContentIntent(openPending)
            .setDeleteIntent(stopPi)
            .addAction(android.R.drawable.ic_media_rew, "رجوع", backPi)
            .addAction(toggleIcon, toggleLabel, togglePi)
            .addAction(android.R.drawable.ic_media_ff, "تقديم", fwdPi)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "إغلاق", stopPi)
            .build()
    }

    private fun refreshNotification() {
        if (notificationHiddenByUser) return
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIFICATION_ID, buildNotification())
        } catch (_: Exception) {
        }
    }

    private fun releasePlayerOnly() {
        mainHandler.removeCallbacks(sessionTicker)
        isPrepared = false
        try {
            mediaPlayer?.stop()
        } catch (_: Exception) {
        }
        try {
            mediaPlayer?.release()
        } catch (_: Exception) {
        }
        mediaPlayer = null
        try {
            activeAfd?.close()
        } catch (_: Exception) {
        }
        activeAfd = null
    }

    private fun stopEverythingAndSelf() {
        playRequestSeq++
        hasSession = false
        isPlayingFlag = false
        isBufferingFlag = false
        resumeAfterFocusGain = false
        notificationHiddenByUser = false
        lastKnownPositionMs = 0
        lastKnownDurationMs = 0

        releasePlayerOnly()
        releaseWakeLock()
        abandonAudioFocus()
        updateMediaSessionState()

        try {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        } catch (_: Exception) {
        }
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(NOTIFICATION_ID)
        } catch (_: Exception) {
        }
        stopSelf()
    }

    override fun onDestroy() {
        releasePlayerOnly()
        releaseWakeLock()
        abandonAudioFocus()
        unregisterNoisyReceiver()
        try {
            mediaSession?.isActive = false
            mediaSession?.release()
        } catch (_: Exception) {
        }
        mediaSession = null
        hasSession = false
        isPlayingFlag = false
        isBufferingFlag = false
        if (activeInstance === this) {
            activeInstance = null
        }
        super.onDestroy()
    }
}
