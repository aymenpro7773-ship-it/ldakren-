package com.example.muslim_adhkar

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONObject
import java.util.Calendar
import java.util.concurrent.Executors

object DhikrOverlayScheduler {

    private val bgExecutor = Executors.newSingleThreadExecutor()
    private const val PREFS = "dhikr_overlay_schedule"
    const val PERIODIC_ID = 8155
    const val WIRD_ID = 8150
    const val QURAN_WIRD_ID = 8154

    private fun readFlutterInt(prefs: android.content.SharedPreferences, key: String, fallback: Int): Int {
        return try {
            val all = prefs.all
            val raw = all[key] ?: return fallback
            when (raw) {
                is Number -> raw.toInt()
                is String -> raw.toIntOrNull() ?: fallback
                else -> fallback
            }
        } catch (_: Exception) {
            fallback
        }
    }

    fun schedule(
        context: Context,
        id: Int,
        hour: Int,
        minute: Int,
        title: String,
        body: String,
        primaryColor: Int,
        surfaceColor: Int,
        borderColor: Int,
        textColor: Int,
        isCompact: Boolean = false,
        style: String = if (isCompact) "compact" else "standard",
        placement: String = if (isCompact) "أعلى الشاشة" else "وسط الشاشة",
        sideAlignment: String = "وسط",
        shapeIndex: Int = 0,
        iconShapeName: String = "هلال",
        iconColor: Int = primaryColor,
        fontFamily: String = "Cairo",
        showOrnaments: Boolean = true,
        allowLater: Boolean = false,
        scale: Double = 0.72,
        durationSeconds: Int = 12,
        overlayType: String = "compact",
        sectionKey: String = "",
        audioAsset: String = "",
        dayOfWeek: Int = 0,
        isWird: Boolean = false,
        snoozeMinutes: Int = 30,
        progressiveHighlight: Boolean = true,
        borderLineStyle: Int = 1,
        highlightColor: Int = 0,
        highlightSpeedMs: Int = 220,
        quranPage: Int = 1
    ) {
        val resolvedDayOfWeek = if (id == 8153 || sectionKey.equals("friday", ignoreCase = true)) {
            Calendar.FRIDAY
        } else {
            dayOfWeek
        }

        val data = JSONObject().apply {
            put("id", id)
            put("hour", hour)
            put("minute", minute)
            put("title", title)
            put("body", body)
            put("primaryColor", primaryColor)
            put("surfaceColor", surfaceColor)
            put("templateColor", surfaceColor)
            put("borderColor", borderColor)
            put("textColor", textColor)
            put("iconColor", iconColor)
            put("fontFamily", fontFamily)
            put("isCompact", isCompact)
            put("style", style)
            put("placement", placement)
            put("sideAlignment", sideAlignment)
            put("shapeIndex", shapeIndex)
            put("iconShapeName", iconShapeName)
            put("showOrnaments", showOrnaments)
            put("borderLineStyle", borderLineStyle)
            put("progressiveHighlight", progressiveHighlight)
            put("highlightColor", highlightColor)
            put("highlightSpeedMs", highlightSpeedMs)
            put("allowLater", allowLater)
            put("scale", scale)
            put("durationSeconds", if (overlayType == "circle") 0 else durationSeconds.coerceIn(3, 300))
            put("overlayType", overlayType)
            put("sectionKey", sectionKey)
            put("audioAsset", audioAsset)
            put("dayOfWeek", resolvedDayOfWeek)
            put("isWird", isWird)
            put("snoozeMinutes", snoozeMinutes.coerceIn(15, 240))
            put("quranPage", quranPage.coerceIn(1, 604))
            put("isPeriodic", false)
            put("intervalMinutes", 0)
        }

        val appContext = context.applicationContext
        bgExecutor.execute {
            try {
                appContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .edit()
                    .putString(id.toString(), data.toString())
                    .apply()
                scheduleNext(appContext, data)
            } catch (_: Exception) {
            }
        }
    }

