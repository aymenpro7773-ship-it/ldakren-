package com.example.muslim_adhkar

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.view.View
import kotlin.math.cos
import kotlin.math.sin

object OverlayVisualHelper {

    fun parseColorFlexible(raw: Any?): Int? {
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

    fun isDarkColor(color: Int): Boolean {
        val lum = (0.299 * Color.red(color) + 0.587 * Color.green(color) + 0.114 * Color.blue(color)) / 255.0
        return lum < 0.56
    }

    fun contrastingInkFor(bgColor: Int): Int {
        return if (isDarkColor(bgColor)) Color.WHITE else 0xFF0F172A.toInt()
    }

    fun resolveColorByName(colorName: String): Int {
        parseColorFlexible(colorName)?.let { return it }
        return when (colorName.trim().lowercase()) {
            "برتقالي عصري", "برتقالي", "orange" -> 0xFFEA580C.toInt()
            "بنفسجي سوسني", "بنفسجي", "أرجواني", "purple", "violet" -> 0xFF7E22CE.toInt()
            "رمادي ثلجي نيوني", "رمادي", "gray", "grey" -> 0xFF475569.toInt()
            "بني متوهج", "بني", "دافئ", "brown", "warm" -> 0xFFB45309.toInt()
            "نيون مبيض", "أبيض", "white" -> 0xFF1E293B.toInt()
            "دم الغزال", "وردي", "زهري", "أحمر", "red", "pink", "rose" -> 0xFFBE123C.toInt()
            "زمردي", "أخضر", "emerald", "green" -> 0xFF10B981.toInt()
            "فيروزي", "teal" -> 0xFF14B8A6.toInt()
            "كحلي", "نيلي", "أزرق", "navy", "blue", "indigo" -> 0xFF3B82F6.toInt()
            "ذهبي", "عنبر", "gold", "amber" -> 0xFFD97706.toInt()
            "سماوي", "cyan", "sky" -> 0xFF0EA5E9.toInt()
            else -> 0xFF14B8A6.toInt()
        }
    }

    fun resolveTypeface(context: Context, fontFamily: String, bold: Boolean): Typeface {
        val clean = fontFamily.trim()
        val fileCandidates = when (clean) {
            "Amiri" -> listOf("Amiri-Bold.ttf", "Amiri-Regular.ttf")
            "Cairo" -> listOf("Cairo-Bold.ttf", "Cairo-Regular.ttf")
            "Tajawal" -> listOf("Tajawal-Bold.ttf", "Tajawal-Regular.ttf")
            "Almarai" -> listOf("Almarai-Bold.ttf", "Almarai-Regular.ttf")
            "Readex Pro" -> listOf("ReadexPro-Bold.ttf", "ReadexPro-Regular.ttf")
            "Noto Naskh Arabic" -> listOf("NotoNaskhArabic-Bold.ttf", "NotoNaskhArabic-Regular.ttf")
            else -> emptyList()
        }
        for (fileName in fileCandidates) {
            for (dir in listOf(
                "flutter_assets/assets/fonts/$fileName",
                "flutter_assets/fonts/$fileName",
                "fonts/$fileName"
            )) {
                try {
                    return Typeface.createFromAsset(context.assets, dir)
                } catch (_: Exception) {
                }
            }
        }
        val style = if (bold) Typeface.BOLD else Typeface.NORMAL
        return when (clean) {
            "Amiri", "Noto Naskh Arabic" -> Typeface.create(Typeface.SERIF, style)
            "Almarai" -> Typeface.create("sans-serif-black", style)
            "Tajawal" -> Typeface.create("sans-serif", style)
            "Readex Pro", "Cairo" -> Typeface.create("sans-serif-medium", style)
            else -> Typeface.create("sans-serif-medium", style)
        }
    }

    fun computeSyncedStepMs(
        wordCount: Int,
        durationSeconds: Int,
        preferredSpeedMs: Int
    ): Long {
        if (wordCount <= 0) return preferredSpeedMs.toLong().coerceIn(85L, 650L)
        val totalMs = (durationSeconds.coerceIn(4, 300)) * 1000L
        val leadMs = 150L
        val holdMs = minOf(1600L, maxOf(500L, (totalMs * 0.22).toLong()))
        val budgetMs = maxOf(600L, totalMs - leadMs - holdMs)
        val safePref = preferredSpeedMs.toLong().coerceIn(90L, 650L)
        val rawTotalMs = wordCount.toLong() * safePref

        return when {
            rawTotalMs > budgetMs -> {
                (budgetMs / wordCount.toLong()).coerceIn(55L, safePref)
            }
            rawTotalMs < (budgetMs * 0.45).toLong() && totalMs >= 6000L -> {
                val targetSpan = (budgetMs * 0.65).toLong()
                maxOf(safePref, targetSpan / wordCount.toLong()).coerceAtMost(520L)
            }
            else -> safePref
        }
    }
}

class OverlayVectorIconView(
    context: Context,
    private val iconName: String,
    private val tintColor: Int
) : View(context) {

    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
        color = tintColor
    }

    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
        color = tintColor
    }

    private val path = Path()
    private val oval = RectF()

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val w = width.toFloat()
        val h = height.toFloat()
        if (w <= 2f || h <= 2f) return
        val s = minOf(w, h)
        val cx = w / 2f
        val cy = h / 2f

        when (iconName.trim()) {
            "نجمة" -> drawStar(canvas, cx, cy, s * 0.38f)
            "مسجد" -> drawMosque(canvas, cx, cy, s)
            "جرس" -> drawBell(canvas, cx, cy, s)
            "مسبحة" -> drawTasbih(canvas, cx, cy, s)
            "قلب" -> drawHeart(canvas, cx, cy, s)
            else -> drawCrescent(canvas, cx, cy, s)
        }
    }

    private fun drawCrescent(canvas: Canvas, cx: Float, cy: Float, s: Float) {
        val outerR = s * 0.34f
        val innerR = s * 0.28f
        val outerCircle = Path().apply {
            addCircle(cx - s * 0.02f, cy, outerR, Path.Direction.CW)
        }
        val cutCircle = Path().apply {
            addCircle(cx + s * 0.13f, cy - s * 0.06f, innerR, Path.Direction.CW)
        }
        path.reset()
        path.op(outerCircle, cutCircle, Path.Op.DIFFERENCE)
        canvas.drawPath(path, fillPaint)
    }

    private fun drawStar(canvas: Canvas, cx: Float, cy: Float, outerR: Float) {
        val innerR = outerR * 0.44f
        path.reset()
        for (i in 0 until 10) {
            val r = if (i % 2 == 0) outerR else innerR
            val angleDeg = -90.0 + i * 36.0
            val rad = Math.toRadians(angleDeg)
            val px = cx + (r * cos(rad)).toFloat()
            val py = cy + (r * sin(rad)).toFloat()
            if (i == 0) path.moveTo(px, py) else path.lineTo(px, py)
        }
        path.close()
        canvas.drawPath(path, fillPaint)
    }

    private fun drawBell(canvas: Canvas, cx: Float, cy: Float, s: Float) {
        strokePaint.strokeWidth = maxOf(1.6f, s * 0.07f)
        path.reset()
        val bw = s * 0.56f
        val topY = cy - s * 0.26f
        val botY = cy + s * 0.16f
        path.moveTo(cx - bw * 0.52f, botY)
        path.lineTo(cx - bw * 0.36f, topY + s * 0.16f)
        path.quadTo(cx, topY - s * 0.10f, cx + bw * 0.36f, topY + s * 0.16f)
        path.lineTo(cx + bw * 0.52f, botY)
        path.close()
        canvas.drawPath(path, fillPaint)
        canvas.drawCircle(cx, topY - s * 0.01f, s * 0.055f, fillPaint)
        canvas.drawCircle(cx, botY + s * 0.10f, s * 0.075f, fillPaint)
    }

    private fun drawMosque(canvas: Canvas, cx: Float, cy: Float, s: Float) {
        val baseTop = cy + s * 0.02f
        val baseBot = cy + s * 0.30f
        val halfW = s * 0.28f
        // Dome
        oval.set(cx - halfW * 0.72f, cy - s * 0.28f, cx + halfW * 0.72f, baseTop + s * 0.14f)
        canvas.drawArc(oval, 180f, 180f, true, fillPaint)
        // Spire
        canvas.drawCircle(cx, cy - s * 0.32f, s * 0.045f, fillPaint)
        // Main sanctuary block
        canvas.drawRect(cx - halfW, baseTop, cx + halfW, baseBot, fillPaint)
        // Left & right minarets
        val minW = s * 0.08f
        canvas.drawRect(cx - halfW - minW * 1.4f, cy - s * 0.18f, cx - halfW - minW * 0.4f, baseBot, fillPaint)
        canvas.drawRect(cx + halfW + minW * 0.4f, cy - s * 0.18f, cx + halfW + minW * 1.4f, baseBot, fillPaint)
    }

    private fun drawTasbih(canvas: Canvas, cx: Float, cy: Float, s: Float) {
        val ringR = s * 0.28f
        val beadR = maxOf(1.6f, s * 0.065f)
        val count = 8
        for (i in 0 until count) {
            val angle = Math.toRadians((i * (360.0 / count)) - 90.0)
            val bx = cx + (ringR * cos(angle)).toFloat()
            val by = cy + (ringR * sin(angle)).toFloat()
            val r = if (i == 0) beadR * 1.28f else beadR
            canvas.drawCircle(bx, by, r, fillPaint)
        }
    }

    private fun drawHeart(canvas: Canvas, cx: Float, cy: Float, s: Float) {
        path.reset()
        val r = s * 0.34f
        path.moveTo(cx, cy + r * 0.85f)
        path.cubicTo(
            cx - r * 1.25f, cy + r * 0.10f,
            cx - r * 1.05f, cy - r * 0.90f,
            cx, cy - r * 0.32f
        )
        path.cubicTo(
            cx + r * 1.05f, cy - r * 0.90f,
            cx + r * 1.25f, cy + r * 0.10f,
            cx, cy + r * 0.85f
        )
        path.close()
        canvas.drawPath(path, fillPaint)
    }
}
