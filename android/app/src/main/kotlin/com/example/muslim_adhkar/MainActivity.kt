package com.example.muslim_adhkar

import android.app.Activity
import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.PowerManager
import android.provider.Settings
import android.provider.OpenableColumns
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.Locale
import android.view.KeyEvent
import android.view.WindowManager
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.math.abs

class MainActivity : FlutterActivity() {
    private val overlayChannel = "muslim_adhkar/overlay_channel"
    private val adhanChannel = "muslim_adhkar/adhan_channel"
    private val deviceAudioChannel = "azkari/device_audio_picker"

    private val AUDIO_PICKER_REQUEST = 7582
    private var pendingAudioResult: MethodChannel.Result? = null

    private var overlayMethodChannel: MethodChannel? = null
    private var adhanMethodChannel: MethodChannel? = null

    private var pendingOverlay: Map<*, *>? = null
    private var pendingCategoryIndex: Int = -1
    private var pendingQuranPage: Int = -1
    private var overlayPermissionOnPreviousResume: Boolean? = null
    private var exactAlarmOnPreviousResume: Boolean? = null

    // ناطق صوتي محلي (بدون إنترنت) لتصحيح الكلمات عند غياب الصوت المحمّل
    private var offlineTts: TextToSpeech? = null
    private var offlineTtsInitInProgress: Boolean = false
    private var offlineTtsReady: Boolean = false
    private var offlineTtsArabicSupported: Boolean = false
    private val offlineTtsWaiters: MutableList<(Boolean) -> Unit> = mutableListOf()
    private val mainHandler by lazy { Handler(mainLooper) }
    private var pendingTtsResult: MethodChannel.Result? = null
    private var pendingTtsTimeout: Runnable? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            deviceAudioChannel
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickAudio" -> {
                    if (pendingAudioResult != null) {
                        result.error(
                            "PICKER_BUSY",
                            "يوجد طلب اختيار صوت قيد التنفيذ",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    try {
                        pendingAudioResult = result

                        val pickerIntent = Intent(
                            Intent.ACTION_OPEN_DOCUMENT
                        ).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "audio/*"
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }

                        startActivityForResult(
                            pickerIntent,
                            AUDIO_PICKER_REQUEST
                        )
                    } catch (e: Exception) {
                        pendingAudioResult = null
                        result.error(
                            "AUDIO_PICKER_ERROR",
                            e.message,
                            null
                        )
                    }
                }

