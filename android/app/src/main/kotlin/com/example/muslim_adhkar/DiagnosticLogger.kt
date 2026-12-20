package com.example.muslim_adhkar

import android.Manifest
import android.app.AlarmManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

object DiagnosticLogger {
    private const val PREFS_NAME = "azkari_diag_logs_v1"
    private const val KEY_LOGS = "events"
    private const val MAX_LOGS = 160

    @Synchronized
    fun log(context: Context, tag: String, message: String) {
        try {
            val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val arr = try {
                JSONArray(prefs.getString(KEY_LOGS, "[]") ?: "[]")
            } catch (_: Exception) {
                JSONArray()
            }
            val stamp = SimpleDateFormat("MM-dd HH:mm:ss", Locale.US).format(Date())
            arr.put("[$stamp] [$tag] $message")
            val trimmed = JSONArray()
            val start = (arr.length() - MAX_LOGS).coerceAtLeast(0)
            for (i in start until arr.length()) {
                trimmed.put(arr.getString(i))
            }
            prefs.edit().putString(KEY_LOGS, trimmed.toString()).apply()
        } catch (_: Exception) {
        }
    }

    @Synchronized
    fun clear(context: Context) {
        try {
            context.applicationContext
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .remove(KEY_LOGS)
                .apply()
        } catch (_: Exception) {
        }
    }

    private fun readAnyInt(prefs: android.content.SharedPreferences, key: String, fallback: Int): Int {
        return try {
            when (val raw = prefs.all[key]) {
                is Number -> raw.toInt()
                is String -> raw.toIntOrNull() ?: fallback
                else -> fallback
            }
        } catch (_: Exception) {
            fallback
        }
    }

    private fun readAnyLong(prefs: android.content.SharedPreferences, key: String, fallback: Long): Long {
        return try {
            when (val raw = prefs.all[key]) {
                is Number -> raw.toLong()
                is String -> raw.toLongOrNull() ?: fallback
                else -> fallback
            }
        } catch (_: Exception) {
            fallback
        }
    }

    fun getFullReport(context: Context): String {
        val appCtx = context.applicationContext
        val sb = StringBuilder()
        val nowStr = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(Date())
        sb.appendLine("=== AZKARI DIAGNOSTIC REPORT ===")
        sb.appendLine("Time: $nowStr")
        sb.appendLine("Device: ${Build.MANUFACTURER} ${Build.MODEL} (Android ${Build.VERSION.RELEASE} / SDK ${Build.VERSION.SDK_INT})")
        sb.appendLine()

        // Permissions
        val notifEnabled = try {
            NotificationManagerCompat.from(appCtx).areNotificationsEnabled()
        } catch (_: Exception) {
            false
        }
        val postNotifPerm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(appCtx, Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
        val alarmManager = appCtx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val exactAlarm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            alarmManager?.canScheduleExactAlarms() == true
        } else {
            true
        }
        val pm = appCtx.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val ignoreBattery = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            pm?.isIgnoringBatteryOptimizations(appCtx.packageName) == true
        } else {
            true
        }
        val canOverlay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(appCtx)
        } else {
            true
        }
        sb.appendLine("[PERMISSIONS]")
        sb.appendLine("notificationsEnabled=$notifEnabled | POST_NOTIFICATIONS=$postNotifPerm")
        sb.appendLine("canScheduleExactAlarms=$exactAlarm | ignoreBatteryOpt=$ignoreBattery | overlay=$canOverlay")
        sb.appendLine()

        // Flutter prefs snapshot
        val fPrefs = appCtx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val theme = fPrefs.getString("flutter.appThemeMode", "(unset)")
        val generalOn = fPrefs.getBoolean("flutter.generalNotifications", true)
        val morningOn = fPrefs.getBoolean("flutter.morningNotifications", true)
        val eveningOn = fPrefs.getBoolean("flutter.eveningNotifications", true)
        val periodicOn = fPrefs.getBoolean("flutter.periodicNotifications", true)
        val mH = readAnyInt(fPrefs, "flutter.morningHour", -1)
        val mM = readAnyInt(fPrefs, "flutter.morningMinute", -1)
        val eH = readAnyInt(fPrefs, "flutter.eveningHour", -1)
        val eM = readAnyInt(fPrefs, "flutter.eveningMinute", -1)
        val lastPeriodicMs = readAnyLong(fPrefs, "flutter.azkari_last_periodic_ms_v1", 0L)
        val lastPeriodicStr = if (lastPeriodicMs > 0L) {
            SimpleDateFormat("MM-dd HH:mm:ss", Locale.US).format(Date(lastPeriodicMs))
        } else {
            "never"
        }
        sb.appendLine("[SETTINGS]")
        sb.appendLine("theme=$theme | general=$generalOn | morning=$morningOn | evening=$eveningOn | periodic=$periodicOn")
        sb.appendLine("morningPref=${mH}:${mM} | eveningPref=${eH}:${eM} | lastPeriodic=$lastPeriodicStr")
        sb.appendLine()

        // Prayer schedule snapshot
        sb.appendLine("[SAVED PRAYERS]")
        try {
            val prayers = AdhanScheduler.loadPrayers(appCtx)
            if (prayers.isEmpty()) {
                sb.appendLine("(empty)")
            } else {
                for (p in prayers) {
                    val enabled = AdhanScheduler.isPrayerEnabled(appCtx, p.name)
                    val hhmm = String.format(Locale.US, "%02d:%02d", p.hour, p.minute)
                    sb.appendLine("${p.name}: $hhmm (enabled=$enabled)")
                }
            }
        } catch (e: Exception) {
            sb.appendLine("error reading prayers: ${e.message}")
        }
        sb.appendLine()

        // Dhikr overlay schedules
        sb.appendLine("[DHIKR SCHEDULES]")
        try {
            val dPrefs = appCtx.getSharedPreferences("dhikr_overlay_schedule", Context.MODE_PRIVATE)
            if (dPrefs.all.isEmpty()) {
                sb.appendLine("(empty)")
            } else {
                for ((k, v) in dPrefs.all.toSortedMap()) {
                    try {
                        val obj = JSONObject(v.toString())
                        val hhmm = String.format(Locale.US, "%02d:%02d", obj.optInt("hour", 0), obj.optInt("minute", 0))
                        sb.appendLine(
                            "id=$k time=$hhmm type=${obj.optString("overlayType")} sec=${obj.optString("sectionKey")} " +
                                "periodic=${obj.optBoolean("isPeriodic")} interval=${obj.optInt("intervalMinutes")}m"
                        )
                    } catch (_: Exception) {
                        sb.appendLine("id=$k raw=(invalid json)")
                    }
                }
            }
        } catch (e: Exception) {
            sb.appendLine("error reading dhikr schedules: ${e.message}")
        }
        sb.appendLine()

        // Recent event logs
        sb.appendLine("[EVENTS - LATEST LAST]")
        try {
            val lPrefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val arr = JSONArray(lPrefs.getString(KEY_LOGS, "[]") ?: "[]")
            if (arr.length() == 0) {
                sb.appendLine("(no events yet)")
            } else {
                for (i in 0 until arr.length()) {
                    sb.appendLine(arr.getString(i))
                }
            }
        } catch (e: Exception) {
            sb.appendLine("error reading events: ${e.message}")
        }
        return sb.toString()
    }
}