    fun schedulePeriodic(
        context: Context,
        intervalMinutes: Int,
        primaryColor: Int,
        surfaceColor: Int,
        borderColor: Int,
        textColor: Int,
        iconColor: Int,
        placement: String = "أعلى الشاشة",
        sideAlignment: String = "وسط",
        shapeIndex: Int = 0,
        iconShapeName: String = "هلال",
        fontFamily: String = "Cairo",
        showOrnaments: Boolean = true,
        scale: Double = 0.72,
        durationSeconds: Int = 12,
        progressiveHighlight: Boolean = true,
        borderLineStyle: Int = 1,
        highlightColor: Int = 0,
        highlightSpeedMs: Int = 220
    ) {
        val safeInterval = intervalMinutes.coerceIn(1, 720)
        val data = JSONObject().apply {
            put("id", PERIODIC_ID)
            put("hour", 0)
            put("minute", 0)
            put("title", "ذكر الله")
            put("body", "__PERIODIC__")
            put("primaryColor", primaryColor)
            put("surfaceColor", surfaceColor)
            put("templateColor", surfaceColor)
            put("borderColor", borderColor)
            put("textColor", textColor)
            put("iconColor", iconColor)
            put("fontFamily", fontFamily)
            put("isCompact", true)
            put("style", "compact")
            put("placement", placement)
            put("sideAlignment", sideAlignment)
            put("shapeIndex", shapeIndex)
            put("iconShapeName", iconShapeName)
            put("showOrnaments", showOrnaments)
            put("borderLineStyle", borderLineStyle)
            put("progressiveHighlight", progressiveHighlight)
            put("highlightColor", highlightColor)
            put("highlightSpeedMs", highlightSpeedMs)
            put("allowLater", false)
            put("scale", scale)
            put("durationSeconds", durationSeconds.coerceIn(3, 300))
            put("overlayType", "compact")
            put("sectionKey", "")
            put("audioAsset", "")
            put("dayOfWeek", 0)
            put("isWird", false)
            put("isPeriodic", true)
            put("intervalMinutes", safeInterval)
        }

        val appContext = context.applicationContext
        bgExecutor.execute {
            try {
                appContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .edit()
                    .putString(PERIODIC_ID.toString(), data.toString())
                    .apply()
                scheduleNext(appContext, data)
            } catch (_: Exception) {
            }
        }
    }

    fun scheduleOneOff(context: Context, id: Int, minutes: Int) {
        val appContext = context.applicationContext
        bgExecutor.execute {
            scheduleOneOffDirect(appContext, id, minutes)
        }
    }

