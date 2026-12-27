package com.example.muslim_adhkar

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.IBinder
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.animation.DecelerateInterpolator
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

class DhikrOverlayService : Service() {

    companion object {
        const val ACTION_SHOW = "com.example.muslim_adhkar.SHOW_OVERLAY"
        const val ACTION_HIDE = "com.example.muslim_adhkar.HIDE_OVERLAY"
        private const val CHANNEL_ID = "azkari_overlay_service_channel"
        private const val NOTIF_ID = 7070

        @Volatile
        private var activeInstance: DhikrOverlayService? = null

        fun hideActiveOverlay() {
            val inst = activeInstance ?: return
            inst.mainHandler.post {
                inst.removeOverlay()
                try {
                    ServiceCompat.stopForeground(inst, ServiceCompat.STOP_FOREGROUND_REMOVE)
                } catch (_: Exception) {
                }
                inst.stopSelf()
            }
        }
    }

    private var windowManager: WindowManager? = null
    private var overlayView: View? = null
    private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private val autoHideRunnable = Runnable {
        removeOverlay()
        try {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        } catch (_: Exception) {
        }
        stopSelf()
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
        if (intent?.action == ACTION_HIDE) {
            removeOverlay()
            try {
                ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
            } catch (_: Exception) {
            }
            stopSelf()
            return START_NOT_STICKY
        }

        if (intent?.action == ACTION_SHOW) {
            val isAdhanReq = intent.getBooleanExtra("isAdhan", false)
            val awake = DhikrOverlayReceiver.isPhoneAwakeAndUnlocked(this)
            if ((!isAdhanReq && !awake) || !hasOverlayPermission()) {
                ensureForegroundIfNeeded()
                try {
                    ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
                } catch (_: Exception) {
                }
                stopSelf()
                return START_NOT_STICKY
            }
            ensureForegroundIfNeeded()
            showOverlay(intent)
            return START_NOT_STICKY
        }

        stopSelf()
        return START_NOT_STICKY
    }