                else -> result.notImplemented()
            }
        }

        val overlayMethod = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            overlayChannel
        )
        overlayMethodChannel = overlayMethod
        overlayMethod.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasOverlayPermission" -> {
                    result.success(hasOverlayPermission())
                }

                "hasExactAlarmPermission" -> {
                    result.success(canScheduleExactAlarms())
                }

                "isIgnoringBatteryOptimizations" -> {
                    result.success(isIgnoringBatteryOptimizations())
                }

                "requestIgnoreBatteryOptimizations" -> {
                    result.success(requestIgnoreBatteryOptimizations())
                }

                "consumePendingSection" -> {
                    val idx = pendingCategoryIndex
                    pendingCategoryIndex = -1
                    result.success(idx)
                }

                "consumePendingQuranPage" -> {
                    val p = pendingQuranPage
                    pendingQuranPage = -1
                    result.success(p)
                }

                "requestExactAlarmPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                        !canScheduleExactAlarms()
                    ) {
                        try {
                            startActivity(
                                Intent(
                                    Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                                    Uri.parse("package:$packageName")
                                )
                            )
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("EXACT_ALARM_SETTINGS_ERROR", e.message, null)
                        }
                    } else {
                        result.success(true)
                    }
                }

                "requestOverlayPermission" -> {
                    if (hasOverlayPermission()) {
                        result.success(true)
                    } else {
                        requestDrawOverlayPermission()
                        result.success(false)
                    }
                }

                "exportOwnApk" -> {
                    Thread {
                        try {
                            val srcPath = applicationInfo.sourceDir
                            if (srcPath.isNullOrBlank()) {
                                runOnUiThread {
                                    result.error("APK_NOT_FOUND", "مسار التطبيق غير متاح", null)
                                }
                                return@Thread
                            }
                            val srcApk = File(srcPath)
                            if (!srcApk.exists() || !srcApk.canRead()) {
                                runOnUiThread {
                                    result.error("APK_UNREADABLE", "تعذر قراءة ملف APK", null)
                                }
                                return@Thread
                            }
                            val shareDir = File(cacheDir, "share_plus").apply { mkdirs() }
                            val outApk = File(shareDir, "Azkari.apk")
                            srcApk.copyTo(outApk, overwrite = true)
                            runOnUiThread {
                                result.success(outApk.absolutePath)
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("EXPORT_APK_ERROR", e.message, null)
                            }
                        }
                    }.start()
                }

                "scheduleDailyWirdOverlay" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.success(false)
                    } else {
                        val colorName = args["colorName"]?.toString() ?: "ذهبي"
                        val palette = resolveColorsFromName(colorName)
                        val primaryCol = parseColorArg(args["primaryColor"]) ?: palette[0]
                        val templateCol = parseColorArg(args["templateColor"])
                            ?: parseColorArg(args["surfaceColor"])
                            ?: palette[1]
                        val borderCol = parseColorArg(args["borderColor"]) ?: palette[2]
                        val textCol = parseColorArg(args["textColor"]) ?: palette[3]
                        val iconCol = parseColorArg(args["iconColor"]) ?: primaryCol
                        DhikrOverlayScheduler.schedule(
                            context = this,
                            id = DhikrOverlayScheduler.WIRD_ID,
                            hour = (args["hour"] as? Number)?.toInt() ?: 20,
                            minute = (args["minute"] as? Number)?.toInt() ?: 0,
                            title = "ورد اليوم",
                            body = args["body"]?.toString() ?: "سبحان الله",
                            primaryColor = primaryCol,
                            surfaceColor = templateCol,
                            borderColor = borderCol,
                            textColor = textCol,
                            iconColor = iconCol,
                            fontFamily = args["fontFamily"]?.toString() ?: "Cairo",
                            isCompact = true,
                            style = "compact",
                            placement = args["placement"]?.toString() ?: "أعلى الشاشة",
                            sideAlignment = args["sideAlignment"]?.toString() ?: "وسط",
                            shapeIndex = (args["shapeIndex"] as? Number)?.toInt() ?: 0,
                            iconShapeName = args["iconShapeName"]?.toString() ?: "هلال",
                            showOrnaments = args["decoration"] as? Boolean ?: true,
                            allowLater = false,
                            scale = (args["scale"] as? Number)?.toDouble() ?: 0.72,
                            durationSeconds = (args["durationSeconds"] as? Number)?.toInt() ?: 12,
                            isWird = true,
                            snoozeMinutes = (args["snoozeMinutes"] as? Number)?.toInt() ?: 30,
                            progressiveHighlight = args["progressiveHighlight"] as? Boolean ?: true,
                            borderLineStyle = (args["borderLineStyle"] as? Number)?.toInt() ?: 1,
                            highlightColor = parseColorArg(args["highlightColor"]) ?: 0,
                            highlightSpeedMs = (args["highlightSpeedMs"] as? Number)?.toInt() ?: 220
                        )
                        result.success(true)
                    }
                }

                "scheduleWirdSnooze" -> {
                    val minutes = (call.argument<Number>("minutes")?.toInt() ?: 30).coerceIn(5, 240)
                    DhikrOverlayScheduler.scheduleOneOff(this, DhikrOverlayScheduler.WIRD_ID, minutes)
                    result.success(true)
                }

                "schedulePeriodicOverlay" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.success(false)
                    } else {
                        val colorName = args["colorName"]?.toString() ?: "فيروزي"
                        val palette = resolveColorsFromName(colorName)
                        val primaryCol = parseColorArg(args["primaryColor"]) ?: palette[0]
                        val templateCol = parseColorArg(args["templateColor"])
                            ?: parseColorArg(args["surfaceColor"])
                            ?: palette[1]
                        val borderCol = parseColorArg(args["borderColor"]) ?: palette[2]
                        val textCol = parseColorArg(args["textColor"]) ?: palette[3]
                        val iconCol = parseColorArg(args["iconColor"]) ?: primaryCol
                        DhikrOverlayScheduler.schedulePeriodic(
                            context = this,
                            intervalMinutes = (args["intervalMinutes"] as? Number)?.toInt() ?: 15,
                            primaryColor = primaryCol,
                            surfaceColor = templateCol,
                            borderColor = borderCol,
                            textColor = textCol,
                            iconColor = iconCol,
                            placement = args["placement"]?.toString() ?: "أعلى الشاشة",
                            sideAlignment = args["sideAlignment"]?.toString() ?: "وسط",
                            shapeIndex = (args["shapeIndex"] as? Number)?.toInt() ?: 0,
                            iconShapeName = args["iconShapeName"]?.toString() ?: "هلال",
                            fontFamily = args["fontFamily"]?.toString() ?: "Cairo",
                            showOrnaments = args["decoration"] as? Boolean ?: true,
                            scale = (args["scale"] as? Number)?.toDouble() ?: 0.72,
                            durationSeconds = (args["durationSeconds"] as? Number)?.toInt() ?: 12,
                            progressiveHighlight = args["progressiveHighlight"] as? Boolean ?: true,
                            borderLineStyle = (args["borderLineStyle"] as? Number)?.toInt() ?: 1,
                            highlightColor = parseColorArg(args["highlightColor"]) ?: 0,
                            highlightSpeedMs = (args["highlightSpeedMs"] as? Number)?.toInt() ?: 220
                        )
                        result.success(true)
                    }
                }

                "cancelPeriodicOverlay" -> {
                    DhikrOverlayScheduler.cancel(this, DhikrOverlayScheduler.PERIODIC_ID)
                    result.success(true)
                }

                "scheduleCircularOverlay" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.success(false)
                    } else {
                        val kind = args["overlayType"]?.toString() ?: "circle"
                        val colorName = args["colorName"]?.toString() ?: "ذهبي"
                        val palette = resolveColorsFromName(colorName)
                        val primaryCol = parseColorArg(args["primaryColor"]) ?: palette[0]
                        val templateCol = parseColorArg(args["templateColor"])
                            ?: parseColorArg(args["surfaceColor"])
                            ?: palette[1]
                        val borderCol = parseColorArg(args["borderColor"]) ?: palette[2]
                        val textCol = parseColorArg(args["textColor"]) ?: palette[3]
                        val iconCol = parseColorArg(args["iconColor"]) ?: primaryCol
                        DhikrOverlayScheduler.schedule(
                            context = this,
                            id = (args["id"] as? Number)?.toInt() ?: 8151,
                            hour = (args["hour"] as? Number)?.toInt() ?: 8,
                            minute = (args["minute"] as? Number)?.toInt() ?: 0,
                            title = args["title"]?.toString() ?: "أذكار اليوم",
                            body = args["body"]?.toString() ?: "",
                            primaryColor = primaryCol,
                            surfaceColor = templateCol,
                            borderColor = borderCol,
                            textColor = textCol,
                            iconColor = iconCol,
                            fontFamily = args["fontFamily"]?.toString() ?: "Cairo",
                            isCompact = false,
                            style = kind,
                            placement = args["placement"]?.toString() ?: "أعلى الشاشة",
                            sideAlignment = args["sideAlignment"]?.toString() ?: "وسط",
                            shapeIndex = (args["shapeIndex"] as? Number)?.toInt() ?: 0,
                            iconShapeName = args["iconShapeName"]?.toString() ?: "هلال",
                            showOrnaments = args["decoration"] as? Boolean ?: false,
                            allowLater = false,
                            scale = (args["scale"] as? Number)?.toDouble() ?: 0.95,
                            durationSeconds = (args["durationSeconds"] as? Number)?.toInt() ?: 0,
                            overlayType = kind,
                            sectionKey = args["sectionKey"]?.toString() ?: "",
                            audioAsset = args["audioAsset"]?.toString() ?: "",
                            dayOfWeek = (args["dayOfWeek"] as? Number)?.toInt() ?: 0,
                            progressiveHighlight = args["progressiveHighlight"] as? Boolean ?: true
                        )
                        result.success(true)
                    }
                }

                "cancelCircularOverlay" -> {
                    val id = (call.argument<Number>("id")?.toInt() ?: 8151)
                    DhikrOverlayScheduler.cancel(this, id)
                    result.success(true)
                }

                "cancelDailyWirdOverlay" -> {
                    DhikrOverlayScheduler.cancel(this, DhikrOverlayScheduler.WIRD_ID)
                    result.success(true)
                }

                "scheduleQuranWirdOverlay" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.success(false)
                    } else {
                        val colorName = args["colorName"]?.toString() ?: "زمردي"
                        val palette = resolveColorsFromName(colorName)
                        val primaryCol = parseColorArg(args["primaryColor"]) ?: palette[0]
                        val templateCol = parseColorArg(args["templateColor"])
                            ?: parseColorArg(args["surfaceColor"])
                            ?: palette[1]
                        val borderCol = parseColorArg(args["borderColor"]) ?: palette[2]
                        val textCol = parseColorArg(args["textColor"]) ?: palette[3]
                        val iconCol = parseColorArg(args["iconColor"]) ?: primaryCol
                        val page = ((args["quranPage"] as? Number)?.toInt() ?: 1).coerceIn(1, 604)
                        val goal = args["goal"]?.toString() ?: "صفحة يومياً"
                        DhikrOverlayScheduler.schedule(
                            context = this,
                            id = DhikrOverlayScheduler.QURAN_WIRD_ID,
                            hour = (args["hour"] as? Number)?.toInt() ?: 21,
                            minute = (args["minute"] as? Number)?.toInt() ?: 0,
                            title = "ورد القرآن الكريم",
                            body = "موعد ورد القرآن ($goal) — صفحة $page",
                            primaryColor = primaryCol,
                            surfaceColor = templateCol,
                            borderColor = borderCol,
                            textColor = textCol,
                            iconColor = iconCol,
                            fontFamily = args["fontFamily"]?.toString() ?: "Cairo",
                            isCompact = true,
                            style = "compact",
                            placement = args["placement"]?.toString() ?: "أعلى الشاشة",
                            sideAlignment = args["sideAlignment"]?.toString() ?: "وسط",
                            shapeIndex = (args["shapeIndex"] as? Number)?.toInt() ?: 0,
                            iconShapeName = args["iconShapeName"]?.toString() ?: "هلال",
                            showOrnaments = args["decoration"] as? Boolean ?: true,
                            allowLater = true,
                            scale = (args["scale"] as? Number)?.toDouble() ?: 0.78,
                            durationSeconds = ((args["durationSeconds"] as? Number)?.toInt() ?: 35).coerceAtLeast(25),
                            overlayType = "compact",
                            sectionKey = "quran",
                            isWird = false,
                            snoozeMinutes = 60,
                            progressiveHighlight = args["progressiveHighlight"] as? Boolean ?: true,
                            borderLineStyle = (args["borderLineStyle"] as? Number)?.toInt() ?: 1,
                            highlightColor = parseColorArg(args["highlightColor"]) ?: 0,
                            highlightSpeedMs = (args["highlightSpeedMs"] as? Number)?.toInt() ?: 220,
                            quranPage = page
                        )
                        result.success(true)
                    }
                }

                "cancelQuranWirdOverlay" -> {
                    DhikrOverlayScheduler.cancel(this, DhikrOverlayScheduler.QURAN_WIRD_ID)
                    result.success(true)
                }

                "playDhikrAudio" -> {
                    val args = call.arguments as? Map<*, *>
                    val assetPath = args?.get("assetPath")?.toString().orEmpty()
                    if (assetPath.isBlank()) {
                        result.success(false)
                    } else {
                        val intent = Intent(this, DhikrMediaPlaybackService::class.java).apply {
                            action = DhikrMediaPlaybackService.ACTION_PLAY
                            putExtra("assetPath", assetPath)
                            putExtra("title", args?.get("title")?.toString() ?: "مشغل الأذكار")
                            putExtra("trackId", args?.get("trackId")?.toString() ?: "")
                        }
                        try {
                            ContextCompat.startForegroundService(this, intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("AUDIO_START_ERROR", e.message, null)
                        }
                    }
                }

                "toggleDhikrAudio" -> {
                    val intent = Intent(this, DhikrMediaPlaybackService::class.java).apply {
                        action = DhikrMediaPlaybackService.ACTION_TOGGLE
                    }
                    try {
                        ContextCompat.startForegroundService(this, intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("AUDIO_TOGGLE_ERROR", e.message, null)
                    }
                }

                "stopDhikrAudio" -> {
                    val intent = Intent(this, DhikrMediaPlaybackService::class.java).apply {
                        action = DhikrMediaPlaybackService.ACTION_STOP
                    }
                    try { startService(intent) } catch (_: Exception) {}
                    result.success(true)
                }

                "getDhikrAudioProgress" -> {
                    result.success(DhikrMediaPlaybackService.readProgress())
                }

                "seekDhikrAudio" -> {
                    val positionMs = call.argument<Number>("positionMs")?.toInt() ?: 0
                    result.success(DhikrMediaPlaybackService.seekTo(positionMs))
                }

                "didDhikrAudioFail" -> {
                    result.success(DhikrMediaPlaybackService.didLastPlaybackFail())
                }

                "showCompactNotification",
                "showSmallNotification",
                "showPrimaryNotification",
                "showFloatingDhikr",
                "showAdhanOverlay",
                "showFloatingAdhan",
                "showOverlayAlert" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.error(
                            "INVALID_ARGUMENTS",
                            "بيانات الذكر غير صحيحة",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    val enrichedArgs = args.toMutableMap().apply {
                        if (call.method == "showAdhanOverlay" || call.method == "showFloatingAdhan") {
                            put("isAdhan", true)
                        } else {
                            putIfAbsent("isCompact", true)
                            putIfAbsent("style", "compact")
                        }
                    }

                    val isCircleOverlay = enrichedArgs["overlayType"]?.toString() == "circle"
                    if (enrichedArgs["isAdhan"] != true && !isCircleOverlay && !DhikrOverlayReceiver.isPhoneAwakeAndUnlocked(this)) {
                        result.success(false)
                    } else if (!hasOverlayPermission()) {
                        pendingOverlay = enrichedArgs
                        result.success(false)
                    } else {
                        dispatchOverlay(enrichedArgs)
                        result.success(true)
                    }
                }

                "isOfflineTtsAvailable" -> {
                    val force = call.argument<Boolean>("force") ?: false
                    ensureOfflineTtsReady(forceRefresh = force || !offlineTtsArabicSupported) { ok ->
                        runOnUiThread {
                            result.success(ok && offlineTtsArabicSupported)
                        }
                    }
                }

                "openOfflineTtsSettings" -> {
                    result.success(openSystemTtsSettings())
                }

                "installOfflineTtsVoice" -> {
                    result.success(openInstallTtsVoiceData())
                }

                "speakOfflineTts" -> {
                    val text = call.argument<String>("text")?.trim().orEmpty()
                    val rate = (call.argument<Number>("rate")?.toDouble() ?: 0.92)
                        .toFloat()
                        .coerceIn(0.6f, 1.4f)
                    if (text.isEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    speakOfflineArabic(text, rate, result)
                }

                "stopOfflineTts" -> {
                    stopOfflineTtsPlayback()
                    result.success(true)
                }

                "setKeepScreenOn" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    runOnUiThread {
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                    }
                    result.success(true)
                }

                "hideFloatingDhikr",
                "hideOverlay",
                "stopOverlayService",
                "hideAdhanOverlay",
                "hideFloatingAdhan" -> {
                    hideFloatingService()
                    DhikrOverlayReceiver.hideOverlay()
                    pendingOverlay = null
                    result.success(true)
                }

                else -> {
                    if (!handleOemAndKeepAliveCall(call, result)) {
                        result.notImplemented()
                    }
                }
            }
        }

        val adhanMethod = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            adhanChannel
        )
        adhanMethodChannel = adhanMethod
        AdhanPlaybackService.registerExternalStopListener {
            runOnUiThread {
                adhanMethodChannel?.invokeMethod("stopAdhanAudio", null)
            }
        }
        AdhanPlaybackService.registerExternalStartListener { prayerName, prayerTime, playAudio ->
            runOnUiThread {
                adhanMethodChannel?.invokeMethod(
                    "onNativeAdhanStarted",
                    mapOf(
                        "prayerName" to prayerName,
                        "prayerTime" to prayerTime,
                        "playAudio" to playAudio
                    )
                )
            }
        }
        adhanMethod.setMethodCallHandler { call, result ->
            when (call.method) {
                "playAdhan", "playAdhanAudio" -> {
                    val prayerName =
                        call.argument<String>("prayerName") ?: "الصلاة"
                    val prayerTime =
                        call.argument<String>("prayerTime") ?: ""
                    val volume = (call.argument<Number>("volume")?.toDouble() ?: 0.85)
                        .coerceIn(0.0, 1.0)

                    val intent = Intent(
                        this,
                        AdhanPlaybackService::class.java
                    ).apply {
                        action = AdhanPlaybackService.ACTION_PLAY
                        putExtra(AdhanPlaybackService.EXTRA_PRAYER_NAME, prayerName)
                        putExtra(AdhanPlaybackService.EXTRA_PRAYER_TIME, prayerTime)
                        putExtra("volume", volume)
                    }

                    try {
                        ContextCompat.startForegroundService(this, intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ADHAN_START_ERROR", e.message, null)
                    }
                }

                "stopAdhan", "stopAdhanAudio", "onAdhanDismissed", "stopNativeAdhanAndOverlay" -> {
                    stopAdhanServiceAndOverlay()
                    result.success(true)
                }

                "onAdhanTriggered" -> {
                    result.success(true)
                }

                "schedulePrayerTimes" -> {
                    val rawList = call.argument<List<*>>("prayers")
                    if (rawList == null || rawList.size != 5) {
                        result.error(
                            "INVALID_PRAYERS",
                            "يجب إرسال مواقيت الصلوات الخمس",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    try {
                        val prayers = rawList.map { rawItem ->
                            val item = rawItem as? Map<*, *>
                                ?: throw IllegalArgumentException("بيانات صلاة غير صحيحة")
                            val name = item["name"] as? String
                                ?: throw IllegalArgumentException("اسم الصلاة غير موجود")
                            val hour = (item["hour"] as? Number)?.toInt()
                                ?: throw IllegalArgumentException("ساعة الصلاة غير صحيحة")
                            val minute = (item["minute"] as? Number)?.toInt()
                                ?: throw IllegalArgumentException("دقيقة الصلاة غير صحيحة")
                            require(hour in 0..23 && minute in 0..59)
                            PrayerAlarmEntry(
                                name = name,
                                hour = hour,
                                minute = minute
                            )
                        }

                        AdhanScheduler.scheduleAllAsync(applicationContext, prayers, force = false)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SCHEDULE_ERROR", e.message, null)
                    }
                }

                "cancelPrayerTimes" -> {
                    stopAdhanServiceAndOverlay()
                    AdhanScheduler.cancelAllAsync(applicationContext)
                    result.success(true)
                }

                "isNativeAdhanPlaying" -> {
                    result.success(isAnyNativeOrAlarmAdhanActive())
                }

                else -> {
                    if (!handleOemAndKeepAliveCall(call, result)) {
                        result.notImplemented()
                    }
                }
            }
        }

        dispatchOpenSection(intent)
    }

    private fun handleOemAndKeepAliveCall(call: MethodCall, result: MethodChannel.Result): Boolean {
        return when (call.method) {
            "isAggressiveOemDevice" -> {
                result.success(OemPowerHelper.isAggressiveOem())
                true
            }
            "getOemDeviceInfo" -> {
                result.success(OemPowerHelper.getDeviceInfoMap(this))
                true
            }
            "openOemAutostartSettings" -> {
                result.success(OemPowerHelper.openAutostartSettings(this))
                true
            }
            "openOemBatterySettings" -> {
                result.success(OemPowerHelper.openOemBatterySettings(this))
                true
            }
            "openOemLockscreenSettings" -> {
                result.success(OemPowerHelper.openOemLockscreenSettings(this))
                true
            }
            "setKeepAliveEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: OemPowerHelper.isAggressiveOem()
                AdhanScheduler.setKeepAliveEnabled(applicationContext, enabled)
                result.success(true)
                true
            }
            "isKeepAliveEnabled" -> {
                result.success(AdhanScheduler.isKeepAliveEnabled(applicationContext))
                true
            }
            "isKeepAliveRunning" -> {
                result.success(AdhanKeepAliveService.isRunningNow)
                true
            }
            else -> false
        }
    }

    private fun stopAdhanServiceAndOverlay() {
        AdhanPlaybackService.stopAllAndNotify(this, notifyFlutter = false)
    }

    @Suppress("DEPRECATION")
    private fun isAnyNativeOrAlarmAdhanActive(): Boolean {
        if (AdhanPlaybackService.isPlayingNow) return true
        return try {
            val am = getSystemService(ACTIVITY_SERVICE) as? android.app.ActivityManager
            val running = am?.getRunningServices(100) ?: emptyList()
            running.any { info ->
                info.service.packageName == packageName &&
                    (info.service.className.contains("AlarmService", ignoreCase = true) ||
                        info.service.className.contains("com.gdelataillade.alarm", ignoreCase = true))
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun handleVolumeStopIfActive(): Boolean {
        val wasPlayingNativeOrAlarm = isAnyNativeOrAlarmAdhanActive()
        stopAdhanServiceAndOverlay()
        adhanMethodChannel?.invokeMethod("volumeStopAdhanRequested", null)
        return wasPlayingNativeOrAlarm
    }

    override fun onDestroy() {
        try {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } catch (_: Exception) {
        }
        shutdownOfflineTts()
        AdhanPlaybackService.registerExternalStopListener(null)
        AdhanPlaybackService.registerExternalStartListener(null)
        super.onDestroy()
    }

    private fun importSelectedAudio(uri: Uri): Map<String, String> {
        var originalName = "audio_${System.currentTimeMillis()}.mp3"

        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(
                        OpenableColumns.DISPLAY_NAME
                    )
                    if (index >= 0) {
                        originalName =
                            cursor.getString(index) ?: originalName
                    }
                }
            }
        } catch (_: Exception) {
        }

        val safeName = originalName
            .replace(Regex("[^\\p{L}\\p{N}._ -]"), "_")
            .trim()
            .ifEmpty { "audio.mp3" }

        val extension = safeName
            .substringAfterLast(".", "mp3")
            .lowercase()
            .takeIf { it.matches(Regex("[a-z0-9]{1,10}")) }
            ?: "mp3"

        val audioDirectory = File(filesDir, "imported_audio")

        if (!audioDirectory.exists() && !audioDirectory.mkdirs()) {
            throw Exception("تعذر إنشاء مجلد الملفات الصوتية")
        }

        val destination = File(
            audioDirectory,
            "audio_${System.currentTimeMillis()}.$extension"
        )

        contentResolver.openInputStream(uri)?.use { input ->
            destination.outputStream().use { output ->
                input.copyTo(output)
            }
        } ?: throw Exception("تعذر قراءة الملف الصوتي")

        return mapOf(
            "path" to destination.absolutePath,
            "name" to safeName
        )
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?
    ) {
        super.onActivityResult(requestCode, resultCode, data)

        if (requestCode != AUDIO_PICKER_REQUEST) return

        val callback = pendingAudioResult
        pendingAudioResult = null

        if (callback == null) return

        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            callback.success(null)
            return
        }

        try {
            val importedAudio = importSelectedAudio(data.data!!)
            callback.success(importedAudio)
        } catch (e: Exception) {
            callback.error(
                "AUDIO_IMPORT_ERROR",
                e.message ?: "تعذر استيراد الملف الصوتي",
                null
            )
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN &&
            (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP ||
                event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
        ) {
            if (handleVolumeStopIfActive()) {
                return true
            }
        }
        return super.dispatchKeyEvent(event)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if ((keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) &&
            (event == null || event.repeatCount == 0)
        ) {
            if (handleVolumeStopIfActive()) {
                return true
            }
        }
        return super.onKeyDown(keyCode, event)
    }

    private fun hasOverlayPermission(): Boolean {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
            Settings.canDrawOverlays(this)
    }

    private fun canScheduleExactAlarms(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val alarmManager = getSystemService(ALARM_SERVICE) as AlarmManager
        return alarmManager.canScheduleExactAlarms()
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    private fun requestIgnoreBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        if (isIgnoringBatteryOptimizations()) return true
        return try {
            val intent = Intent(
                Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                Uri.parse("package:$packageName")
            )
            startActivity(intent)
            true
        } catch (_: Exception) {
            try {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun requestDrawOverlayPermission() {
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            !Settings.canDrawOverlays(this)
        ) {
            val intent = Intent(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                Uri.parse("package:$packageName")
            )
            startActivity(intent)
        }
    }

    private fun parseColorArg(raw: Any?): Int? {
        if (raw == null) return null
        return when (raw) {
            is Number -> {
                val v = raw.toInt()
                if (v != 0) v else null
            }
            is String -> {
                val s = raw.trim()
                if (s.isEmpty()) return null
                try {
                    if (s.startsWith("#")) {
                        Color.parseColor(s)
                    } else if (s.startsWith("0x", ignoreCase = true)) {
                        val clean = s.substring(2)
                        val parsed = clean.toLong(16)
                        if (clean.length <= 6) (0xFF000000L or parsed).toInt() else parsed.toInt()
                    } else {
                        s.toLongOrNull()?.toInt()
                    }
                } catch (_: Exception) {
                    null
                }
            }
            else -> null
        }
    }

    private fun buildPaletteForAccent(accent: Int, darkText: Int): IntArray {
        return intArrayOf(
            accent,
            0xFFFFFFFF.toInt(),
            accent,
            darkText
        )
    }

    private fun resolveColorsFromName(colorName: String): IntArray {
        parseColorArg(colorName)?.let { parsed ->
            return buildPaletteForAccent(parsed, 0xFF111827.toInt())
        }

        return when (colorName.trim().lowercase()) {
            "برتقالي عصري", "برتقالي", "orange" -> buildPaletteForAccent(0xFFEA580C.toInt(), 0xFF331808.toInt())
            "بنفسجي سوسني", "بنفسجي", "أرجواني", "purple", "violet" -> buildPaletteForAccent(0xFF7E22CE.toInt(), 0xFF23153C.toInt())
            "رمادي ثلجي نيوني", "رمادي", "gray", "grey" -> buildPaletteForAccent(0xFF475569.toInt(), 0xFF0F172A.toInt())
            "بني متوهج", "بني", "دافئ", "brown", "warm" -> buildPaletteForAccent(0xFFB45309.toInt(), 0xFF291B10.toInt())
            "نيون مبيض", "أبيض", "white" -> buildPaletteForAccent(0xFF1E293B.toInt(), 0xFF0F172A.toInt())
            "دم الغزال", "وردي", "زهري", "أحمر", "red", "pink", "rose" -> buildPaletteForAccent(0xFFBE123C.toInt(), 0xFF3B0D18.toInt())
            "زمردي", "أخضر", "emerald", "green" -> buildPaletteForAccent(0xFF10B981.toInt(), 0xFF062E22.toInt())
            "فيروزي", "سماوي", "teal", "cyan", "sky" -> buildPaletteForAccent(0xFF14B8A6.toInt(), 0xFF0F2926.toInt())
            "كحلي", "نيلي", "أزرق", "navy", "blue", "indigo" -> buildPaletteForAccent(0xFF3B82F6.toInt(), 0xFF0F172A.toInt())
            "ذهبي", "عنبر", "gold", "amber" -> buildPaletteForAccent(0xFFF59E0B.toInt(), 0xFF1E1B12.toInt())
            else -> {
                val accents = intArrayOf(
                    0xFF10B981.toInt(),
                    0xFF14B8A6.toInt(),
                    0xFF3B82F6.toInt(),
                    0xFFF59E0B.toInt(),
                    0xFF7E22CE.toInt(),
                    0xFFBE123C.toInt(),
                    0xFFEA580C.toInt()
                )
                val idx = abs(colorName.hashCode()) % accents.size
                buildPaletteForAccent(accents[idx], 0xFF111827.toInt())
            }
        }
    }

    private fun dispatchOverlay(args: Map<*, *>) {
        if (args["isAdhan"] == true) {
            showFloatingService(args)
        } else {
            showCompactReceiver(args)
        }
    }

    private fun showCompactReceiver(args: Map<*, *>) {
        val colorName = args["colorName"]?.toString() ?: "فيروزي"
        val palette = resolveColorsFromName(colorName)
        val rawScale = (args["sizeScale"] as? Number)?.toFloat()
            ?: (args["scale"] as? Number)?.toFloat()
            ?: 0.72f

        val primaryCol = parseColorArg(args["primaryColor"]) ?: palette[0]
        val templateCol = parseColorArg(args["templateColor"])
            ?: parseColorArg(args["surfaceColor"])
            ?: palette[1]
        val borderCol = parseColorArg(args["borderColor"]) ?: palette[2]
        val textCol = parseColorArg(args["textColor"]) ?: palette[3]
        val iconCol = parseColorArg(args["iconColor"]) ?: primaryCol

        val intent = Intent(this, DhikrOverlayReceiver::class.java).apply {
            putExtra("title", args["title"]?.toString() ?: "ذكر الله")
            putExtra("body", args["body"]?.toString() ?: "")
            putExtra("shapeIndex", (args["shapeIndex"] as? Number)?.toInt() ?: 0)
            putExtra("placement", args["placement"]?.toString() ?: "أعلى الشاشة")
            putExtra("sideAlignment", args["sideAlignment"]?.toString() ?: "وسط")
            putExtra("colorName", colorName)
            putExtra("iconShapeName", args["iconShapeName"]?.toString() ?: "هلال")
            putExtra("fontFamily", args["fontFamily"]?.toString() ?: "Cairo")
            putExtra("sizeScale", rawScale)
            putExtra("scale", rawScale.toDouble())
            putExtra(
                "decoration",
                (args["decoration"] as? Boolean)
                    ?: (args["showOrnaments"] as? Boolean)
                    ?: true
            )
            putExtra(
                "progressiveHighlight",
                args["progressiveHighlight"] as? Boolean ?: true
            )
            putExtra("borderLineStyle", (args["borderLineStyle"] as? Number)?.toInt() ?: 1)
            putExtra("highlightColor", parseColorArg(args["highlightColor"]) ?: 0)
            putExtra("highlightSpeedMs", (args["highlightSpeedMs"] as? Number)?.toInt() ?: 220)
            putExtra(
                "durationSeconds",
                (args["durationSeconds"] as? Number)?.toInt() ?: 12
            )
            putExtra("overlayType", args["overlayType"]?.toString() ?: "compact")
            putExtra("sectionKey", args["sectionKey"]?.toString() ?: "")
            putExtra("audioAsset", args["audioAsset"]?.toString() ?: "")
            putExtra("isWird", args["isWird"] as? Boolean ?: false)
            putExtra("snoozeMinutes", (args["snoozeMinutes"] as? Number)?.toInt() ?: 30)
            putExtra("primaryColor", primaryCol)
            putExtra("surfaceColor", templateCol)
            putExtra("templateColor", templateCol)
            putExtra("borderColor", borderCol)
            putExtra("textColor", textCol)
            putExtra("iconColor", iconCol)
        }

        sendBroadcast(intent)
    }

    private fun showFloatingService(args: Map<*, *>) {
        val colorName = args["colorName"]?.toString() ?: "ذهبي"
        val palette = resolveColorsFromName(colorName)

        val rawScale = (args["sizeScale"] as? Number)?.toDouble()
            ?: (args["scale"] as? Number)?.toDouble()
            ?: 1.0

        val primaryCol = parseColorArg(args["primaryColor"]) ?: palette[0]
        val templateCol = parseColorArg(args["templateColor"])
            ?: parseColorArg(args["surfaceColor"])
            ?: palette[1]
        val borderCol = parseColorArg(args["borderColor"]) ?: palette[2]
        val textCol = parseColorArg(args["textColor"]) ?: palette[3]
        val iconCol = parseColorArg(args["iconColor"]) ?: primaryCol

        val intent = Intent(this, DhikrOverlayService::class.java).apply {
            action = DhikrOverlayService.ACTION_SHOW
            putExtra("isAdhan", args["isAdhan"] as? Boolean ?: false)
            putExtra("title", args["title"]?.toString() ?: "ذكر الله")
            putExtra("body", args["body"]?.toString() ?: "")
            putExtra("shapeIndex", (args["shapeIndex"] as? Number)?.toInt() ?: 0)
            putExtra("placement", args["placement"]?.toString() ?: "أعلى الشاشة")
            putExtra("sideAlignment", args["sideAlignment"]?.toString() ?: "وسط")
            putExtra("colorName", colorName)
            putExtra("iconShapeName", args["iconShapeName"]?.toString() ?: "مسجد")
            putExtra("fontFamily", args["fontFamily"]?.toString() ?: "Cairo")
            putExtra("scale", rawScale)
            putExtra("borderLineStyle", (args["borderLineStyle"] as? Number)?.toInt() ?: 1)
            putExtra("durationSeconds", (args["durationSeconds"] as? Number)?.toInt() ?: 12)
            putExtra(
                "showOrnaments",
                (args["decoration"] as? Boolean)
                    ?: (args["showOrnaments"] as? Boolean)
                    ?: true
            )
            putExtra("primaryColor", primaryCol)
            putExtra("surfaceColor", templateCol)
            putExtra("borderColor", borderCol)
            putExtra("textColor", textCol)
            putExtra("iconColor", iconCol)
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
        } catch (_: Exception) {
        }
    }

    private fun hideFloatingService() {
        DhikrOverlayService.hideActiveOverlay()
    }

    override fun onResume() {
        super.onResume()
        val overlayPermissionNow = hasOverlayPermission()
        val overlayPermissionBefore = overlayPermissionOnPreviousResume
        overlayPermissionOnPreviousResume = overlayPermissionNow

        val exactAlarmNow = canScheduleExactAlarms()
        val exactAlarmBefore = exactAlarmOnPreviousResume
        exactAlarmOnPreviousResume = exactAlarmNow

        if (overlayPermissionBefore == false && overlayPermissionNow) {
            overlayMethodChannel?.invokeMethod("overlayPermissionGranted", null)
        }
        if (exactAlarmBefore == false && exactAlarmNow) {
            AdhanScheduler.rescheduleSavedAsync(applicationContext, force = true)
            overlayMethodChannel?.invokeMethod("exactAlarmPermissionGranted", null)
        }
        if (overlayPermissionNow) {
            pendingOverlay?.let {
                dispatchOverlay(it)
                pendingOverlay = null
            }
        }
        AdhanKeepAliveService.syncState(applicationContext)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        dispatchOpenSection(intent)
    }

    private fun dispatchOpenSection(source: Intent?) {
        val categoryIndex = source?.getIntExtra("categoryIndex", -1) ?: -1
        if (categoryIndex < 0) return
        val dismissNotifId = source?.getIntExtra("dismissNotifId", -1) ?: -1
        if (dismissNotifId > 0) {
            try {
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                nm.cancel(dismissNotifId)
            } catch (_: Exception) {
            }
        }
        val quranPage = source?.getIntExtra("quranPage", -1) ?: -1
        pendingCategoryIndex = categoryIndex
        if (categoryIndex == 999) {
            pendingQuranPage = quranPage
            Handler(mainLooper).postDelayed({
                overlayMethodChannel?.invokeMethod(
                    "openQuranPage",
                    mapOf("page" to quranPage)
                )
            }, 90L)
            return
        }
        if (categoryIndex == 888) {
            Handler(mainLooper).postDelayed({
                overlayMethodChannel?.invokeMethod("openWirdSection", null)
            }, 90L)
            return
        }
        Handler(mainLooper).postDelayed({
            overlayMethodChannel?.invokeMethod(
                "openAdhkarSection",
                mapOf("categoryIndex" to categoryIndex)
            )
        }, 120L)
    }

    private fun resolvePendingTtsResult(spoken: Boolean) {
        mainHandler.post {
            pendingTtsTimeout?.let { mainHandler.removeCallbacks(it) }
            pendingTtsTimeout = null
            val res = pendingTtsResult
            pendingTtsResult = null
            if (res != null) {
                try {
                    res.success(spoken)
                } catch (_: Exception) {
                }
            }
        }
    }

    private fun openSystemTtsSettings(): Boolean {
        val candidates = listOf(
            Intent("com.android.settings.TTS_SETTINGS"),
            Intent(TextToSpeech.Engine.ACTION_INSTALL_TTS_DATA),
            Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
        )
        for (intent in candidates) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return true
            } catch (_: Exception) {
            }
        }
        return false
    }

    private fun openInstallTtsVoiceData(): Boolean {
        val candidates = listOf(
            Intent(TextToSpeech.Engine.ACTION_INSTALL_TTS_DATA).apply {
                setPackage("com.google.android.tts")
            },
            Intent(TextToSpeech.Engine.ACTION_INSTALL_TTS_DATA),
            Intent("com.android.settings.TTS_SETTINGS"),
        )
        for (intent in candidates) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return true
            } catch (_: Exception) {
            }
        }
        return openSystemTtsSettings()
    }

    private fun trySelectArabicLocale(tts: TextToSpeech): Boolean {
        val locales = listOf(
            Locale("ar"),
            Locale("ar", "SA"),
            Locale("ar", "EG"),
            Locale("ar", "AE"),
        )
        for (loc in locales) {
            val res = try {
                tts.setLanguage(loc)
            } catch (_: Exception) {
                TextToSpeech.LANG_NOT_SUPPORTED
            }
            if (res != TextToSpeech.LANG_MISSING_DATA &&
                res != TextToSpeech.LANG_NOT_SUPPORTED
            ) {
                return true
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            try {
                val arabicVoice = tts.voices?.firstOrNull { v ->
                    val lang = v.locale?.language?.lowercase(Locale.ROOT) ?: ""
                    lang == "ar" && !v.features.orEmpty().contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)
                }
                if (arabicVoice != null) {
                    tts.voice = arabicVoice
                    return true
                }
            } catch (_: Exception) {
            }
        }
        return false
    }

    private fun attachTtsListener(tts: TextToSpeech) {
        tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {}
            override fun onDone(utteranceId: String?) {
                resolvePendingTtsResult(true)
            }
            @Suppress("DEPRECATION")
            override fun onError(utteranceId: String?) {
                resolvePendingTtsResult(false)
            }
            override fun onError(utteranceId: String?, errorCode: Int) {
                resolvePendingTtsResult(false)
            }
        })
    }

    private fun finishOfflineTtsWaiters(ok: Boolean) {
        offlineTtsInitInProgress = false
        val waiters = offlineTtsWaiters.toList()
        offlineTtsWaiters.clear()
        waiters.forEach { it(ok) }
    }

    private fun tryInitOfflineTtsEngineQueue(
        queue: MutableList<String?>,
        firstAttempt: Boolean = false,
        knownEngines: MutableList<String> = mutableListOf(),
    ) {
        if (queue.isEmpty()) {
            offlineTtsReady = true
            offlineTtsArabicSupported = false
            finishOfflineTtsWaiters(offlineTts != null)
            return
        }
        val pkg = queue.removeAt(0)
        var candidate: TextToSpeech? = null
        try {
            val listener = TextToSpeech.OnInitListener { status ->
                mainHandler.post {
                    val tts = candidate
                    if (status == TextToSpeech.SUCCESS && tts != null) {
                        if (firstAttempt && knownEngines.isEmpty()) {
                            try {
                                val installed = tts.engines.mapNotNull { it.name }
                                val prioritized = installed.sortedBy {
                                    when (it) {
                                        "com.google.android.tts" -> 0
                                        else -> 1
                                    }
                                }
                                knownEngines.addAll(prioritized)
                                val currentDefault = try {
                                    tts.defaultEngine
                                } catch (_: Exception) {
                                    null
                                }
                                for (eng in prioritized) {
                                    if (eng != currentDefault && !queue.contains(eng)) {
                                        queue.add(eng)
                                    }
                                }
                            } catch (_: Exception) {
                            }
                        }

                        if (trySelectArabicLocale(tts)) {
                            if (offlineTts != null && offlineTts !== tts) {
                                try {
                                    offlineTts?.stop()
                                    offlineTts?.shutdown()
                                } catch (_: Exception) {
                                }
                            }
                            offlineTts = tts
                            attachTtsListener(tts)
                            offlineTtsReady = true
                            offlineTtsArabicSupported = true
                            finishOfflineTtsWaiters(true)
                            return@post
                        }

                        // هذا المحرك لا يدعم العربية: احتفظ به كمرجع فقط إن لم يوجد غيره وجرّب التالي
                        if (offlineTts == null) {
                            offlineTts = tts
                            attachTtsListener(tts)
                        } else {
                            try {
                                tts.stop()
                                tts.shutdown()
                            } catch (_: Exception) {
                            }
                        }
                    } else {
                        try {
                            tts?.shutdown()
                        } catch (_: Exception) {
                        }
                    }
                    tryInitOfflineTtsEngineQueue(queue, firstAttempt = false, knownEngines = knownEngines)
                }
            }
            candidate = if (pkg.isNullOrBlank()) {
                TextToSpeech(applicationContext, listener)
            } else {
                TextToSpeech(applicationContext, listener, pkg)
            }
        } catch (_: Exception) {
            try {
                candidate?.shutdown()
            } catch (_: Exception) {
            }
            tryInitOfflineTtsEngineQueue(queue, firstAttempt = false, knownEngines = knownEngines)
        }
    }

    private fun ensureOfflineTtsReady(
        forceRefresh: Boolean = false,
        onReady: (Boolean) -> Unit,
    ) {
        if (forceRefresh && !offlineTtsInitInProgress && !offlineTtsArabicSupported) {
            try {
                offlineTts?.stop()
                offlineTts?.shutdown()
            } catch (_: Exception) {
            }
            offlineTts = null
            offlineTtsReady = false
            offlineTtsArabicSupported = false
        }
        if (offlineTtsReady && (!forceRefresh || offlineTtsArabicSupported)) {
            onReady(offlineTts != null)
            return
        }
        offlineTtsWaiters.add(onReady)
        if (offlineTtsInitInProgress) return
        offlineTtsInitInProgress = true

        // جرّب المحرك الافتراضي أولاً ثم انتقل تلقائياً لمحرك Google TTS وبقية المحركات المثبتة بحثاً عن العربية
        val queue = mutableListOf<String?>(null, "com.google.android.tts")
        tryInitOfflineTtsEngineQueue(queue, firstAttempt = true)
    }

    private fun speakOfflineArabic(
        text: String,
        rate: Float,
        result: MethodChannel.Result
    ) {
        // إنهاء أي طلب نطق سابق حتى لا يتعلّق القناة أبداً
        resolvePendingTtsResult(false)
        ensureOfflineTtsReady { ok ->
            mainHandler.post {
                val tts = offlineTts
                if (!ok || tts == null || !offlineTtsArabicSupported) {
                    try {
                        result.success(false)
                    } catch (_: Exception) {
                    }
                    return@post
                }
                try {
                    tts.stop()
                    tts.setSpeechRate(rate)
                    tts.setPitch(1.0f)
                    val uttId = "azkari_corr_${System.currentTimeMillis()}"
                    pendingTtsResult = result
                    // مهلة أمان حتى لا ينتظر Flutter إلى الأبد إذا لم يُطلق المحرك onDone
                    val timeoutMs = (2500L + (text.length * 140L)).coerceIn(2500L, 12000L)
                    val timeoutTask = Runnable { resolvePendingTtsResult(true) }
                    pendingTtsTimeout = timeoutTask
                    mainHandler.postDelayed(timeoutTask, timeoutMs)

                    val speakStatus = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                        tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, uttId)
                    } else {
                        @Suppress("DEPRECATION")
                        tts.speak(text, TextToSpeech.QUEUE_FLUSH, null)
                    }
                    if (speakStatus == TextToSpeech.ERROR) {
                        resolvePendingTtsResult(false)
                    } else if (Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP) {
                        resolvePendingTtsResult(true)
                    }
                } catch (_: Exception) {
                    resolvePendingTtsResult(false)
                }
            }
        }
    }

    private fun stopOfflineTtsPlayback() {
        resolvePendingTtsResult(false)
        try {
            offlineTts?.stop()
        } catch (_: Exception) {
        }
    }

    private fun shutdownOfflineTts() {
        resolvePendingTtsResult(false)
        try {
            offlineTts?.stop()
            offlineTts?.shutdown()
        } catch (_: Exception) {
        }
        offlineTts = null
        offlineTtsReady = false
        offlineTtsArabicSupported = false
    }
}
