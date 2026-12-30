package com.example.muslim_adhkar

import android.Manifest
import android.animation.AnimatorSet
import android.animation.ObjectAnimator
import android.animation.ValueAnimator
import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.app.KeyguardManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Shader
import android.graphics.LinearGradient
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.LayerDrawable
import android.hardware.display.DisplayManager
import android.media.AudioManager
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.text.Layout
import android.text.Spannable
import android.text.SpannableString
import android.text.style.ForegroundColorSpan
import android.util.Log
import android.view.Display
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.view.animation.BounceInterpolator
import android.view.animation.DecelerateInterpolator
import android.view.animation.OvershootInterpolator
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.PI
import kotlin.math.abs

class DhikrOverlayReceiver : BroadcastReceiver() {

    companion object {
        private var overlayView: View? = null
        private var circleOverlayView: View? = null
        private var windowManager: WindowManager? = null
        private val mainHandler = Handler(Looper.getMainLooper())
        private var autoDismissRunnable: Runnable? = null
        private var highlightRunnable: Runnable? = null
        private var audioPollRunnable: Runnable? = null
        @Volatile
        private var isWirdActive: Boolean = false
        @Volatile
        private var activeWirdTimeoutMs: Long = 12_000L
        @Volatile
        private var lastWirdInteractionMs: Long = 0L

        private var effectBurstView: View? = null
        private var effectBurstCleanupRunnable: Runnable? = null

        private const val PREF_MOTION_ENABLED = "flutter.serenityMotionEnabled"
        private const val PREF_HAPTIC_ENABLED = "flutter.serenityHapticEnabled"
        private const val PREF_TAP_STYLE = "flutter.dhikrTapEffectStyle"
        private const val PREF_ENTRANCE_STYLE = "flutter.dhikrEntranceStyle"

        private fun isSalawatDhikr(text: String): Boolean {
            val t = text.trim()
            return t.contains("صلّ") ||
                t.contains("صل على") ||
                t.contains("صل وسلم") ||
                t.contains("صلى الله") ||
                t.contains("النبي") ||
                t.contains("رسول الله")
        }

        private fun readPrefBoolSafe(prefs: SharedPreferences, key: String, fallback: Boolean): Boolean {
            return try {
                when (val raw = prefs.all[key]) {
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

        private fun readPrefStringSafe(prefs: SharedPreferences, key: String, fallback: String): String {
            return try {
                val s = prefs.getString(key, fallback)
                if (s.isNullOrBlank()) fallback else s.trim()
            } catch (_: Exception) {
                fallback
            }
        }

        // VIBRATE-1: ذبذبة تأكيد خفيفة جداً (~190ms بشدة ناعمة) عند إتمام النقرة
        private fun triggerLightConfirmVibration(context: Context, view: View) {
            try {
                val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                if (am?.ringerMode == AudioManager.RINGER_MODE_SILENT) return
                val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
                } else {
                    @Suppress("DEPRECATION")
                    context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                }
                if (vibrator != null && vibrator.hasVibrator()) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        vibrator.vibrate(VibrationEffect.createOneShot(190L, 62))
                    } else {
                        @Suppress("DEPRECATION")
                        vibrator.vibrate(190L)
                    }
                    return
                }
                view.performHapticFeedback(
                    HapticFeedbackConstants.CLOCK_TICK,
                    HapticFeedbackConstants.FLAG_IGNORE_VIEW_SETTING
                )
            } catch (_: Exception) {
            }
        }

        private fun removeEffectBurstOverlay() {
            effectBurstCleanupRunnable?.let { mainHandler.removeCallbacks(it) }
            effectBurstCleanupRunnable = null
            val v = effectBurstView ?: return
            try {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.KITKAT || v.isAttachedToWindow) {
                    windowManager?.removeViewImmediate(v)
                }
            } catch (_: Exception) {
                try {
                    windowManager?.removeView(v)
                } catch (_: Exception) {
                }
            } finally {
                effectBurstView = null
            }
        }

        private class DhikrParticleBurstView(
            context: Context,
            private val styleKey: String,
            private val isSalawat: Boolean
        ) : View(context) {
            var progress: Float = 0f
                set(value) {
                    field = value.coerceIn(0f, 1f)
                    invalidate()
                }

            private val density = context.resources.displayMetrics.density
            private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
            private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
            private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                textAlign = Paint.Align.CENTER
                typeface = Typeface.DEFAULT_BOLD
            }
            private val starPath = Path()
            private val petalPath = Path()
            private val oval = RectF()

            private val fanAngles = floatArrayOf(
                -1.57f, -1.28f, -1.86f, -0.98f, -2.16f,
                -0.68f, -2.46f, -1.42f, -1.72f, -1.12f
            )
            private val fanSpeeds = floatArrayOf(
                1.00f, 0.90f, 0.92f, 0.84f, 0.86f,
                0.76f, 0.78f, 0.68f, 0.72f, 0.80f
            )

            private fun withAlpha(color: Int, alphaFrac: Float): Int {
                val a = (alphaFrac.coerceIn(0f, 1f) * 255f).toInt()
                return (color and 0x00FFFFFF) or (a shl 24)
            }

            private fun drawStar(canvas: Canvas, cx: Float, cy: Float, outerR: Float, points: Int, color: Int, alpha: Float) {
                if (alpha <= 0.02f || outerR <= 0.5f) return
                val innerR = outerR * if (points >= 8) 0.42f else 0.30f
                starPath.reset()
                val total = points * 2
                for (i in 0 until total) {
                    val r = if (i % 2 == 0) outerR else innerR
                    val ang = i * (PI / points) - (PI / 2.0)
                    val px = cx + (cos(ang) * r).toFloat()
                    val py = cy + (sin(ang) * r).toFloat()
                    if (i == 0) starPath.moveTo(px, py) else starPath.lineTo(px, py)
                }
                starPath.close()
                fillPaint.shader = null
                fillPaint.color = withAlpha(color, alpha)
                canvas.drawPath(starPath, fillPaint)
            }

            private fun drawCoin(canvas: Canvas, cx: Float, cy: Float, radius: Float, spin: Float, alpha: Float) {
                if (alpha <= 0.02f || radius <= 1f) return
                val cosVal = cos(spin.toDouble()).toFloat()
                val scaleX = abs(cosVal).coerceAtLeast(0.18f)
                canvas.save()
                canvas.translate(cx, cy)
                fillPaint.shader = RadialGradient(
                    0f, 0f, radius * 1.75f,
                    intArrayOf(withAlpha(0xFFFDE047.toInt(), alpha * 0.38f), withAlpha(0xFFFDE047.toInt(), 0f)),
                    floatArrayOf(0f, 1f), Shader.TileMode.CLAMP
                )
                canvas.drawCircle(0f, 0f, radius * 1.75f, fillPaint)
                canvas.scale(scaleX, 1f)
                fillPaint.shader = LinearGradient(
                    -radius, -radius, radius, radius,
                    intArrayOf(withAlpha(0xFFFEF08A.toInt(), alpha), withAlpha(0xFFF59E0B.toInt(), alpha), withAlpha(0xFFB45309.toInt(), alpha)),
                    floatArrayOf(0f, 0.52f, 1f), Shader.TileMode.CLAMP
                )
                canvas.drawCircle(0f, 0f, radius, fillPaint)
                val innerR = radius * 0.76f
                fillPaint.shader = RadialGradient(
                    -innerR * 0.25f, -innerR * 0.25f, innerR * 1.25f,
                    intArrayOf(withAlpha(0xFFFEF9C3.toInt(), alpha), withAlpha(0xFFF59E0B.toInt(), alpha)),
                    floatArrayOf(0f, 1f), Shader.TileMode.CLAMP
                )
                canvas.drawCircle(0f, 0f, innerR, fillPaint)
                drawStar(canvas, 0f, 0f, innerR * 0.50f, 4, 0xFFFEF08A.toInt(), alpha * 0.9f)
                canvas.restore()
            }