    private fun scheduleOneOffDirect(context: Context, id: Int, minutes: Int) {
        val saved = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(id.toString(), null)
        val data = if (saved != null) JSONObject(saved) else JSONObject()
        try {
            val statePrefs = context.getSharedPreferences(
                "FlutterSharedPreferences", Context.MODE_PRIVATE
            )
            val isQuranSnooze = id == QURAN_WIRD_ID ||
                data.optString("sectionKey", "").equals("quran", ignoreCase = true)

            val intent = if (isQuranSnooze) {
                val bmPage = readFlutterInt(statePrefs, "flutter.quran_bookmark_page_v1", -1)
                val lastPage = readFlutterInt(statePrefs, "flutter.quran_last_page_v1", 1)
                val targetPage = (if (bmPage in 1..604) bmPage else lastPage).coerceIn(1, 604)
                val goal = statePrefs.getString("flutter.quran_wird_reminder_goal_v1", "صفحة يومياً")
                    ?: "صفحة يومياً"
                Intent(context, DhikrOverlayReceiver::class.java).apply {
                    putExtra("id", QURAN_WIRD_ID)
                    putExtra("title", data.optString("title", "ورد القرآن الكريم"))
                    putExtra("body", "موعد ورد القرآن ($goal) — صفحة $targetPage")
                    putExtra("primaryColor", data.optInt("primaryColor", 0xFF2B6E57.toInt()))
                    putExtra("surfaceColor", data.optInt("surfaceColor", 0xFFFAF8F3.toInt()))
                    putExtra("templateColor", data.optInt("templateColor", data.optInt("surfaceColor", 0xFFFAF8F3.toInt())))
                    putExtra("borderColor", data.optInt("borderColor", 0xFF2B6E57.toInt()))
                    putExtra("textColor", data.optInt("textColor", 0xFF1F2220.toInt()))
                    putExtra("iconColor", data.optInt("iconColor", data.optInt("primaryColor", 0xFF2B6E57.toInt())))
                    putExtra("fontFamily", data.optString("fontFamily", "Cairo"))
                    putExtra("placement", data.optString("placement", "أعلى الشاشة"))
                    putExtra("sideAlignment", data.optString("sideAlignment", "وسط"))
                    putExtra("shapeIndex", data.optInt("shapeIndex", 0))
                    putExtra("iconShapeName", data.optString("iconShapeName", "هلال"))
                    putExtra("scale", data.optDouble("scale", 0.78))
                    putExtra("decoration", data.optBoolean("showOrnaments", true))
                    putExtra("borderLineStyle", data.optInt("borderLineStyle", 1))
                    putExtra("progressiveHighlight", data.optBoolean("progressiveHighlight", true))
                    putExtra("highlightColor", data.optInt("highlightColor", 0))
                    putExtra("highlightSpeedMs", data.optInt("highlightSpeedMs", 220))
                    putExtra("durationSeconds", data.optInt("durationSeconds", 35).coerceAtLeast(25))
                    putExtra("overlayType", "compact")
                    putExtra("sectionKey", "quran")
                    putExtra("quranPage", targetPage)
                    putExtra("isWird", false)
                    putExtra("allowLater", true)
                    putExtra("snoozeMinutes", 60)
                }
            } else {
                val state = JSONObject(
                    statePrefs.getString("flutter.wird_countdown_state_v2", "{}") ?: "{}"
                )
                val target = state.optInt("targetCount", 100).coerceAtLeast(1)
                val remaining = state.optInt("remainingCount", target).coerceIn(0, target)
                val body = state.optString("text", data.optString("body", "سبحان الله"))

                Intent(context, DhikrOverlayReceiver::class.java).apply {
                    putExtra("id", id)
                    putExtra("title", data.optString("title", "ورد اليوم"))
                    putExtra("body", body)
                    putExtra("remainingCount", remaining)
                    putExtra("targetCount", target)
                    putExtra("primaryColor", data.optInt("primaryColor", 0xFFF59E0B.toInt()))
                    putExtra("surfaceColor", data.optInt("surfaceColor", 0xFFFFFFFF.toInt()))
                    putExtra("templateColor", data.optInt("templateColor", data.optInt("surfaceColor", 0xFFFFFFFF.toInt())))
                    putExtra("borderColor", data.optInt("borderColor", 0xFFF5B014.toInt()))
                    putExtra("textColor", data.optInt("textColor", 0xFF1E1B12.toInt()))
                    putExtra("iconColor", data.optInt("iconColor", data.optInt("primaryColor", 0xFFF59E0B.toInt())))
                    putExtra("fontFamily", data.optString("fontFamily", "Cairo"))
                    putExtra("placement", data.optString("placement", "أعلى الشاشة"))
                    putExtra("sideAlignment", data.optString("sideAlignment", "وسط"))
                    putExtra("shapeIndex", data.optInt("shapeIndex", 0))
                    putExtra("iconShapeName", data.optString("iconShapeName", "هلال"))
                    putExtra("scale", data.optDouble("scale", 0.72))
                    putExtra("decoration", data.optBoolean("showOrnaments", true))
                    putExtra("borderLineStyle", data.optInt("borderLineStyle", 1))
                    putExtra("progressiveHighlight", data.optBoolean("progressiveHighlight", true))
                    putExtra("highlightColor", data.optInt("highlightColor", 0))
                    putExtra("highlightSpeedMs", data.optInt("highlightSpeedMs", 220))
                    putExtra("overlayType", "compact")
                    putExtra("isWird", true)
                    putExtra("snoozeMinutes", data.optInt("snoozeMinutes", 30))
                }
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context, id + 50, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val triggerAt = System.currentTimeMillis() + minutes.coerceIn(5, 240) * 60_000L
            dispatchAlarm(context, alarmManager, triggerAt, pendingIntent, useAlarmClock = true, id + 50)
        } catch (_: Exception) {
        }
    }

    private fun scheduleNext(
        context: Context,
        data: JSONObject
    ) {
        val id = data.getInt("id")
        val isPeriodic = data.optBoolean("isPeriodic", false)
        val intervalMinutes = data.optInt("intervalMinutes", 0)
        val sectionKey = data.optString("sectionKey", "")
        val weeklyDay = if (id == 8153 || sectionKey.equals("friday", ignoreCase = true)) {
            Calendar.FRIDAY
        } else {
            data.optInt("dayOfWeek", 0)
        }

        val triggerAtMillis: Long = if (isPeriodic && intervalMinutes > 0) {
            System.currentTimeMillis() + intervalMinutes * 60_000L
        } else {
            val hour = data.optInt("hour", 8)
            val minute = data.optInt("minute", 0)
            val calendar = Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)

                if (weeklyDay in Calendar.SUNDAY..Calendar.SATURDAY) {
                    while (get(Calendar.DAY_OF_WEEK) != weeklyDay || timeInMillis <= System.currentTimeMillis()) {
                        add(Calendar.DAY_OF_YEAR, 1)
                    }
                } else if (timeInMillis <= System.currentTimeMillis()) {
                    add(Calendar.DAY_OF_YEAR, 1)
                }
            }
            calendar.timeInMillis
        }