    private fun ensureForegroundIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "تنبيهات أذكاري العائمة",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "خدمة عرض التنبيه فوق التطبيقات"
                    setSound(null, null)
                    enableVibration(false)
                }
                nm.createNotificationChannel(channel)

                val notification: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
                    .setContentTitle("أذكاري")
                    .setContentText("تنبيه فوق التطبيقات")
                    .setSmallIcon(R.mipmap.ic_launcher)
                    .setOngoing(true)
                    .build()

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    startForeground(
                        NOTIF_ID,
                        notification,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                    )
                } else {
                    startForeground(NOTIF_ID, notification)
                }
            } catch (_: Exception) {
            }
        }
    }

    private fun hasOverlayPermission(): Boolean {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
            Settings.canDrawOverlays(this)
    }

    private fun dp(value: Int): Int {
        return (value * resources.displayMetrics.density).toInt()
    }

    private fun resolveTypeface(fontName: String, bold: Boolean): Typeface {
        return OverlayVisualHelper.resolveTypeface(this, fontName, bold)
    }

    private fun readPrefInt(
        prefs: android.content.SharedPreferences,
        key: String,
        fallback: Int
    ): Int {
        return try {
            val raw = prefs.all[key]
            when (raw) {
                is Number -> raw.toInt()
                is String -> raw.toIntOrNull() ?: fallback
                else -> fallback
            }
        } catch (_: Exception) {
            fallback
        }
    }

    private data class SerenityVisual(
        val symbol: String,
        val tintColor: Int,
        val virtue: String
    )

    private fun readPrefBool(
        prefs: android.content.SharedPreferences,
        key: String,
        fallback: Boolean
    ): Boolean {
        return try {
            val raw = prefs.all[key]
            when (raw) {
                is Boolean -> raw
                is String -> when (raw.trim().lowercase()) {
                    "true", "1" -> true
                    "false", "0" -> false
                    else -> fallback
                }
                else -> fallback
            }
        } catch (_: Exception) {
            fallback
        }
    }

    private fun classifySerenityDhikr(text: String): SerenityVisual {
        val t = text.trim()
        return when {
            t.contains("سبحان الله وبحمده") ||
                t.contains("سبحان الله العظيم") ||
                t.contains("الباقيات") ||
                t.contains("غرس") ||
                t.contains("نخلة") ||
                t.contains("الحمد لله") ->
                SerenityVisual("🌿", 0xFF10B981.toInt(), "غرس في الجنة بإذن الله")

            t.contains("أستغفر") ||
                t.contains("استغفر") ||
                t.contains("عفو") ||
                t.contains("كفارة") ||
                t.contains("سبحانك اللهم") ||
                t.contains("توب") ||
                t.contains("ذنب") ||
                t.contains("خطايا") ->
                SerenityVisual("✧", 0xFF38BDF8.toInt(), "سكينة ومغفرة بإذن الله")

            t.contains("صلّ") ||
                t.contains("صل على") ||
                t.contains("صلى الله") ||
                t.contains("النبي") ||
                t.contains("لا حول ولا قوة") ||
                t.contains("كنز") ->
                SerenityVisual("✦", 0xFFD4A349.toInt(), "بركة وحسنات مضاعفة بإذن الله")

            t.contains("لا إله إلا الله") ||
                t.contains("حسبنا الله") ||
                t.contains("أعوذ") ||
                t.contains("بسم الله الذي لا يضر") ||
                t.contains("يحفظ") ||
                t.contains("توكلت") ||
                t.contains("الكرسي") ->
                SerenityVisual("◌", 0xFF14B8A6.toInt(), "حفظ وطمأنينة وكفاية")

            else ->
                SerenityVisual("❀", 0xFFC08457.toInt(), "طمأنينة للقلب وذكر يبقى أثره")
        }
    }

    private fun triggerSerenityHaptic(anchorView: View) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                    vm?.defaultVibrator
                } else {
                    @Suppress("DEPRECATION")
                    getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                }
                if (vibrator != null && vibrator.hasVibrator()) {
                    vibrator.vibrate(VibrationEffect.createPredefined(VibrationEffect.EFFECT_TICK))
                    return
                }
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                @Suppress("DEPRECATION")
                val vibrator = getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                if (vibrator != null && vibrator.hasVibrator()) {
                    vibrator.vibrate(VibrationEffect.createOneShot(15L, 45))
                    return
                }
            }
            anchorView.performHapticFeedback(
                HapticFeedbackConstants.CLOCK_TICK,
                HapticFeedbackConstants.FLAG_IGNORE_VIEW_SETTING
            )
        } catch (_: Exception) {
        }
    }

    private fun playSerenityPulse(
        haloView: View,
        symbolView: TextView,
        cardView: View,
        withEntrance: Boolean
    ) {
        val interp = DecelerateInterpolator()
        try {
            if (withEntrance) {
                cardView.alpha = 0f
                cardView.translationY = dp(14).toFloat()
                cardView.animate()
                    .alpha(1f)
                    .translationY(0f)
                    .setDuration(280L)
                    .setInterpolator(interp)
                    .start()
            }

            haloView.animate().cancel()
            haloView.alpha = 0f
            haloView.scaleX = 0.98f
            haloView.scaleY = 0.98f
            haloView.animate()
                .alpha(0.85f)
                .scaleX(1.035f)
                .scaleY(1.035f)
                .setDuration(360L)
                .setInterpolator(interp)
                .withEndAction {
                    haloView.animate()
                        .alpha(0f)
                        .scaleX(1.0f)
                        .scaleY(1.0f)
                        .setDuration(520L)
                        .setInterpolator(interp)
                        .start()
                }
                .start()

            symbolView.animate().cancel()
            symbolView.visibility = View.VISIBLE
            symbolView.alpha = 0f
            symbolView.translationY = dp(6).toFloat()
            symbolView.scaleX = 0.78f
            symbolView.scaleY = 0.78f
            symbolView.animate()
                .alpha(0.95f)
                .translationY(-dp(28).toFloat())
                .scaleX(1.08f)
                .scaleY(1.08f)
                .setDuration(1450L)
                .setInterpolator(interp)
                .withEndAction {
                    symbolView.animate()
                        .alpha(0f)
                        .setDuration(220L)
                        .start()
                }
                .start()
        } catch (_: Exception) {
        }
    }

    private fun showOverlay(intent: Intent) {
        removeOverlay()

        val prefs = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
        val isAdhan = intent.getBooleanExtra("isAdhan", false)
        val title = intent.getStringExtra("title") ?: "ذكر الله"
        val body = intent.getStringExtra("body") ?: ""
        val shapeIndex = intent.getIntExtra("shapeIndex", 0)
        val placement = intent.getStringExtra("placement") ?: "أعلى الشاشة"
        val sideAlignment = intent.getStringExtra("sideAlignment") ?: "وسط"
        val iconShapeName = intent.getStringExtra("iconShapeName")
            ?: prefs.getString("flutter.iconShapeName", null)
            ?: if (isAdhan) "مسجد" else "هلال"
        val fontFamily = intent.getStringExtra("fontFamily")
            ?: prefs.getString("flutter.alertFontFamily", null)
            ?: "Cairo"
        val showOrnaments = intent.getBooleanExtra("showOrnaments", true)
        val borderLineStyle = intent.getIntExtra(
            "borderLineStyle",
            readPrefInt(prefs, "flutter.borderLineStyle", 1)
        ).coerceIn(0, 2)
        val scale = intent.getDoubleExtra("scale", 1.0).coerceIn(0.65, 1.35).toFloat()
        val durationSeconds = intent.getIntExtra(
            "durationSeconds",
            if (isAdhan) 0 else readPrefInt(prefs, "flutter.wirdDisplaySeconds", 12)
        )

        val defaultPrimary = if (isAdhan) 0xFF047857.toInt() else readPrefInt(prefs, "flutter.primaryColorValue", 0xFFEA580C.toInt())
        val defaultSurface = if (isAdhan) Color.WHITE else readPrefInt(prefs, "flutter.templateColorValue", Color.WHITE)
        val defaultBorder = if (isAdhan) 0xFFD97706.toInt() else defaultPrimary
        val defaultText = if (isAdhan) 0xFF102A27.toInt() else readPrefInt(prefs, "flutter.textColorValue", 0xFF0A192F.toInt())
        val defaultIcon = if (isAdhan) 0xFF047857.toInt() else readPrefInt(prefs, "flutter.iconColorValue", 0xFF14B8A6.toInt())

        val primaryColor = intent.getIntExtra("primaryColor", defaultPrimary)
        val surfaceColor = intent.getIntExtra("surfaceColor", defaultSurface)
        val borderColor = intent.getIntExtra("borderColor", defaultBorder)
        val textColor = intent.getIntExtra("textColor", defaultText)
        val iconColor = intent.getIntExtra("iconColor", defaultIcon)

        val wm = getSystemService(WINDOW_SERVICE) as WindowManager
        windowManager = wm

        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val verticalGravity = when (placement) {
            "أعلى الشاشة" -> Gravity.TOP
            "أسفل الشاشة" -> Gravity.BOTTOM
            else -> Gravity.CENTER_VERTICAL
        }
        val horizontalGravity = when (sideAlignment) {
            "يمين" -> Gravity.END
            "يسار" -> Gravity.START
            else -> Gravity.CENTER_HORIZONTAL
        }

        val maxWidthPx = (resources.displayMetrics.widthPixels - dp(20)).coerceAtLeast(dp(240))
        val params = WindowManager.LayoutParams(
            maxWidthPx,
            WindowManager.LayoutParams.WRAP_CONTENT,
            type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = verticalGravity or horizontalGravity
            y = if (verticalGravity == Gravity.CENTER_VERTICAL) 0 else dp(40)
        }

        val radiusDp = when (shapeIndex) {
            0 -> 28
            1 -> 18
            2 -> 10
            3 -> 28
            else -> 20
        }
        val strokeDp = when (borderLineStyle) {
            2 -> 3
            1 -> 2
            else -> 1
        }

        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutDirection = View.LAYOUT_DIRECTION_RTL
            setPadding(dp(18), dp(16), dp(18), dp(14))

            background = GradientDrawable().apply {
                setColor(surfaceColor)
                cornerRadius = dp(radiusDp).toFloat()
                setStroke(dp(strokeDp), borderColor)
            }

            elevation = dp(12).toFloat()
        }

        val headerRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, dp(8))
        }

        val bodyTextSp = (16.0f * scale).coerceIn(13.0f, 22.0f)
        val badgePx = dp((bodyTextSp * 1.90f).toInt().coerceIn(24, 42))
        val innerPad = (badgePx * 0.18f).toInt().coerceAtLeast(3)
        val iconBadge = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                setColor(iconColor)
                if (shapeIndex == 2) {
                    cornerRadius = dp(7).toFloat()
                } else {
                    shape = GradientDrawable.OVAL
                }
            }
            setPadding(innerPad, innerPad, innerPad, innerPad)
            addView(
                OverlayVectorIconView(
                    this@DhikrOverlayService,
                    iconShapeName,
                    OverlayVisualHelper.contrastingInkFor(iconColor)
                ),
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT
                )
            )
        }
        headerRow.addView(
            iconBadge,
            LinearLayout.LayoutParams(badgePx, badgePx).apply {
                marginEnd = dp(8)
            }
        )

        val titleView = TextView(this).apply {
            text = if (showOrnaments) "$title  ✦" else title
            textSize = (17.5f * scale).coerceIn(14.0f, 24.0f)
            setTextColor(primaryColor)
            typeface = resolveTypeface(fontFamily, bold = true)
            gravity = Gravity.CENTER_VERTICAL
        }
        headerRow.addView(titleView)

        val bodyView = TextView(this).apply {
            text = body
            textSize = bodyTextSp
            setTextColor(textColor)
            typeface = resolveTypeface(fontFamily, bold = false)
            gravity = Gravity.CENTER
            setLineSpacing(dp(4).toFloat(), 1f)
            setPadding(dp(4), dp(4), dp(4), dp(12))
        }

        val buttons = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }

        if (isAdhan) {
            val stopAdhanButton = Button(this).apply {
                text = "إيقاف الأذان"
                textSize = 13.5f
                setTextColor(Color.WHITE)
                typeface = resolveTypeface(fontFamily, bold = true)
                background = GradientDrawable().apply {
                    setColor(0xFFDC2626.toInt())
                    cornerRadius = dp(14).toFloat()
                }
                setOnClickListener {
                    AdhanPlaybackService.stopAllAndNotify(
                        this@DhikrOverlayService,
                        notifyFlutter = true
                    )
                    removeOverlay()
                    try {
                        ServiceCompat.stopForeground(this@DhikrOverlayService, ServiceCompat.STOP_FOREGROUND_REMOVE)
                    } catch (_: Exception) {
                    }
                    stopSelf()
                }
            }
            buttons.addView(
                stopAdhanButton,
                LinearLayout.LayoutParams(0, dp(44), 1.4f).apply {
                    marginEnd = dp(8)
                }
            )
        } else {
            val closeButton = Button(this).apply {
                text = "إغلاق"
                textSize = 13f * scale
                typeface = resolveTypeface(fontFamily, bold = true)
                setOnClickListener {
                    removeOverlay()
                    ServiceCompat.stopForeground(this@DhikrOverlayService, ServiceCompat.STOP_FOREGROUND_REMOVE)
                    stopSelf()
                }
            }
            buttons.addView(
                closeButton,
                LinearLayout.LayoutParams(0, dp(44), 1f).apply {
                    marginEnd = dp(8)
                }
            )
        }

        val openButton = Button(this).apply {
            text = "فتح التطبيق"
            textSize = 13f * scale
            setTextColor(primaryColor)
            typeface = resolveTypeface(fontFamily, bold = true)
            background = GradientDrawable().apply {
                setColor(0x14000000)
                cornerRadius = dp(14).toFloat()
                setStroke(1, primaryColor)
            }
            setOnClickListener {
                removeOverlay()
                packageManager.getLaunchIntentForPackage(packageName)?.let {
                    it.addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP
                    )
                    startActivity(it)
                }
                ServiceCompat.stopForeground(this@DhikrOverlayService, ServiceCompat.STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }

        buttons.addView(
            openButton,
            LinearLayout.LayoutParams(0, dp(44), 1f)
        )

        card.addView(headerRow)
        card.addView(bodyView)
        card.addView(buttons)

        val serenityMotionEnabled = !isAdhan &&
            readPrefBool(prefs, "flutter.serenityMotionEnabled", true)
        val serenityHapticEnabled = !isAdhan &&
            readPrefBool(prefs, "flutter.serenityHapticEnabled", true)

        val wrapper: View = if (serenityMotionEnabled) {
            val serenity = classifySerenityDhikr("$title $body")
            val tintWithAlpha = Color.argb(
                44,
                Color.red(serenity.tintColor),
                Color.green(serenity.tintColor),
                Color.blue(serenity.tintColor)
            )
            val haloView = View(this).apply {
                alpha = 0f
                background = GradientDrawable().apply {
                    setColor(tintWithAlpha)
                    cornerRadius = dp(radiusDp + 4).toFloat()
                    setStroke(dp(1), Color.argb(90, Color.red(serenity.tintColor), Color.green(serenity.tintColor), Color.blue(serenity.tintColor)))
                }
            }
            val floatingSymbol = TextView(this).apply {
                text = serenity.symbol
                textSize = 21f
                setTextColor(serenity.tintColor)
                gravity = Gravity.CENTER
                alpha = 0f
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            }
            val root = FrameLayout(this).apply {
                clipChildren = false
                clipToPadding = false
                setPadding(dp(16), dp(34), dp(16), dp(6))
                addView(
                    haloView,
                    FrameLayout.LayoutParams(
                        FrameLayout.LayoutParams.MATCH_PARENT,
                        FrameLayout.LayoutParams.MATCH_PARENT
                    )
                )
                addView(
                    card,
                    FrameLayout.LayoutParams(
                        FrameLayout.LayoutParams.MATCH_PARENT,
                        FrameLayout.LayoutParams.WRAP_CONTENT
                    )
                )
                addView(
                    floatingSymbol,
                    FrameLayout.LayoutParams(
                        FrameLayout.LayoutParams.WRAP_CONTENT,
                        FrameLayout.LayoutParams.WRAP_CONTENT,
                        Gravity.TOP or Gravity.CENTER_HORIZONTAL
                    ).apply {
                        topMargin = -dp(6)
                    }
                )
            }
            card.setOnClickListener {
                playSerenityPulse(haloView, floatingSymbol, card, withEntrance = false)
                if (serenityHapticEnabled) {
                    triggerSerenityHaptic(card)
                }
            }
            root.post {
                playSerenityPulse(haloView, floatingSymbol, card, withEntrance = true)
                if (serenityHapticEnabled) {
                    triggerSerenityHaptic(card)
                }
            }
            root
        } else {
            LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(16), 0, dp(16), 0)
                addView(card)
            }.also { plainRoot ->
                if (serenityHapticEnabled) {
                    plainRoot.post { triggerSerenityHaptic(card) }
                }
            }
        }

        try {
            overlayView = wrapper
            wm.addView(wrapper, params)
            if (!isAdhan && durationSeconds > 0) {
                val safeMs = durationSeconds.coerceIn(4, 180) * 1000L
                mainHandler.postDelayed(autoHideRunnable, safeMs)
            }
        } catch (_: Exception) {
            overlayView = null
        }
    }

    private fun removeOverlay() {
        mainHandler.removeCallbacks(autoHideRunnable)
        val view = overlayView ?: return
        try {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.KITKAT || view.isAttachedToWindow) {
                windowManager?.removeViewImmediate(view)
            }
        } catch (_: Exception) {
            try {
                windowManager?.removeView(view)
            } catch (_: Exception) {
            }
        } finally {
            overlayView = null
        }
    }

    override fun onDestroy() {
        removeOverlay()
        if (activeInstance === this) activeInstance = null
        super.onDestroy()
    }
}