            private fun drawCrescent(canvas: Canvas, cx: Float, cy: Float, r: Float, alpha: Float) {
                if (alpha <= 0.02f || r <= 1f) return
                canvas.save()
                canvas.translate(cx, cy)
                canvas.rotate(-22f)
                fillPaint.shader = RadialGradient(
                    0f, 0f, r * 1.85f,
                    intArrayOf(withAlpha(0xFFFDE68A.toInt(), alpha * 0.34f), withAlpha(0xFFFDE68A.toInt(), 0f)),
                    floatArrayOf(0f, 1f), Shader.TileMode.CLAMP
                )
                canvas.drawCircle(0f, 0f, r * 1.85f, fillPaint)
                val outer = Path().apply { addCircle(0f, 0f, r, Path.Direction.CW) }
                val cut = Path().apply { addCircle(r * 0.36f, -r * 0.14f, r * 0.80f, Path.Direction.CW) }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
                    outer.op(cut, Path.Op.DIFFERENCE)
                }
                fillPaint.shader = null
                fillPaint.color = withAlpha(0xFFFEF08A.toInt(), alpha)
                canvas.drawPath(outer, fillPaint)
                canvas.restore()
            }

            private fun drawPearl(canvas: Canvas, cx: Float, cy: Float, r: Float, alpha: Float) {
                if (alpha <= 0.02f || r <= 0.8f) return
                fillPaint.shader = RadialGradient(
                    cx - r * 0.32f, cy - r * 0.32f, r * 1.35f,
                    intArrayOf(
                        withAlpha(0xFFFFFFFF.toInt(), alpha),
                        withAlpha(0xFFE2E8F0.toInt(), alpha),
                        withAlpha(0xFF94A3B8.toInt(), alpha * 0.88f)
                    ),
                    floatArrayOf(0f, 0.55f, 1f), Shader.TileMode.CLAMP
                )
                canvas.drawCircle(cx, cy, r, fillPaint)
                strokePaint.color = withAlpha(0xFFD4AF37.toInt(), alpha * 0.45f)
                strokePaint.strokeWidth = (1.0f * density).coerceAtLeast(0.8f)
                canvas.drawCircle(cx, cy, r, strokePaint)
            }

            private fun drawPetal(canvas: Canvas, cx: Float, cy: Float, r: Float, rotDeg: Float, color: Int, alpha: Float) {
                if (alpha <= 0.02f || r <= 1f) return
                canvas.save()
                canvas.translate(cx, cy)
                canvas.rotate(rotDeg)
                petalPath.reset()
                petalPath.moveTo(0f, -r)
                petalPath.cubicTo(r * 0.72f, -r * 0.4f, r * 0.65f, r * 0.7f, 0f, r)
                petalPath.cubicTo(-r * 0.65f, r * 0.7f, -r * 0.72f, -r * 0.4f, 0f, -r)
                petalPath.close()
                fillPaint.shader = null
                fillPaint.color = withAlpha(color, alpha)
                canvas.drawPath(petalPath, fillPaint)
                canvas.restore()
            }

            private fun drawHalo(canvas: Canvas, cx: Float, cy: Float, r: Float, color: Int, alpha: Float) {
                if (alpha <= 0.02f || r <= 1f) return
                strokePaint.color = withAlpha(color, alpha)
                strokePaint.strokeWidth = (2.0f * density).coerceAtLeast(1.2f)
                canvas.drawCircle(cx, cy, r, strokePaint)
            }

            private fun drawPlusOne(canvas: Canvas, cx: Float, cy: Float, sizePx: Float, alpha: Float) {
                if (alpha <= 0.02f) return
                val w = sizePx * 2.1f
                val h = sizePx * 1.35f
                oval.set(cx - w / 2f, cy - h / 2f, cx + w / 2f, cy + h / 2f)
                fillPaint.shader = null
                fillPaint.color = withAlpha(0xFFFEF9C3.toInt(), alpha * 0.94f)
                canvas.drawRoundRect(oval, h / 2f, h / 2f, fillPaint)
                strokePaint.color = withAlpha(0xFFD4AF37.toInt(), alpha * 0.85f)
                strokePaint.strokeWidth = (1.1f * density).coerceAtLeast(0.9f)
                canvas.drawRoundRect(oval, h / 2f, h / 2f, strokePaint)
                textPaint.color = withAlpha(0xFF92400E.toInt(), alpha)
                textPaint.textSize = sizePx * 0.82f
                canvas.drawText("+1", cx, cy + sizePx * 0.30f, textPaint)
            }

            private fun drawSingleShape(canvas: Canvas, style: String, cx: Float, cy: Float, r: Float, spin: Float, idx: Int, alpha: Float) {
                when (style) {
                    "coins" -> drawCoin(canvas, cx, cy, r, spin, alpha)
                    "stars" -> drawStar(canvas, cx, cy, r, if (idx % 2 == 0) 4 else 8, if (idx % 2 == 0) 0xFFFEF08A.toInt() else 0xFFFFFFFF.toInt(), alpha)
                    "crescents" -> drawCrescent(canvas, cx, cy, r * 0.95f, alpha)
                    "tasbih" -> drawPearl(canvas, cx, cy, r * 0.72f, alpha)
                    "dust" -> drawStar(canvas, cx, cy, r * 0.56f, 4, if (idx % 2 == 0) 0xFFFEF08A.toInt() else 0xFFFFFFFF.toInt(), alpha)
                    "petals" -> drawPetal(canvas, cx, cy, r * 0.90f, spin * 28f + idx * 36f, if (idx % 2 == 0) 0xFFFDF2F8.toInt() else 0xFF6EE7B7.toInt(), alpha)
                    "halos" -> drawHalo(canvas, cx, cy, r * 0.85f, if (idx % 2 == 0) 0xFFFDE68A.toInt() else 0xFF5EEAD4.toInt(), alpha)
                    "plus_one" -> drawPlusOne(canvas, cx, cy, r * 1.15f, alpha)
                    else -> {
                        // auto: مزيج هادئ من عملة ذهبية ونجمة ناعمة
                        if (idx % 2 == 0) drawCoin(canvas, cx, cy, r * 0.92f, spin, alpha)
                        else drawStar(canvas, cx, cy, r * 0.82f, 4, 0xFFFEF08A.toInt(), alpha)
                    }
                }
            }

            override fun onDraw(canvas: Canvas) {
                super.onDraw(canvas)
                val cx = width / 2f
                val baseY = height * 0.68f
                val t = progress
                // تصغير الحجم بنسبة ~18% وسرعة صعود أهدأ مع تلاشي أنعم
                val heroR = 16.5f * density

                if (isSalawat) {
                    // قاعدة الصلاة على النبي: 0ms-180ms شارة واحدة -> ثم تنقسم إلى 10 عناصر مع ×10
                    if (t < 0.18f) {
                        val p = t / 0.18f
                        val ease = 1f - (1f - p) * (1f - p)
                        val riseY = baseY - (22f * density * ease)
                        val pop = 0.55f + 0.58f * ease
                        drawSingleShape(canvas, styleKey, cx, riseY, heroR * pop, p * 3.0f, 0, 1f)
                    } else {
                        val bp = ((t - 0.18f) / 0.82f).coerceIn(0f, 1f)
                        val originY = baseY - 22f * density
                        val softFade = if (bp < 0.58f) 1f else (1f - (bp - 0.58f) / 0.42f)
                        val easeOut = 1f - (1f - bp) * (1f - bp)
                        for (i in 0 until 10) {
                            val ang = fanAngles[i]
                            val spd = fanSpeeds[i]
                            val dist = 80f * density * spd * easeOut
                            val px = cx + cos(ang) * dist * 1.06f
                            val py = originY + sin(ang) * dist * 0.90f + (36f * density * bp * bp)
                            val mr = (9.2f + (i % 3) * 1.1f) * density * (1f - bp * 0.22f)
                            drawSingleShape(canvas, styleKey, px, py, mr, bp * 6.0f + i * 0.5f, i, softFade)
                        }
                        // شارة ×10 بصرية فقط تتلاشى تدريجياً
                        val badgeAlpha = if (bp < 0.22f) bp / 0.22f else (1f - (bp - 0.22f) / 0.78f)
                        val badgeY = originY - (52f * density * easeOut) - 10f * density
                        oval.set(cx - 21f * density, badgeY - 12f * density, cx + 21f * density, badgeY + 12f * density)
                        fillPaint.shader = null
                        fillPaint.color = withAlpha(0xFF0F172A.toInt(), badgeAlpha * 0.74f)
                        canvas.drawRoundRect(oval, 12f * density, 12f * density, fillPaint)
                        strokePaint.color = withAlpha(0xFFD4AF37.toInt(), badgeAlpha * 0.92f)
                        strokePaint.strokeWidth = (1.3f * density).coerceAtLeast(1f)
                        canvas.drawRoundRect(oval, 12f * density, 12f * density, strokePaint)
                        textPaint.color = withAlpha(0xFFFEF08A.toInt(), badgeAlpha)
                        textPaint.textSize = 12.5f * density
                        canvas.drawText("×10", cx, badgeY + 4.4f * density, textPaint)
                    }
                } else {
                    // الوضع الطبيعي الهادئ لجميع الأذكار الأخرى
                    val riseEase = 1f - (1f - t) * (1f - t)
                    if (styleKey == "halos") {
                        for (i in 0 until 3) {
                            val local = ((t - i * 0.14f) / 0.72f).coerceIn(0f, 1f)
                            if (local > 0f) {
                                val fade = 1f - local
                                drawHalo(canvas, cx, baseY - 30f * density * local, (16f + 46f * local) * density, if (i % 2 == 0) 0xFFD4AF37.toInt() else 0xFF5EEAD4.toInt(), fade * 0.85f)
                            }
                        }
                    } else if (styleKey == "dust") {
                        val fade = if (t < 0.45f) 1f else (1f - (t - 0.45f) / 0.55f)
                        for (i in 0 until 12) {
                            val ang = i * (2f * PI.toFloat() / 12f)
                            val dist = (12f + 54f * riseEase * (0.7f + (i % 3) * 0.15f)) * density
                            val px = cx + cos(ang) * dist
                            val py = baseY - 28f * density * riseEase + sin(ang) * dist * 0.6f
                            drawStar(canvas, px, py, (4.2f + (i % 2) * 1.4f) * density, 4, if (i % 2 == 0) 0xFFFEF08A.toInt() else 0xFFFFFFFF.toInt(), fade * 0.88f)
                        }
                    } else if (styleKey == "tasbih") {
                        val fade = if (t < 0.55f) 1f else (1f - (t - 0.55f) / 0.45f)
                        val orbit = if (t < 0.45f) (t / 0.45f) else (1f - (t - 0.45f) * 0.35f)
                        for (i in 0 until 7) {
                            val ang = i * (2f * PI.toFloat() / 7f) + t * 1.1f
                            val dist = 34f * density * orbit
                            drawPearl(canvas, cx + cos(ang) * dist, baseY - 26f * density * riseEase + sin(ang) * dist * 0.72f, 5.8f * density, fade)
                        }
                    } else if (styleKey == "plus_one") {
                        val fade = if (t < 0.45f) 1f else (1f - (t - 0.45f) / 0.55f)
                        drawPlusOne(canvas, cx, baseY - 50f * density * riseEase, 14f * density, fade)
                    } else {
                        // coins / stars / crescents / petals / auto
                        if (t < 0.48f) {
                            val p = t / 0.48f
                            val ease = 1f - (1f - p) * (1f - p)
                            val y = baseY - (48f * density * ease)
                            drawSingleShape(canvas, styleKey, cx, y, heroR * (0.58f + 0.46f * ease), p * 6.0f, 0, 1f)
                        } else {
                            val bp = ((t - 0.48f) / 0.52f).coerceIn(0f, 1f)
                            val y0 = baseY - 48f * density
                            val fade = (1f - bp * bp).coerceIn(0f, 1f)
                            for (i in 0 until 7) {
                                val ang = i * (2f * PI.toFloat() / 7f)
                                val dist = (10f + 50f * (1f - (1f - bp) * (1f - bp))) * density
                                drawSingleShape(canvas, styleKey, cx + cos(ang) * dist, y0 + sin(ang) * dist - 8f * bp * density, 7.6f * density, bp * 4.5f + i, i + 1, fade)
                            }
                        }
                    }
                }
            }
        }

        private fun showEffectBurstOverlay(
            context: Context,
            centerX: Int,
            centerY: Int,
            dhikrText: String,
            styleKey: String
        ) {
            removeEffectBurstOverlay()
            val appCtx = context.applicationContext
            val wm = windowManager
                ?: (appCtx.getSystemService(Context.WINDOW_SERVICE) as? WindowManager)
                ?: return
            windowManager = wm
            val density = appCtx.resources.displayMetrics.density
            val screenW = appCtx.resources.displayMetrics.widthPixels
            val screenH = appCtx.resources.displayMetrics.heightPixels

            val salawat = isSalawatDhikr(dhikrText)
            val boxW = (240 * density).toInt()
            val boxH = (200 * density).toInt()
            val targetX = (centerX - boxW / 2).coerceIn(0, (screenW - boxW).coerceAtLeast(0))
            val targetY = (centerY - (boxH * 0.68f).toInt()).coerceIn(0, (screenH - boxH).coerceAtLeast(0))

            val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            } else {
                @Suppress("DEPRECATION")
                WindowManager.LayoutParams.TYPE_PHONE
            }
            val params = WindowManager.LayoutParams(
                boxW,
                boxH,
                type,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                    WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                    WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
                PixelFormat.TRANSLUCENT
            ).apply {
                gravity = Gravity.TOP or Gravity.LEFT
                x = targetX
                y = targetY
            }

            val burstView = DhikrParticleBurstView(appCtx, styleKey, salawat)
            try {
                effectBurstView = burstView
                wm.addView(burstView, params)
                val dur = if (salawat) 1150L else 1020L
                val animator = ValueAnimator.ofFloat(0f, 1f).apply {
                    duration = dur
                    interpolator = DecelerateInterpolator(1.05f)
                    addUpdateListener { va ->
                        burstView.progress = va.animatedValue as Float
                    }
                    addListener(object : AnimatorListenerAdapter() {
                        override fun onAnimationEnd(animation: Animator) {
                            removeEffectBurstOverlay()
                        }
                        override fun onAnimationCancel(animation: Animator) {
                            removeEffectBurstOverlay()
                        }
                    })
                }
                animator.start()
                val safety = Runnable { removeEffectBurstOverlay() }
                effectBurstCleanupRunnable = safety
                mainHandler.postDelayed(safety, dur + 250L)
            } catch (_: Exception) {
                removeEffectBurstOverlay()
            }
        }

        private const val CIRCLE_POS_X_KEY = "azkari_circle_pos_x_v1"
        private const val CIRCLE_POS_Y_KEY = "azkari_circle_pos_y_v1"

        private val HIGHLIGHT_PALETTE = intArrayOf(
            0xFFE11D48.toInt(),
            0xFF0D9488.toInt(),
            0xFFD97706.toInt(),
            0xFF2563EB.toInt(),
            0xFF7C3AED.toInt(),
            0xFF059669.toInt()
        )

        private val DEFAULT_PERIODIC_POOL = listOf(
            "سُبْحَانَ اللَّهِ وَبِحَمْدِهِ، سُبْحَانَ اللَّهِ الْعَظِيمِ.",
            "أَسْتَغْفِرُ اللَّهَ الْعَظِيمَ وَأَتُوبُ إِلَيْهِ.",
            "لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللَّهِ الْعَلِيِّ الْعَظِيمِ.",
            "اللَّهُمَّ صَلِّ وَسَلِّمْ وَبَارِكْ عَلَى نَبِيِّنَا مُحَمَّدٍ.",
            "لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ.",
            "سُبْحَانَ اللَّهِ، وَالْحَمْدُ لِلَّهِ، وَلَا إِلَهَ إِلَّا اللَّهُ، وَاللَّهُ أَكْبَرُ."
        )

        private fun isWirdBeingActivelyUsed(): Boolean {
            if (!isWirdActive || overlayView == null) return false
            val elapsed = System.currentTimeMillis() - lastWirdInteractionMs
            return elapsed in 0L until activeWirdTimeoutMs
        }

        private fun scheduleWirdInactivityDismiss(timeoutMs: Long) {
            autoDismissRunnable?.let { mainHandler.removeCallbacks(it) }
            activeWirdTimeoutMs = timeoutMs.coerceIn(4_000L, 300_000L)
            lastWirdInteractionMs = System.currentTimeMillis()
            autoDismissRunnable = null
        }

        fun hideBannerOverlay(force: Boolean = true) {
            if (!force && isWirdBeingActivelyUsed()) return
            autoDismissRunnable?.let { mainHandler.removeCallbacks(it) }
            autoDismissRunnable = null
            highlightRunnable?.let { mainHandler.removeCallbacks(it) }
            highlightRunnable = null
            isWirdActive = false
            try {
                overlayView?.let { view ->
                    view.animate().cancel()
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.KITKAT || view.isAttachedToWindow) {
                        windowManager?.removeViewImmediate(view)
                    }
                }
            } catch (_: Exception) {
                try {
                    overlayView?.let { windowManager?.removeView(it) }
                } catch (_: Exception) {
                }
            } finally {
                overlayView = null
            }
        }

        fun hideCircleOverlay() {
            audioPollRunnable?.let { mainHandler.removeCallbacks(it) }
            audioPollRunnable = null
            try {
                circleOverlayView?.let { view ->
                    view.animate().cancel()
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.KITKAT || view.isAttachedToWindow) {
                        windowManager?.removeViewImmediate(view)
                    }
                }
            } catch (_: Exception) {
                try {
                    circleOverlayView?.let { windowManager?.removeView(it) }
                } catch (_: Exception) {
                }
            } finally {
                circleOverlayView = null
            }
        }

        fun isPhoneAwakeAndUnlocked(context: Context): Boolean {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            if (pm?.isInteractive != true) return false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && pm.isDeviceIdleMode) {
                return false
            }
            val km = context.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
            if (km?.isKeyguardLocked == true) return false
            val dm = context.getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager
            val defaultDisplay = dm?.getDisplay(Display.DEFAULT_DISPLAY)
            if (defaultDisplay != null && defaultDisplay.state != Display.STATE_ON) {
                return false
            }
            return true
        }

        fun hideOverlay() {
            hideBannerOverlay(force = false)
        }
    }

    private fun readPrefInt(prefs: SharedPreferences, key: String, fallback: Int): Int {
        return try {
            when (val v = prefs.all[key]) {
                is Number -> v.toInt()
                is String -> v.toIntOrNull() ?: fallback
                else -> fallback
            }
        } catch (_: Exception) {
            fallback
        }
    }

    private fun readPrefLong(prefs: SharedPreferences, key: String, fallback: Long): Long {
        return try {
            when (val v = prefs.all[key]) {
                is Number -> v.toLong()
                is String -> v.toLongOrNull() ?: fallback
                else -> fallback
            }
        } catch (_: Exception) {
            fallback
        }
    }

    private fun parseColorFlexible(raw: Any?): Int? {
        return OverlayVisualHelper.parseColorFlexible(raw)
    }

    private fun isDarkColor(color: Int): Boolean {
        return OverlayVisualHelper.isDarkColor(color)
    }

    private fun wrapLp(): LinearLayout.LayoutParams {
        return LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        )
    }

    private class CircularRingView(
        context: Context,
        private val fillColor: Int,
        private val trackColor: Int,
        private val ringColor: Int,
        private val ringStrokePx: Float
    ) : View(context) {
        var progressFraction: Float = 0f
            set(value) {
                field = value.coerceIn(0f, 1f)
                invalidate()
            }

        private val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = fillColor
        }
        private val trackPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            color = trackColor
            strokeWidth = ringStrokePx
        }
        private val arcPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            color = ringColor
            strokeWidth = ringStrokePx
            strokeCap = Paint.Cap.ROUND
        }
        private val oval = RectF()

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val cx = width / 2f
            val cy = height / 2f
            val radius = (minOf(width, height) / 2f) - ringStrokePx
            if (radius <= 0f) return
            canvas.drawCircle(cx, cy, radius, bgPaint)
            oval.set(cx - radius, cy - radius, cx + radius, cy + radius)
            canvas.drawOval(oval, trackPaint)
            if (progressFraction > 0f) {
                canvas.drawArc(oval, -90f, progressFraction * 360f, false, arcPaint)
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == "com.example.muslim_adhkar.DISMISS_SECTION_NOTIF") {
            val cancelId = intent.getIntExtra("notifId", -1)
            DiagnosticLogger.log(context, "DHIKR", "DISMISS notifId=$cancelId")
            if (cancelId > 0) {
                try {
                    NotificationManagerCompat.from(context).cancel(cancelId)
                } catch (_: Exception) {
                }
            }
            hideCircleOverlay()
            return
        }
        val scheduledId = intent.getIntExtra("id", -1)
        val isPeriodic = intent.getBooleanExtra("isPeriodic", false)
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

        if (isPeriodic) {
            val periodicEnabled = prefs.getBoolean("flutter.azkari_notifications_enabled_v1", true)
            if (!periodicEnabled) return
        }

        if (scheduledId >= 0) {
            try {
                DhikrOverlayScheduler.reschedule(context.applicationContext, scheduledId)
            } catch (_: Exception) {
            }
        }

        val sectionKeyRaw = intent.getStringExtra("sectionKey") ?: ""
        val expectedDay = if (scheduledId == 8153 || sectionKeyRaw.equals("friday", ignoreCase = true)) {
            Calendar.FRIDAY
        } else {
            intent.getIntExtra("dayOfWeek", 0)
        }
        if (expectedDay in Calendar.SUNDAY..Calendar.SATURDAY) {
            val today = Calendar.getInstance().get(Calendar.DAY_OF_WEEK)
            if (today != expectedDay) return
        }

        val isWird = intent.getBooleanExtra("isWird", false)
        val isQuranWird = sectionKeyRaw.equals("quran", ignoreCase = true) ||
            scheduledId == DhikrOverlayScheduler.QURAN_WIRD_ID
        val isQiyamSection = sectionKeyRaw.equals("qiyam", ignoreCase = true) ||
            scheduledId == 8256
        val isSpecialSection = sectionKeyRaw.equals("morning", ignoreCase = true) ||
            sectionKeyRaw.equals("evening", ignoreCase = true) ||
            sectionKeyRaw.equals("friday", ignoreCase = true)
        val allowLater = intent.getBooleanExtra("allowLater", false) || isQuranWird
        val rawTitle = (intent.getStringExtra("title") ?: "ذكر الله").trim()
        val overlayType = intent.getStringExtra("overlayType") ?: "compact"
        val isPersistentCircle = overlayType == "circle"
        val shouldPersist = isPersistentCircle || isSpecialSection

        val awake = isPhoneAwakeAndUnlocked(context)
        DiagnosticLogger.log(
            context,
            "DHIKR",
            "FIRE id=$scheduledId sec=$sectionKeyRaw type=$overlayType periodic=$isPeriodic persist=$shouldPersist awake=$awake"
        )

        // الإشعارات العادية/الدورية لا تعمل أبداً والشاشة سكون أو مقفلة
        if (!shouldPersist && !isWird && !isQuranWird && !awake) {
            DiagnosticLogger.log(context, "DHIKR", "BLOCKED_SLEEP id=$scheduledId periodic=$isPeriodic")
            return
        }

        if (isPeriodic && scheduledId >= 0) {
            val nowMs = System.currentTimeMillis()
            val lastMs = readPrefLong(prefs, "flutter.azkari_last_periodic_ms_v1", 0L)
            if (lastMs > 0L && (nowMs - lastMs) in 0L..44_999L) return
            prefs.edit().putLong("flutter.azkari_last_periodic_ms_v1", nowMs).apply()
        }

        DhikrOverlayService.hideActiveOverlay()

        if (isPeriodic && !isWird && !isPersistentCircle && isWirdBeingActivelyUsed()) {
            return
        }

        var body: String
        var wirdRemaining = intent.getIntExtra("remainingCount", 100)
        var wirdTarget = intent.getIntExtra("targetCount", 100)

        var quranPage = intent.getIntExtra("quranPage", -1)
        if (isQuranWird) {
            val bmPage = readPrefInt(prefs, "flutter.quran_bookmark_page_v1", -1)
            val lastPage = readPrefInt(prefs, "flutter.quran_last_page_v1", 1)
            if (bmPage in 1..604) {
                quranPage = bmPage
            } else if (quranPage !in 1..604) {
                quranPage = lastPage.coerceIn(1, 604)
            }
            val goal = prefs.getString("flutter.quran_wird_reminder_goal_v1", "صفحة يومياً")
                ?: "صفحة يومياً"
            body = "موعد ورد القرآن ($goal) — صفحة $quranPage"
        } else if (isWird) {
            val snapshot = readWirdSnapshot(prefs)
            body = snapshot.first
            wirdRemaining = snapshot.second
            wirdTarget = snapshot.third
        } else if (isPeriodic || intent.getStringExtra("body") == "__PERIODIC__") {
            body = nextPeriodicDhikrText(prefs)
        } else {
            val rawBody = (intent.getStringExtra("body") ?: "").trim()
            body = if (rawBody.isNotEmpty()) rawBody else rawTitle
        }

        if (body.isEmpty()) return

        val lowerSection = sectionKeyRaw.lowercase()
        val isMorningSection = lowerSection == "morning" || lowerSection == "الصباح" || scheduledId == 8151
        val isEveningSection = lowerSection == "evening" || lowerSection == "المساء" || scheduledId == 8152
        val isFridaySection = lowerSection == "friday" || lowerSection == "الجمعة" || scheduledId == 8153
        val persistId = when {
            scheduledId > 0 -> scheduledId
            isMorningSection -> 8151
            isEveningSection -> 8152
            isFridaySection -> 8153
            isQuranWird -> DhikrOverlayScheduler.QURAN_WIRD_ID
            isWird -> DhikrOverlayScheduler.WIRD_ID
            else -> 8161
        }
        if (shouldPersist && isEveningSection) {
            try {
                val nm = NotificationManagerCompat.from(context)
                nm.cancel(8151)
                nm.cancel(28151)
            } catch (_: Exception) {
            }
        } else if (shouldPersist && isMorningSection) {
            try {
                val nm = NotificationManagerCompat.from(context)
                nm.cancel(8152)
                nm.cancel(28152)
            } catch (_: Exception) {
            }
        }

        val persistentBody = when {
            isMorningSection -> "حان وقت أذكار الصباح — اضغط لقراءة أذكار الصباح أو الاستماع لها"
            isEveningSection -> "حان وقت أذكار المساء — اضغط لقراءة أذكار المساء أو الاستماع لها"
            isFridaySection -> "يوم الجمعة — أكثروا من الصلاة على النبي ﷺ واقرأ سورة الكهف"
            isWird -> "$body (المتبقي: $wirdRemaining من $wirdTarget)"
            else -> body
        }

        val canOverlay = Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
            Settings.canDrawOverlays(context)

        // إذا لم تكن صلاحية الظهور فوق التطبيقات مفعّلة: نعرض إشعار النظام الثابت
        if (!canOverlay) {
            if (shouldPersist || isWird || isQuranWird || awake) {
                showFallbackNotification(
                    context = context,
                    title = rawTitle,
                    body = persistentBody,
                    id = persistId,
                    sectionKey = if (isWird) "wird" else if (isQuranWird) "quran" else sectionKeyRaw,
                    persistent = (shouldPersist || isWird || isQuranWird),
                    quranPage = if (isQuranWird) quranPage else -1
                )
            }
            return
        }

        // في وضع السكون: الورد وورد القرآن يظهران كإشعار ثابت ينتظر الضغط على «إلغاء»؛
        // أما الدائرة العائمة (الصباح/المساء/الجمعة) فتُرفق بالنافذة العائمة + الإشعار الثابت لتظهر خارجاً بمجرد فتح الشاشة
        if (!awake && (isWird || isQuranWird) && !shouldPersist) {
            showFallbackNotification(
                context = context,
                title = rawTitle,
                body = persistentBody,
                id = persistId,
                sectionKey = if (isWird) "wird" else "quran",
                persistent = true,
                quranPage = if (isQuranWird) quranPage else -1
            )
            return
        }

        val extras = intent.extras
        val rawScale = when {
            extras == null -> 0.85f
            extras.containsKey("sizeScale") -> (extras.get("sizeScale") as? Number)?.toFloat() ?: 0.85f
            extras.containsKey("scale") -> (extras.get("scale") as? Number)?.toFloat() ?: 0.85f
            else -> 0.85f
        }

        val normalizedScale = if (rawScale > 3.0f) rawScale / 100f else rawScale
        val sizeScale = normalizedScale.coerceIn(0.65f, 1.35f)

        val shapeIndex = intent.getIntExtra("shapeIndex", 0)
        val placement = intent.getStringExtra("placement") ?: "أعلى الشاشة"
        val sideAlignment = intent.getStringExtra("sideAlignment") ?: "وسط"
        val colorName = intent.getStringExtra("colorName") ?: "فيروزي"
        val iconShapeName = intent.getStringExtra("iconShapeName") ?: "هلال"
        val fontFamily = intent.getStringExtra("fontFamily") ?: "Cairo"
        val decorated = intent.getBooleanExtra("decoration", intent.getBooleanExtra("showOrnaments", true))
        val progressiveHighlight = intent.getBooleanExtra(
            "progressiveHighlight",
            prefs.getBoolean("flutter.progressiveHighlightEnabled", true)
        )
        val highlightSpeedMs = intent.getIntExtra(
            "highlightSpeedMs",
            readPrefInt(prefs, "flutter.highlightSpeedMs", 230)
        ).coerceIn(90, 650)
        val extraHighlightColor = parseColorFlexible(extras?.get("highlightColor"))
            ?: readPrefInt(prefs, "flutter.highlightColorValue", 0)
        val borderLineStyle = intent.getIntExtra(
            "borderLineStyle",
            readPrefInt(prefs, "flutter.borderLineStyle", if (decorated) 1 else 0)
        )
        val durationSeconds = intent.getIntExtra("durationSeconds", if (isQuranWird) 35 else 12)
            .let { if (isQuranWird) it.coerceIn(25, 300) else it.coerceIn(4, 300) }
        val snoozeMinutes = intent.getIntExtra("snoozeMinutes", 60).coerceIn(15, 180)

        val extraBorder = parseColorFlexible(extras?.get("borderColor")) ?: 0
        val accentColor = if (extraBorder != 0) extraBorder else resolveColor(colorName)
        val templateColor = parseColorFlexible(extras?.get("templateColor"))
            ?: parseColorFlexible(extras?.get("surfaceColor"))
            ?: Color.WHITE
        val textColor = parseColorFlexible(extras?.get("textColor")) ?: 0xFF0A192F.toInt()
        val iconColor = parseColorFlexible(extras?.get("iconColor")) ?: accentColor
        val audioAsset = intent.getStringExtra("audioAsset") ?: ""

        val resolvedHighlightColor = resolveHighlightColor(
            requested = extraHighlightColor,
            surface = templateColor,
            accent = accentColor,
            text = textColor,
            prefs = prefs
        )

        if (!isQiyamSection) {
            playConfiguredFeedback(prefs, context)
        }

        if (shouldPersist) {
            showFallbackNotification(
                context = context,
                title = rawTitle,
                body = persistentBody,
                id = persistId,
                sectionKey = sectionKeyRaw,
                persistent = true
            )
            showCircleAudioOverlay(
                context = context,
                title = rawTitle,
                body = persistentBody,
                sideAlignment = sideAlignment,
                fontFamily = fontFamily,
                sectionKey = sectionKeyRaw,
                audioAsset = audioAsset
            )
        } else {
            showShapedOverlay(
                context = context,
                title = rawTitle,
                body = body,
                sizeScale = sizeScale,
                shapeIndex = shapeIndex,
                placement = placement,
                sideAlignment = sideAlignment,
                iconShapeName = iconShapeName,
                fontFamily = fontFamily,
                decorated = decorated,
                borderLineStyle = borderLineStyle,
                progressiveHighlight = progressiveHighlight,
                highlightColor = resolvedHighlightColor,
                highlightSpeedMs = highlightSpeedMs,
                durationSeconds = durationSeconds,
                surface = templateColor,
                border = accentColor,
                text = textColor,
                iconColor = iconColor,
                sectionKey = sectionKeyRaw,
                isWird = isWird,
                wirdRemaining = wirdRemaining,
                wirdTarget = wirdTarget,
                snoozeMinutes = snoozeMinutes,
                allowLater = allowLater,
                isQuranWird = isQuranWird,
                quranPage = quranPage
            )
        }
    }

    private fun resolveHighlightColor(
        requested: Int,
        surface: Int,
        accent: Int,
        text: Int,
        prefs: SharedPreferences
    ): Int {
        if (requested != 0) return requested
        val idx = readPrefInt(prefs, "flutter.azkari_hl_palette_idx_v1", 0)
        prefs.edit().putInt("flutter.azkari_hl_palette_idx_v1", (idx + 1) % HIGHLIGHT_PALETTE.size).apply()
        val candidate = HIGHLIGHT_PALETTE[idx % HIGHLIGHT_PALETTE.size]
        return if (isDarkColor(surface) && isDarkColor(candidate)) {
            0xFF34D399.toInt()
        } else if (candidate == text) {
            if (accent != text) accent else 0xFFE11D48.toInt()
        } else {
            candidate
        }
    }

    private fun readWirdSnapshot(prefs: SharedPreferences): Triple<String, Int, Int> {
        return try {
            val raw = prefs.getString("flutter.wird_countdown_state_v2", null)
            if (raw != null) {
                val state = JSONObject(raw)
                val target = state.optInt("targetCount", 100).coerceAtLeast(1)
                val remaining = state.optInt("remainingCount", target).coerceIn(0, target)
                val txt = state.optString("text", "سبحان الله وبحمده")
                Triple(txt, remaining, target)
            } else {
                Triple("سبحان الله وبحمده", 100, 100)
            }
        } catch (_: Exception) {
            Triple("سبحان الله وبحمده", 100, 100)
        }
    }

    private fun nextPeriodicDhikrText(prefs: SharedPreferences): String {
        return try {
            val raw = prefs.getString("flutter.azkari_periodic_pool_v1", null)
            val list = if (!raw.isNullOrBlank()) {
                val arr = JSONArray(raw)
                (0 until arr.length()).mapNotNull { arr.optString(it).takeIf { s -> s.isNotBlank() } }
            } else {
                emptyList()
            }
            val pool = if (list.isNotEmpty()) list else DEFAULT_PERIODIC_POOL
            val currentIdx = readPrefInt(prefs, "flutter.azkari_periodic_index_native_v1", 0)
            val chosen = pool[currentIdx % pool.size]
            prefs.edit().putInt("flutter.azkari_periodic_index_native_v1", (currentIdx + 1) % pool.size).apply()
            chosen
        } catch (_: Exception) {
            DEFAULT_PERIODIC_POOL.first()
        }
    }

    private fun resolveColor(colorName: String): Int {
        return OverlayVisualHelper.resolveColorByName(colorName)
    }

    private lateinit var activeAppContext: Context

    private fun resolveTypeface(fontFamily: String, bold: Boolean): Typeface {
        return OverlayVisualHelper.resolveTypeface(activeAppContext, fontFamily, bold)
    }

    private fun buildVectorIconBadge(
        context: Context,
        iconShapeName: String,
        iconColor: Int,
        badgeSizePx: Int,
        cornerRadiusPx: Float,
        isRect: Boolean
    ): FrameLayout {
        val inkColor = OverlayVisualHelper.contrastingInkFor(iconColor)
        val innerPad = (badgeSizePx * 0.18f).toInt().coerceAtLeast(3)
        return FrameLayout(context).apply {
            background = GradientDrawable().apply {
                shape = if (isRect) GradientDrawable.RECTANGLE else GradientDrawable.OVAL
                if (isRect) cornerRadius = cornerRadiusPx
                setColor(iconColor)
            }
            setPadding(innerPad, innerPad, innerPad, innerPad)
            addView(
                OverlayVectorIconView(context, iconShapeName, inkColor),
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT
                )
            )
        }
    }

    private fun resolveCombinedGravity(
        placement: String,
        sideAlignment: String,
        forceTop: Boolean,
        density: Float
    ): Triple<Int, Int, Int> {
        val vertical = if (forceTop) {
            Gravity.TOP
        } else {
            when (placement) {
                "وسط الشاشة" -> Gravity.CENTER_VERTICAL
                "أسفل الشاشة" -> Gravity.BOTTOM
                else -> Gravity.TOP
            }
        }
        val horizontal = when (sideAlignment) {
            "يمين" -> Gravity.RIGHT
            "يسار" -> Gravity.LEFT
            else -> Gravity.CENTER_HORIZONTAL
        }
        val yOffset = if (forceTop) {
            0
        } else when (vertical) {
            Gravity.BOTTOM -> (54 * density).toInt()
            Gravity.TOP -> (34 * density).toInt()
            else -> 0
        }
        val xOffset = if (horizontal == Gravity.CENTER_HORIZONTAL) 0 else (10 * density).toInt()
        return Triple(vertical or horizontal, xOffset, yOffset)
    }

    private fun resolveShapeBackground(
        shapeIndex: Int,
        surface: Int,
        border: Int,
        decorated: Boolean,
        borderLineStyle: Int,
        density: Float
    ): Drawable {
        val baseStroke = ((if (decorated) 2.0f else 1.3f) * density).toInt().coerceAtLeast(1)
        val radiusPx = when (shapeIndex) {
            0 -> 999f * density
            1 -> 18f * density
            2 -> 10f * density
            3 -> 999f * density
            else -> 20f * density
        }

        val outer = GradientDrawable().apply {
            if (shapeIndex == 3) shape = GradientDrawable.OVAL
            setColor(surface)
            if (shapeIndex != 3) cornerRadius = radiusPx
            val strokeWidth = if (shapeIndex == 2 || borderLineStyle == 2) {
                baseStroke + (1 * density).toInt()
            } else {
                baseStroke
            }
            setStroke(strokeWidth, border)
        }

        if (borderLineStyle == 1 || (decorated && (shapeIndex == 2 || shapeIndex == 3))) {
            val innerColor = (border and 0x00FFFFFF) or 0x55000000
            val inner = GradientDrawable().apply {
                if (shapeIndex == 3) shape = GradientDrawable.OVAL
                setColor(Color.TRANSPARENT)
                if (shapeIndex != 3) cornerRadius = (radiusPx - 3f * density).coerceAtLeast(4f * density)
                setStroke((1f * density).toInt().coerceAtLeast(1), innerColor)
            }
            val inset = (3.5f * density).toInt()
            return LayerDrawable(arrayOf(outer, inner)).apply {
                setLayerInset(1, inset, inset, inset, inset)
            }
        }
        return outer
    }

    private fun startProgressiveHighlight(
        bodyView: TextView,
        fullText: String,
        originalTextColor: Int,
        highlightColor: Int,
        wordDelayMs: Int,
        durationSeconds: Int,
        enabled: Boolean
    ) {
        highlightRunnable?.let { mainHandler.removeCallbacks(it) }
        highlightRunnable = null
        bodyView.setTextColor(originalTextColor)
        bodyView.text = fullText
        if (!enabled || fullText.isEmpty()) return

        val wordRanges = Regex("\\S+").findAll(fullText).map { it.range.first to (it.range.last + 1) }.toList()
        if (wordRanges.isEmpty()) return

        var wordIndex = 0
        val stepMs = OverlayVisualHelper.computeSyncedStepMs(
            wordCount = wordRanges.size,
            durationSeconds = durationSeconds,
            preferredSpeedMs = wordDelayMs
        )

        val runnable = object : Runnable {
            override fun run() {
                if (overlayView == null) return
                if (wordIndex < wordRanges.size) {
                    val (wStart, wEnd) = wordRanges[wordIndex]
                    val safeStart = wStart.coerceIn(0, fullText.length)
                    val safeEnd = wEnd.coerceIn(safeStart, fullText.length)
                    val span = SpannableString(fullText)
                    span.setSpan(
                        ForegroundColorSpan(highlightColor),
                        safeStart,
                        safeEnd,
                        Spannable.SPAN_EXCLUSIVE_EXCLUSIVE
                    )
                    bodyView.text = span
                    wordIndex++
                    mainHandler.postDelayed(this, stepMs)
                } else {
                    bodyView.setTextColor(originalTextColor)
                    bodyView.text = fullText
                    highlightRunnable = null
                }
            }
        }
        highlightRunnable = runnable
        mainHandler.postDelayed(runnable, 150L)
    }

    private fun showCircleAudioOverlay(
        context: Context,
        title: String,
        body: String,
        sideAlignment: String,
        fontFamily: String,
        sectionKey: String,
        audioAsset: String
    ) {
        hideCircleOverlay()
        val appContext = context.applicationContext
        activeAppContext = appContext
        val wm = appContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        windowManager = wm
        val density = appContext.resources.displayMetrics.density
        val screenWidth = appContext.resources.displayMetrics.widthPixels
        val screenHeight = appContext.resources.displayMetrics.heightPixels
        val prefs = appContext.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val orbSizePx = (82 * density).toInt()
        val defaultX = if (sideAlignment == "يسار") {
            (12 * density).toInt()
        } else {
            (screenWidth - orbSizePx - (24 * density).toInt()).coerceAtLeast(0)
        }
        val defaultY = (screenHeight / 2) - (orbSizePx / 2)

        val savedX = readPrefInt(prefs, CIRCLE_POS_X_KEY, defaultX).coerceIn(0, (screenWidth - orbSizePx).coerceAtLeast(0))
        val savedY = readPrefInt(prefs, CIRCLE_POS_Y_KEY, defaultY).coerceIn(0, (screenHeight - orbSizePx * 2).coerceAtLeast(0))

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.LEFT
            x = savedX
            y = savedY
        }

        val neonAccent = when (sectionKey.lowercase()) {
            "evening", "المساء" -> 0xFF38BDF8.toInt()
            "friday", "الجمعة" -> 0xFF10B981.toInt()
            else -> 0xFF00F5D4.toInt()
        }
        val neonTrack = (neonAccent and 0x00FFFFFF) or 0x33000000
        val orbBg = 0xEE0B1220.toInt()

        val rootContainer = LinearLayout(appContext).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            clipChildren = false
            clipToPadding = false
            setPadding((6 * density).toInt(), (6 * density).toInt(), (6 * density).toInt(), (6 * density).toInt())
        }

        val orbFrame = FrameLayout(appContext)
        val ringView = CircularRingView(appContext, orbBg, neonTrack, neonAccent, 5f * density)
        orbFrame.addView(ringView, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            orbFrame.outlineSpotShadowColor = neonAccent
            orbFrame.outlineAmbientShadowColor = neonAccent
            orbFrame.elevation = 10f * density
        }

        val centerBtnSize = (52 * density).toInt()
        var started = false
        val playCircle = TextView(appContext).apply {
            this.text = if (audioAsset.isNotEmpty()) "▶" else "📖"
            textSize = 21f
            setTextColor(0xFF07111E.toInt())
            gravity = Gravity.CENTER
            typeface = Typeface.DEFAULT_BOLD
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(neonAccent)
                setStroke((1.5f * density).toInt().coerceAtLeast(1), Color.WHITE)
            }
        }
        orbFrame.addView(playCircle, FrameLayout.LayoutParams(centerBtnSize, centerBtnSize).apply { gravity = Gravity.CENTER })
        rootContainer.addView(orbFrame, LinearLayout.LayoutParams(orbSizePx, orbSizePx))

        val labelChip = TextView(appContext).apply {
            this.text = title.ifBlank { "أذكار" }
            textSize = 11.5f
            setTextColor(neonAccent)
            gravity = Gravity.CENTER
            typeface = resolveTypeface(fontFamily, true)
            setPadding((10 * density).toInt(), (3 * density).toInt(), (10 * density).toInt(), (3 * density).toInt())
            background = GradientDrawable().apply {
                setColor(orbBg)
                cornerRadius = 99f * density
                setStroke((1.2f * density).toInt().coerceAtLeast(1), neonAccent)
            }
        }
        rootContainer.addView(labelChip, wrapLp().apply { topMargin = (5 * density).toInt() })

        val closeBtnSize = (28 * density).toInt()
        val closeBtn = TextView(appContext).apply {
            this.text = "✕"
            textSize = 13f
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            typeface = Typeface.DEFAULT_BOLD
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(0xE60B1220.toInt())
                setStroke((1.3f * density).toInt().coerceAtLeast(1), neonAccent)
            }
            setOnClickListener { hideCircleOverlay() }
        }
        rootContainer.addView(closeBtn, LinearLayout.LayoutParams(closeBtnSize, closeBtnSize).apply { topMargin = (5 * density).toInt() })

        fun startAudioPollingIfNeeded() {
            if (audioAsset.isEmpty() || circleOverlayView == null) return
            audioPollRunnable?.let { mainHandler.removeCallbacks(it) }
            var ticks = 0
            val pollTask = object : Runnable {
                override fun run() {
                    if (circleOverlayView == null) return
                    ticks++
                    val snap = DhikrMediaPlaybackService.readProgress()
                    if (snap != null) {
                        val pos = snap["positionMs"] ?: 0
                        val dur = snap["durationMs"] ?: 0
                        val playing = (snap["isPlaying"] ?: 0) == 1
                        val buffering = (snap["isBuffering"] ?: 0) == 1
                        ringView.progressFraction = if (dur > 0) pos.toFloat() / dur.toFloat() else 0f
                        playCircle.text = if (playing) "⏸" else "▶"
                        if (playing || buffering || ticks <= 8) {
                            mainHandler.postDelayed(this, 750L)
                        }
                    } else {
                        ringView.progressFraction = 0f
                        playCircle.text = "▶"
                        if (ticks <= 6) {
                            mainHandler.postDelayed(this, 500L)
                        }
                    }
                }
            }
            audioPollRunnable = pollTask
            mainHandler.postDelayed(pollTask, 350L)
        }

        val triggerPlayAction = {
            if (audioAsset.isEmpty()) {
                if (sectionKey.isNotEmpty()) openSection(appContext, sectionKey)
                hideCircleOverlay()
            } else {
                val audioIntent = Intent(appContext, DhikrMediaPlaybackService::class.java)
                if (!started || DhikrMediaPlaybackService.readProgress() == null) {
                    audioIntent.action = DhikrMediaPlaybackService.ACTION_PLAY
                    audioIntent.putExtra("assetPath", audioAsset)
                    audioIntent.putExtra("title", title)
                    started = true
                } else {
                    audioIntent.action = DhikrMediaPlaybackService.ACTION_TOGGLE
                }
                try {
                    ContextCompat.startForegroundService(appContext, audioIntent)
                    startAudioPollingIfNeeded()
                } catch (_: Exception) {
                }
            }
        }

        val triggerOpenAction = {
            if (sectionKey.isNotEmpty()) openSection(appContext, sectionKey)
            hideCircleOverlay()
        }

        val touchSlop = ViewConfiguration.get(appContext).scaledTouchSlop
        fun attachDraggableTouch(target: View, onShortTap: () -> Unit) {
            var downRawX = 0f
            var downRawY = 0f
            var startX = 0
            var startY = 0
            var dragging = false
            var longPressed = false
            var longPressTask: Runnable? = null

            target.setOnTouchListener { v, event ->
                when (event.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        downRawX = event.rawX
                        downRawY = event.rawY
                        startX = params.x
                        startY = params.y
                        dragging = false
                        longPressed = false
                        val lpTask = Runnable {
                            longPressed = true
                            dragging = true
                            rootContainer.animate().scaleX(1.06f).scaleY(1.06f).setDuration(100L).start()
                        }
                        longPressTask = lpTask
                        mainHandler.postDelayed(lpTask, 220L)
                        true
                    }
                    MotionEvent.ACTION_MOVE -> {
                        val dx = (event.rawX - downRawX).toInt()
                        val dy = (event.rawY - downRawY).toInt()
                        if (!dragging && (kotlin.math.abs(dx) > touchSlop || kotlin.math.abs(dy) > touchSlop)) {
                            longPressTask?.let { mainHandler.removeCallbacks(it) }
                            dragging = true
                        }
                        if (dragging) {
                            params.x = (startX + dx).coerceIn(0, (screenWidth - orbSizePx).coerceAtLeast(0))
                            params.y = (startY + dy).coerceIn(0, (screenHeight - orbSizePx).coerceAtLeast(0))
                            try { wm.updateViewLayout(rootContainer, params) } catch (_: Exception) {}
                        }
                        true
                    }
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                        longPressTask?.let { mainHandler.removeCallbacks(it) }
                        rootContainer.animate().scaleX(1f).scaleY(1f).setDuration(100L).start()
                        if (dragging || longPressed) {
                            prefs.edit().putInt(CIRCLE_POS_X_KEY, params.x).putInt(CIRCLE_POS_Y_KEY, params.y).apply()
                        } else if (event.actionMasked == MotionEvent.ACTION_UP) {
                            v.performClick()
                            onShortTap()
                        }
                        true
                    }
                    else -> false
                }
            }
        }

        attachDraggableTouch(playCircle, triggerPlayAction)
        attachDraggableTouch(orbFrame, triggerPlayAction)
        attachDraggableTouch(labelChip, triggerOpenAction)

        if (audioAsset.isNotEmpty() && DhikrMediaPlaybackService.readProgress()?.get("isPlaying") == 1) {
            startAudioPollingIfNeeded()
        }

        try {
            circleOverlayView = rootContainer
            wm.addView(rootContainer, params)
        } catch (error: Exception) {
            Log.e("DhikrOverlayReceiver", "Circle overlay failed", error)
            hideCircleOverlay()
            showFallbackNotification(appContext, title, body, 8161, sectionKey, persistent = true)
        }
    }

    private fun showShapedOverlay(
        context: Context,
        title: String,
        body: String,
        sizeScale: Float,
        shapeIndex: Int,
        placement: String,
        sideAlignment: String,
        iconShapeName: String,
        fontFamily: String,
        decorated: Boolean,
        borderLineStyle: Int,
        progressiveHighlight: Boolean,
        highlightColor: Int,
        highlightSpeedMs: Int,
        durationSeconds: Int,
        surface: Int,
        border: Int,
        text: Int,
        iconColor: Int,
        sectionKey: String,
        isWird: Boolean,
        wirdRemaining: Int,
        wirdTarget: Int,
        snoozeMinutes: Int,
        allowLater: Boolean = false,
        isQuranWird: Boolean = false,
        quranPage: Int = -1
    ) {
        hideBannerOverlay()

        val appContext = context.applicationContext
        activeAppContext = appContext
        val wm = appContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        windowManager = wm

        val density = appContext.resources.displayMetrics.density
        val screenWidthPx = appContext.resources.displayMetrics.widthPixels
        val screenHeightPx = appContext.resources.displayMetrics.heightPixels

        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val isCircleMedallion = shapeIndex == 3
        val isHangingThread = shapeIndex == 4

        val (targetGravity, xOff, yOff) = resolveCombinedGravity(
            placement = placement,
            sideAlignment = sideAlignment,
            forceTop = isHangingThread,
            density = density
        )

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = targetGravity
            x = xOff
            y = yOff
        }

        val lengthFactor = when {
            body.length <= 36 -> 1.0f
            body.length <= 75 -> 0.94f
            body.length <= 135 -> 0.88f
            else -> 0.82f
        }
        val dynamicTextSize = (15.8f * sizeScale * lengthFactor).coerceIn(12.5f, 22.0f)

        val padH = (13f * sizeScale * density).toInt()
        val padV = (7f * sizeScale * density).toInt()
        val reservedForWirdSide = when {
            isQuranWird -> (102f * density).toInt()
            isWird || allowLater -> (78f * density).toInt()
            else -> 0
        }
        val maxCardWidth = ((screenWidthPx * 0.92f).toInt() - reservedForWirdSide).coerceAtLeast((210 * density).toInt())
        val badgeSize = (dynamicTextSize * 1.90f * density).toInt().coerceIn((24 * density).toInt(), (42 * density).toInt())

        val bodyView = TextView(appContext).apply {
            this.text = body
            textSize = dynamicTextSize
            setTextColor(text)
            typeface = resolveTypeface(fontFamily, false)
            gravity = if (isCircleMedallion) Gravity.CENTER else (Gravity.CENTER_VERTICAL or Gravity.START)
            setLineSpacing(1.5f * density, 1.06f)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                breakStrategy = if (isCircleMedallion) {
                    Layout.BREAK_STRATEGY_BALANCED
                } else {
                    Layout.BREAK_STRATEGY_SIMPLE
                }
                hyphenationFrequency = Layout.HYPHENATION_FREQUENCY_NONE
            }
            if (!isCircleMedallion && Build.VERSION.SDK_INT >= Build.VERSION_CODES.JELLY_BEAN_MR1) {
                textAlignment = View.TEXT_ALIGNMENT_VIEW_START
            }
        }

        var countdownRing: CircularRingView? = null
        var countdownLabel: TextView? = null
        var circleDiameterPx = 0

        val card: LinearLayout
        if (isCircleMedallion) {
            circleDiameterPx = ((132f + (body.length.coerceAtMost(95) * 0.48f)) * sizeScale * density)
                .toInt()
                .coerceIn((122 * density).toInt(), (screenWidthPx * 0.56f).toInt())

            card = LinearLayout(appContext).apply {
                orientation = LinearLayout.VERTICAL
                layoutDirection = View.LAYOUT_DIRECTION_RTL
                gravity = Gravity.CENTER
                setPadding((14 * density).toInt(), (12 * density).toInt(), (14 * density).toInt(), (12 * density).toInt())
                background = resolveShapeBackground(shapeIndex, surface, border, decorated, borderLineStyle, density)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    val shadowColor = (border and 0x00FFFFFF) or 0x77000000.toInt()
                    outlineSpotShadowColor = shadowColor
                    outlineAmbientShadowColor = shadowColor
                }
                elevation = 10f * density
            }

            val topIcon = buildVectorIconBadge(
                context = appContext,
                iconShapeName = iconShapeName,
                iconColor = iconColor,
                badgeSizePx = badgeSize,
                cornerRadiusPx = 7f * density,
                isRect = false
            )
            card.addView(topIcon, LinearLayout.LayoutParams(badgeSize, badgeSize).apply { bottomMargin = (5 * density).toInt() })

            bodyView.maxWidth = (circleDiameterPx - (30 * density).toInt()).coerceAtLeast((80 * density).toInt())
            bodyView.textSize = (dynamicTextSize * 0.90f).coerceIn(11.5f, 18.0f)
            card.addView(bodyView, wrapLp())

            if (isWird) {
                val countChip = TextView(appContext).apply {
                    this.text = "$wirdRemaining"
                    textSize = 11.5f
                    setTextColor(border)
                    typeface = Typeface.DEFAULT_BOLD
                    gravity = Gravity.CENTER
                }
                countdownLabel = countChip
                card.addView(countChip, wrapLp().apply { topMargin = (3 * density).toInt() })
            }
        } else {
            card = LinearLayout(appContext).apply {
                orientation = LinearLayout.VERTICAL
                layoutDirection = View.LAYOUT_DIRECTION_RTL
                gravity = Gravity.CENTER
                setPadding(padH, padV, padH, padV)
                background = resolveShapeBackground(shapeIndex, surface, border, decorated, borderLineStyle, density)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    val shadowAlpha = if (decorated || borderLineStyle == 2) 0x66000000.toInt() else 0x33000000.toInt()
                    val shadowColor = (border and 0x00FFFFFF) or shadowAlpha
                    outlineSpotShadowColor = shadowColor
                    outlineAmbientShadowColor = shadowColor
                }
                elevation = (if (decorated || borderLineStyle == 2) 9f else 5f) * density
            }

            val contentRow = LinearLayout(appContext).apply {
                orientation = LinearLayout.HORIZONTAL
                layoutDirection = View.LAYOUT_DIRECTION_RTL
                gravity = Gravity.CENTER_VERTICAL
            }

            val iconBadge = buildVectorIconBadge(
                context = appContext,
                iconShapeName = iconShapeName,
                iconColor = iconColor,
                badgeSizePx = badgeSize,
                cornerRadiusPx = 7f * density,
                isRect = shapeIndex == 2
            )
            contentRow.addView(iconBadge, LinearLayout.LayoutParams(badgeSize, badgeSize).apply { marginEnd = (8 * density).toInt() })

            val wirdReserve = if (isWird) (52 * density).toInt() else 0
            bodyView.maxWidth = (maxCardWidth - badgeSize - wirdReserve - (padH * 2) - (12 * density).toInt()).coerceAtLeast((130 * density).toInt())
            contentRow.addView(bodyView, wrapLp())

            if (isWird) {
                val countBoxSize = (40f * sizeScale.coerceIn(0.85f, 1.15f) * density).toInt()
                val frame = FrameLayout(appContext)
                val ring = CircularRingView(
                    appContext,
                    fillColor = (border and 0x00FFFFFF) or 0x1A000000,
                    trackColor = (border and 0x00FFFFFF) or 0x33000000,
                    ringColor = border,
                    ringStrokePx = 2.8f * density
                ).apply {
                    progressFraction = wirdRemaining.toFloat() / wirdTarget.coerceAtLeast(1).toFloat()
                }
                val numView = TextView(appContext).apply {
                    this.text = "$wirdRemaining"
                    textSize = (12.5f * sizeScale.coerceIn(0.85f, 1.1f))
                    setTextColor(border)
                    typeface = Typeface.DEFAULT_BOLD
                    gravity = Gravity.CENTER
                }
                frame.addView(ring)
                frame.addView(numView)
                countdownRing = ring
                countdownLabel = numView
                contentRow.addView(frame, LinearLayout.LayoutParams(countBoxSize, countBoxSize).apply { marginStart = (8 * density).toInt() })
            }

            card.addView(contentRow, wrapLp())
        }

        val cardHolder: View = if (isCircleMedallion) {
            FrameLayout(appContext).apply {
                clipChildren = false
                clipToPadding = false
                setPadding((6 * density).toInt(), (6 * density).toInt(), (6 * density).toInt(), (6 * density).toInt())
                addView(card, FrameLayout.LayoutParams(circleDiameterPx, circleDiameterPx))
            }
        } else {
            card
        }

        val wrapperView: View = if (isWird || allowLater) {
            val inlineRow = LinearLayout(appContext).apply {
                orientation = LinearLayout.HORIZONTAL
                layoutDirection = View.LAYOUT_DIRECTION_RTL
                gravity = Gravity.CENTER_VERTICAL
            }
            inlineRow.addView(cardHolder, wrapLp())

            val laterCol = LinearLayout(appContext).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER_HORIZONTAL
                setPadding((6 * density).toInt(), 0, 0, 0)
            }
            val laterBtn = TextView(appContext).apply {
                this.text = if (isQuranWird) "لاحقاً (ساعة)" else "لاحقاً"
                textSize = 11.5f
                setTextColor(border)
                gravity = Gravity.CENTER
                typeface = resolveTypeface(fontFamily, true)
                setPadding((12 * density).toInt(), (6 * density).toInt(), (12 * density).toInt(), (6 * density).toInt())
                background = GradientDrawable().apply {
                    setColor(surface)
                    cornerRadius = 99f * density
                    setStroke((1.5f * density).toInt().coerceAtLeast(1), border)
                }
                setOnClickListener {
                    val targetId = if (isQuranWird) DhikrOverlayScheduler.QURAN_WIRD_ID else DhikrOverlayScheduler.WIRD_ID
                    val delayMins = if (isQuranWird) 60 else snoozeMinutes
                    DhikrOverlayScheduler.scheduleOneOff(appContext, targetId, delayMins)
                    hideBannerOverlay()
                }
            }
            val closeBtn = TextView(appContext).apply {
                this.text = "✕"
                textSize = 11.5f
                setTextColor(text)
                gravity = Gravity.CENTER
                typeface = Typeface.DEFAULT_BOLD
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(surface)
                    setStroke((1.1f * density).toInt().coerceAtLeast(1), (border and 0x00FFFFFF) or 0x66000000)
                }
                setOnClickListener { hideBannerOverlay() }
            }
            laterCol.addView(laterBtn, wrapLp())
            if (isWird) {
                val openWirdBtn = TextView(appContext).apply {
                    this.text = "فتح"
                    textSize = 11f
                    setTextColor(text)
                    gravity = Gravity.CENTER
                    typeface = resolveTypeface(fontFamily, true)
                    setPadding((10 * density).toInt(), (4 * density).toInt(), (10 * density).toInt(), (4 * density).toInt())
                    background = GradientDrawable().apply {
                        setColor(surface)
                        cornerRadius = 99f * density
                        setStroke((1.2f * density).toInt().coerceAtLeast(1), border)
                    }
                    setOnClickListener {
                        openSection(appContext, "wird")
                        hideBannerOverlay()
                    }
                }
                laterCol.addView(openWirdBtn, wrapLp().apply { topMargin = (5 * density).toInt() })
            }
            laterCol.addView(closeBtn, LinearLayout.LayoutParams((26 * density).toInt(), (26 * density).toInt()).apply { topMargin = (5 * density).toInt() })
            inlineRow.addView(laterCol, wrapLp())
            inlineRow
        } else {
            cardHolder
        }

        card.setOnClickListener {
            if (isCircleMedallion) {
                card.animate().scaleX(0.92f).scaleY(0.92f).setDuration(70L).withEndAction {
                    card.animate().scaleX(1f).scaleY(1f).setDuration(140L).setInterpolator(OvershootInterpolator()).start()
                }.start()
            }
            if (isQuranWird) {
                openSection(appContext, "quran", quranPage)
                hideBannerOverlay()
            } else if (isWird) {
                decrementWird(appContext, bodyView, countdownRing, countdownLabel)
            } else if (sectionKey.equals("qiyam", ignoreCase = true)) {
                val tapPrefs = appContext.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val motionOn = readPrefBoolSafe(tapPrefs, PREF_MOTION_ENABLED, false)
                val hapticOn = readPrefBoolSafe(tapPrefs, PREF_HAPTIC_ENABLED, false)
                val tapStyle = readPrefStringSafe(tapPrefs, PREF_TAP_STYLE, "auto")
                val loc = IntArray(2)
                card.getLocationOnScreen(loc)
                val cx = loc[0] + card.width / 2
                val cy = loc[1] + card.height / 2
                if (hapticOn) triggerLightConfirmVibration(appContext, card)
                hideBannerOverlay()
                if (motionOn) showEffectBurstOverlay(appContext, cx, cy, "$title $body", tapStyle)
            } else if (sectionKey.isNotEmpty()) {
                // نفّذ تأثير النقر أيضاً للإشعارات المرتبطة بقسم؛ كان هذا المسار
                // يتجاوز التأثير بالكامل بمجرد وجود sectionKey.
                val tapPrefs = appContext.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val motionOn = readPrefBoolSafe(tapPrefs, PREF_MOTION_ENABLED, false)
                val hapticOn = readPrefBoolSafe(tapPrefs, PREF_HAPTIC_ENABLED, false)
                val tapStyle = readPrefStringSafe(tapPrefs, PREF_TAP_STYLE, "auto")
                val loc = IntArray(2)
                card.getLocationOnScreen(loc)
                val cx = loc[0] + card.width / 2
                val cy = loc[1] + card.height / 2
                if (hapticOn) triggerLightConfirmVibration(appContext, card)
                if (motionOn) showEffectBurstOverlay(appContext, cx, cy, "$title $body", tapStyle)
                openSection(appContext, sectionKey)
                hideBannerOverlay()
            } else {
                val tapPrefs = appContext.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val motionOn = readPrefBoolSafe(tapPrefs, PREF_MOTION_ENABLED, false)
                val hapticOn = readPrefBoolSafe(tapPrefs, PREF_HAPTIC_ENABLED, false)
                val tapStyle = readPrefStringSafe(tapPrefs, PREF_TAP_STYLE, "auto")
                val loc = IntArray(2)
                card.getLocationOnScreen(loc)
                val cx = loc[0] + card.width / 2
                val cy = loc[1] + card.height / 2
                if (hapticOn) triggerLightConfirmVibration(appContext, card)
                hideBannerOverlay()
                if (motionOn) showEffectBurstOverlay(appContext, cx, cy, "$title $body", tapStyle)
            }
        }

        val rootView: View = if (isHangingThread) {
            val cordLengthPx = when (placement) {
                "وسط الشاشة" -> (screenHeightPx * 0.24f).toInt()
                "أسفل الشاشة" -> (screenHeightPx * 0.48f).toInt()
                else -> (24 * density).toInt()
            }
            val hangerWrapper = LinearLayout(appContext).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER_HORIZONTAL
                clipChildren = false
                clipToPadding = false
                setPadding((14 * density).toInt(), 0, (14 * density).toInt(), (10 * density).toInt())
            }
            val anchorCap = View(appContext).apply {
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(border)
                }
            }
            val cord = View(appContext).apply {
                background = GradientDrawable(
                    GradientDrawable.Orientation.TOP_BOTTOM,
                    intArrayOf(border, iconColor)
                ).apply { cornerRadius = 4f * density }
            }
            val knot = View(appContext).apply {
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(iconColor)
                    setStroke((1.5f * density).toInt().coerceAtLeast(1), Color.WHITE)
                }
            }
            hangerWrapper.addView(anchorCap, LinearLayout.LayoutParams((8 * density).toInt(), (4 * density).toInt()))
            hangerWrapper.addView(cord, LinearLayout.LayoutParams((2.5f * density).toInt().coerceAtLeast(2), cordLengthPx))
            hangerWrapper.addView(knot, LinearLayout.LayoutParams((10 * density).toInt(), (10 * density).toInt()).apply { bottomMargin = (-4 * density).toInt() })
            hangerWrapper.addView(wrapperView, wrapLp())
            hangerWrapper
        } else {
            wrapperView
        }

        try {
            overlayView = rootView
            wm.addView(rootView, params)

            val animPrefs = appContext.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val entranceStyle = readPrefStringSafe(animPrefs, PREF_ENTRANCE_STYLE, "none")

            if (entranceStyle != "none" && !isWird && !isQuranWird) {
                when (entranceStyle) {
                    "bounce" -> {
                        rootView.translationY = -72f * density
                        rootView.alpha = 0f
                        rootView.animate()
                            .translationY(0f)
                            .alpha(1f)
                            .setDuration(560L)
                            .setInterpolator(BounceInterpolator())
                            .start()
                    }
                    "slide_side" -> {
                        val fromX = if (sideAlignment == "يسار") -screenWidthPx * 0.45f else screenWidthPx * 0.45f
                        rootView.translationX = fromX
                        rootView.alpha = 0f
                        rootView.animate()
                            .translationX(0f)
                            .alpha(1f)
                            .setDuration(420L)
                            .setInterpolator(DecelerateInterpolator(1.6f))
                            .start()
                    }
                    "zoom_soft" -> {
                        rootView.scaleX = 0.80f
                        rootView.scaleY = 0.80f
                        rootView.alpha = 0f
                        rootView.animate()
                            .scaleX(1f)
                            .scaleY(1f)
                            .alpha(1f)
                            .setDuration(380L)
                            .setInterpolator(DecelerateInterpolator())
                            .start()
                    }
                    "rise_calm" -> {
                        rootView.translationY = 44f * density
                        rootView.alpha = 0f
                        rootView.animate()
                            .translationY(0f)
                            .alpha(1f)
                            .setDuration(420L)
                            .setInterpolator(DecelerateInterpolator())
                            .start()
                    }
                    "swing_gentle" -> {
                        rootView.post {
                            rootView.pivotX = rootView.width / 2f
                            rootView.pivotY = 0f
                            ObjectAnimator.ofFloat(rootView, "rotation", -3.2f, 2.6f, -1.6f, 0.9f, 0f).apply {
                                duration = 1250L
                                interpolator = DecelerateInterpolator()
                                start()
                            }
                        }
                    }
                }
            } else if (isHangingThread) {
                rootView.post {
                    rootView.pivotX = rootView.width / 2f
                    rootView.pivotY = 0f
                    ObjectAnimator.ofFloat(rootView, "rotation", -3.8f, 3.2f, -2.0f, 1.4f, -0.6f, 0f).apply {
                        duration = 1700L
                        interpolator = DecelerateInterpolator()
                        start()
                    }
                }
            } else if (isCircleMedallion) {
                rootView.scaleX = 0.72f
                rootView.scaleY = 0.72f
                rootView.alpha = 0f
                AnimatorSet().apply {
                    playTogether(
                        ObjectAnimator.ofFloat(rootView, "scaleX", 0.72f, 1.05f, 1f),
                        ObjectAnimator.ofFloat(rootView, "scaleY", 0.72f, 1.05f, 1f),
                        ObjectAnimator.ofFloat(rootView, "alpha", 0f, 1f)
                    )
                    duration = 360L
                    interpolator = OvershootInterpolator(1.2f)
                    start()
                }
            }

            startProgressiveHighlight(
                bodyView = bodyView,
                fullText = body,
                originalTextColor = text,
                highlightColor = highlightColor,
                wordDelayMs = highlightSpeedMs,
                durationSeconds = durationSeconds,
                enabled = progressiveHighlight
            )

            isWirdActive = isWird
            if (isWird || isQuranWird) {
                scheduleWirdInactivityDismiss(durationSeconds * 1000L)
            } else {
                val dismissTask = Runnable { hideBannerOverlay(force = true) }
                autoDismissRunnable = dismissTask
                mainHandler.postDelayed(dismissTask, durationSeconds * 1000L)
            }
        } catch (error: Exception) {
            Log.e("DhikrOverlayReceiver", "Window overlay failed; using notification fallback", error)
            hideBannerOverlay(force = true)
            showFallbackNotification(
                appContext,
                title,
                body,
                if (isQuranWird) DhikrOverlayScheduler.QURAN_WIRD_ID else if (isWird) DhikrOverlayScheduler.WIRD_ID else 8160,
                if (isWird) "wird" else sectionKey,
                persistent = (isWird || isQuranWird),
                quranPage = if (isQuranWird) quranPage else -1
            )
        }
    }

    private fun showFallbackNotification(
        context: Context,
        title: String,
        body: String,
        id: Int,
        sectionKey: String,
        persistent: Boolean = false,
        quranPage: Int = -1
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) return

        try {
            val channelId = if (persistent) "dhikr_morning_evening_persistent_v2" else "dhikr_overlay_fallback_v1"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                val channel = NotificationChannel(
                    channelId,
                    if (persistent) "أذكار الصباح والمساء والورد (ثابت)" else "تنبيهات الأذكار",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                    enableVibration(true)
                }
                manager.createNotificationChannel(channel)
            }
            val category = when (sectionKey.lowercase()) {
                "morning", "الصباح" -> 1
                "evening", "المساء" -> 2
                "friday", "الجمعة" -> 5
                "wird", "الورد" -> 888
                "quran", "القرآن" -> 999
                else -> 0
            }
            val notifId = id.coerceAtLeast(0) + 20000
            val openIntent = Intent(context, MainActivity::class.java).apply {
                putExtra("categoryIndex", category)
                putExtra("dismissNotifId", notifId)
                if (quranPage in 1..604) putExtra("quranPage", quranPage)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
            val pending = PendingIntent.getActivity(
                context, notifId, openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val builder = NotificationCompat.Builder(context, channelId)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title.ifBlank { "ذكر الله" })
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setCategory(NotificationCompat.CATEGORY_REMINDER)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setOngoing(persistent)
                .setAutoCancel(!persistent)
                .setContentIntent(pending)

            if (persistent) {
                val dismissIntent = Intent(context, DhikrOverlayReceiver::class.java).apply {
                    action = "com.example.muslim_adhkar.DISMISS_SECTION_NOTIF"
                    putExtra("notifId", notifId)
                }
                val dismissPending = PendingIntent.getBroadcast(
                    context,
                    notifId + 500,
                    dismissIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                builder.addAction(
                    android.R.drawable.ic_menu_close_clear_cancel,
                    "إلغاء",
                    dismissPending
                )
            }

            val notification = builder.build()
            if (persistent) {
                notification.flags = notification.flags or
                    android.app.Notification.FLAG_NO_CLEAR or
                    android.app.Notification.FLAG_ONGOING_EVENT
            }
            NotificationManagerCompat.from(context).notify(notifId, notification)
            DiagnosticLogger.log(context, "DHIKR", "NOTIF_POSTED id=$notifId sec=$sectionKey persistent=$persistent")
        } catch (error: Exception) {
            DiagnosticLogger.log(context, "DHIKR", "NOTIF_ERR ${error.message}")
            Log.e("DhikrOverlayReceiver", "Fallback notification failed", error)
        }
    }

    private fun openSection(context: Context, sectionKey: String, quranPage: Int = -1) {
        val category = when (sectionKey.lowercase()) {
            "morning", "الصباح" -> 1
            "evening", "المساء" -> 2
            "friday", "الجمعة" -> 5
            "wird", "الورد" -> 888
            "quran", "القرآن" -> 999
            else -> 0
        }
        val intent = Intent(context, MainActivity::class.java).apply {
            action = "com.example.muslim_adhkar.OPEN_SECTION"
            putExtra("categoryIndex", category)
            if (quranPage in 1..604) putExtra("quranPage", quranPage)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        try { context.startActivity(intent) } catch (_: Exception) { }
    }

    private fun decrementWird(
        context: Context,
        bodyView: TextView,
        ring: CircularRingView?,
        label: TextView?
    ) {
        if (isWirdActive) {
            scheduleWirdInactivityDismiss(activeWirdTimeoutMs)
        }
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val raw = prefs.getString("flutter.wird_countdown_state_v2", null) ?: return
        try {
            val state = JSONObject(raw)
            var target = state.optInt("targetCount", 100).coerceAtLeast(1)
            var remaining = state.optInt("remainingCount", target).coerceIn(0, target)
            if (remaining > 1) {
                remaining--
            } else {
                val itemListRaw = prefs.getString("flutter.wird_items_sync_v1", "[]") ?: "[]"
                val items = JSONArray(itemListRaw)
                if (items.length() > 0) {
                    val currentId = state.optString("itemId", "")
                    var currentIndex = -1
                    for (index in 0 until items.length()) {
                        if (items.optJSONObject(index)?.optString("id") == currentId) {
                            currentIndex = index
                            break
                        }
                    }
                    val nextIndex = if (currentIndex < 0) 0 else (currentIndex + 1) % items.length()
                    val next = items.getJSONObject(nextIndex)
                    target = next.optInt("targetCount", target).coerceAtLeast(1)
                    remaining = target
                    state.put("itemId", next.optString("id", "w_default"))
                    state.put("text", next.optString("text", "سبحان الله"))
                } else {
                    remaining = 0
                }
            }
            val nextText = state.optString("text", "سبحان الله")
            state.put("targetCount", target)
            state.put("remainingCount", remaining)
            state.put("updatedAt", System.currentTimeMillis())
            prefs.edit().putString("flutter.wird_countdown_state_v2", state.toString()).apply()
            val pendingKey = "flutter.azkari_native_wird_completed_pending_v1"
            val curPending = readPrefLong(prefs, pendingKey, 0L)
            prefs.edit().putLong(pendingKey, curPending + 1L).commit()
            updateWirdTabState(prefs, nextText, remaining, target)
            bodyView.text = nextText
            ring?.progressFraction = remaining.toFloat() / target.coerceAtLeast(1).toFloat()
            label?.text = "$remaining"
            label?.animate()?.scaleX(1.18f)?.scaleY(1.18f)?.setDuration(80L)?.withEndAction {
                label.animate()?.scaleX(1f)?.scaleY(1f)?.setDuration(80L)?.start()
            }?.start()
        } catch (_: Exception) { }
    }

    private fun updateWirdTabState(
        prefs: SharedPreferences,
        text: String,
        remaining: Int,
        target: Int
    ) {
        try {
            val raw = prefs.getString("flutter.azkari_notif_tab_state_v1", null) ?: return
            val tabState = JSONObject(raw)
            tabState.put("selectedWirdText", text)
            tabState.put("wirdRemainingCount", remaining)
            tabState.put("wirdTargetCount", target)
            prefs.edit().putString("flutter.azkari_notif_tab_state_v1", tabState.toString()).apply()
        } catch (_: Exception) {
        }
    }

    private fun playConfiguredFeedback(prefs: SharedPreferences, context: Context) {
        if (!isPhoneAwakeAndUnlocked(context)) return
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        val ringerMode = audioManager?.ringerMode ?: AudioManager.RINGER_MODE_NORMAL
        val vibrationEnabled = prefs.getBoolean("flutter.notifVibrationEnabled", true)
        val soundEnabled = prefs.getBoolean("flutter.notifSoundEnabled", true)
        if (vibrationEnabled && ringerMode != AudioManager.RINGER_MODE_SILENT) {
            try {
                val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
                } else {
                    @Suppress("DEPRECATION")
                    context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    vibrator.vibrate(VibrationEffect.createOneShot(120, VibrationEffect.DEFAULT_AMPLITUDE))
                } else {
                    @Suppress("DEPRECATION")
                    vibrator.vibrate(120)
                }
            } catch (_: Exception) { }
        }
        if (soundEnabled && ringerMode == AudioManager.RINGER_MODE_NORMAL) {
            try {
                RingtoneManager.getRingtone(
                    context,
                    RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                )?.play()
            } catch (_: Exception) { }
        }
    }
}