        val isCompact = data.optBoolean("isCompact", false)
        val style = data.optString("style", if (isCompact) "compact" else "standard")
        val placement = data.optString(
            "placement",
            if (isCompact) "أعلى الشاشة" else "وسط الشاشة"
        )

        val intent = Intent(
            context,
            DhikrOverlayReceiver::class.java
        ).apply {
            putExtra("id", id)
            putExtra("title", data.optString("title", "ذكر الله"))
            putExtra("body", data.optString("body", ""))
            putExtra("remainingCount", 0)
            putExtra("primaryColor", data.optInt("primaryColor", 0xFF0F766E.toInt()))
            putExtra("surfaceColor", data.optInt("surfaceColor", 0xFFFFFFFF.toInt()))
            putExtra("templateColor", data.optInt("templateColor", data.optInt("surfaceColor", 0xFFFFFFFF.toInt())))
            putExtra("borderColor", data.optInt("borderColor", 0xFF2DD4BF.toInt()))
            putExtra("textColor", data.optInt("textColor", 0xFF102A27.toInt()))
            putExtra("iconColor", data.optInt("iconColor", data.optInt("primaryColor", 0xFF0F766E.toInt())))
            putExtra("fontFamily", data.optString("fontFamily", "Cairo"))
            putExtra("isCompact", isCompact)
            putExtra("compact", isCompact)
            putExtra("smallNotification", isCompact)
            putExtra("style", style)
            putExtra("mode", style)
            putExtra("placement", placement)
            putExtra("sideAlignment", data.optString("sideAlignment", "وسط"))
            putExtra("shapeIndex", data.optInt("shapeIndex", 0))
            putExtra("iconShapeName", data.optString("iconShapeName", "هلال"))
            putExtra("showOrnaments", data.optBoolean("showOrnaments", true))
            putExtra("decoration", data.optBoolean("showOrnaments", true))
            putExtra("borderLineStyle", data.optInt("borderLineStyle", 1))
            putExtra("progressiveHighlight", data.optBoolean("progressiveHighlight", true))
            putExtra("highlightColor", data.optInt("highlightColor", 0))
            putExtra("highlightSpeedMs", data.optInt("highlightSpeedMs", 220))
            putExtra("allowLater", data.optBoolean("allowLater", false))
            putExtra("scale", data.optDouble("scale", 0.72))
            putExtra("durationSeconds", data.optInt("durationSeconds", 12))
            putExtra("overlayType", data.optString("overlayType", "compact"))
            putExtra("sectionKey", sectionKey)
            putExtra("audioAsset", data.optString("audioAsset", ""))
            putExtra("dayOfWeek", weeklyDay)
            putExtra("isWird", data.optBoolean("isWird", false))
            putExtra("snoozeMinutes", data.optInt("snoozeMinutes", 30))
            putExtra("quranPage", data.optInt("quranPage", 1))
            putExtra("isPeriodic", isPeriodic)
        }

        val pendingIntent = PendingIntent.getBroadcast(
            context,
            id,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or
                PendingIntent.FLAG_IMMUTABLE
        )

        val alarmManager = context.getSystemService(
            Context.ALARM_SERVICE
        ) as AlarmManager

        dispatchAlarm(
            context = context,
            alarmManager = alarmManager,
            triggerAtMillis = triggerAtMillis,
            pendingIntent = pendingIntent,
            useAlarmClock = !isPeriodic,
            showRequestCode = id + 100
        )
    }

    private fun dispatchAlarm(
        context: Context,
        alarmManager: AlarmManager,
        triggerAtMillis: Long,
        pendingIntent: PendingIntent,
        useAlarmClock: Boolean,
        showRequestCode: Int
    ) {
        val canExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarmManager.canScheduleExactAlarms()
        try {
            if (useAlarmClock && canExact && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                val showIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
                    it.addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP
                    )
                    PendingIntent.getActivity(
                        context,
                        showRequestCode,
                        it,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                }
                alarmManager.setAlarmClock(
                    AlarmManager.AlarmClockInfo(triggerAtMillis, showIntent),
                    pendingIntent
                )
            } else {
                // الإشعار الدوري يستخدم RTC (بدون WAKEUP) حتى لا يوقظ الهاتف وقت السكون أو يستنزف البطارية،
                // ومع setExact يظهر في وقته الدقيق بالثانية ما دام الهاتف مفتوحاً بيدك (بدل تأخير set العشوائي).
                if (canExact && Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
                    alarmManager.setExact(
                        AlarmManager.RTC,
                        triggerAtMillis,
                        pendingIntent
                    )
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
                    alarmManager.setWindow(
                        AlarmManager.RTC,
                        triggerAtMillis,
                        15_000L,
                        pendingIntent
                    )
                } else {
                    alarmManager.set(
                        AlarmManager.RTC,
                        triggerAtMillis,
                        pendingIntent
                    )
                }
            }
        } catch (_: SecurityException) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
                    alarmManager.setWindow(
                        AlarmManager.RTC,
                        triggerAtMillis,
                        15_000L,
                        pendingIntent
                    )
                } else {
                    alarmManager.set(
                        AlarmManager.RTC,
                        triggerAtMillis,
                        pendingIntent
                    )
                }
            } catch (_: Exception) {
            }
        }
    }

    fun reschedule(context: Context, id: Int) {
        val prefs = context.getSharedPreferences(
            PREFS,
            Context.MODE_PRIVATE
        )

        val saved = prefs.getString(id.toString(), null) ?: return

        try {
            scheduleNext(context, JSONObject(saved))
        } catch (_: Exception) {
        }
    }

    fun cancel(context: Context, id: Int) {
        val appContext = context.applicationContext
        bgExecutor.execute {
            try {
                val intent = Intent(
                    appContext,
                    DhikrOverlayReceiver::class.java
                )

                val pendingIntent = PendingIntent.getBroadcast(
                    appContext,
                    id,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or
                        PendingIntent.FLAG_IMMUTABLE
                )

                val alarmManager = appContext.getSystemService(
                    Context.ALARM_SERVICE
                ) as AlarmManager

                alarmManager.cancel(pendingIntent)

                val snoozePendingIntent = PendingIntent.getBroadcast(
                    appContext,
                    id + 50,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or
                        PendingIntent.FLAG_IMMUTABLE
                )
                alarmManager.cancel(snoozePendingIntent)

                appContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .edit()
                    .remove(id.toString())
                    .apply()
            } catch (_: Exception) {
            }
        }
    }

    fun restoreAll(context: Context) {
        val prefs = context.getSharedPreferences(
            PREFS,
            Context.MODE_PRIVATE
        )

        for (value in prefs.all.values) {
            try {
                val data = JSONObject(value.toString())
                scheduleNext(context, data)
            } catch (_: Exception) {
            }
        }
    }
}
