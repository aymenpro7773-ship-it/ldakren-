
package com.example.muslim_adhkar

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import java.util.Calendar
import java.util.Locale

data class PrayerAlarmEntry(
    val name: String,
    val hour: Int,
    val minute: Int
)

object AdhanScheduler {

    private const val TAG = "AdhanScheduler"

    const val PREFS_NAME = "azkari_native_adhan_prefs"
    const val PRAYERS_JSON_KEY = "scheduled_prayers_json"
    const val MASTER_ENABLED_KEY = "adhan_master_enabled"
    const val DISABLED_PRAYERS_KEY = "adhan_disabled_prayers"

    const val EXTRA_PRAYER_NAME = "extra_prayer_name"
    const val EXTRA_PRAYER_HOUR = "extra_prayer_hour"
    const val EXTRA_PRAYER_MINUTE = "extra_prayer_minute"
    const val EXTRA_IS_NEXT_DAY = "extra_is_next_day"

    private const val ACTION_PREFIX =
        "com.example.muslim_adhkar.ACTION_TRIGGER_ADHAN_"

    val FIVE_PRAYERS = listOf(
        "الفجر",
        "الظهر",
        "العصر",
        "المغرب",
        "العشاء"
    )

    private fun prayerIndex(name: String): Int {
        val idx = FIVE_PRAYERS.indexOf(name)
        return if (idx >= 0) idx else 99
    }

    private fun isValidPrayer(prayer: PrayerAlarmEntry): Boolean {
        return prayer.name in FIVE_PRAYERS &&
                prayer.hour in 0..23 &&
                prayer.minute in 0..59
    }

    fun isMasterEnabled(context: Context): Boolean {
        val prefs = context.getSharedPreferences(
            PREFS_NAME,
            Context.MODE_PRIVATE
        )

        return prefs.getBoolean(
            MASTER_ENABLED_KEY,
            true
        )
    }

    fun setMasterEnabled(
        context: Context,
        enabled: Boolean
    ) {
        val prefs = context.getSharedPreferences(
            PREFS_NAME,
            Context.MODE_PRIVATE
        )

        prefs.edit()
            .putBoolean(MASTER_ENABLED_KEY, enabled)
            .apply()

        if (!enabled) {
            cancelAll(context)
        } else {
            rescheduleSaved(context)
        }
    }

    fun getDisabledPrayers(context: Context): Set<String> {
        val prefs = context.getSharedPreferences(
            PREFS_NAME,
            Context.MODE_PRIVATE
        )

        val raw = prefs.getString(
            DISABLED_PRAYERS_KEY,
            ""
        ) ?: ""

        if (raw.isBlank()) return emptySet()

        return raw.split(",")
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .toSet()
    }

    fun setPrayerEnabled(
        context: Context,
        prayerName: String,
        enabled: Boolean
    ) {
        if (prayerName !in FIVE_PRAYERS) return

        val prefs = context.getSharedPreferences(
            PREFS_NAME,
            Context.MODE_PRIVATE
        )

        val current = getDisabledPrayers(context).toMutableSet()

        if (enabled) {
            current.remove(prayerName)
        } else {
            current.add(prayerName)
        }

        prefs.edit()
            .putString(
                DISABLED_PRAYERS_KEY,
                current.joinToString(",")
            )
            .apply()

        if (enabled) {
            if (!isMasterEnabled(context)) return

            val prayer = loadPrayers(context)
                .firstOrNull { it.name == prayerName }

            if (prayer != null) {
                schedulePrayer(
                    context,
                    prayer,
                    isNextDay = false
                )
            }
        } else {
            cancelPrayer(
                context,
                prayerName
            )
        }
    }

    fun isPrayerEnabled(
        context: Context,
        prayerName: String
    ): Boolean {
        if (!isMasterEnabled(context)) return false

        return !getDisabledPrayers(context).contains(prayerName)
    }

    fun savePrayers(
        context: Context,
        prayers: List<PrayerAlarmEntry>
    ) {
        val jsonArray = org.json.JSONArray()

        for (prayer in prayers) {
            if (!isValidPrayer(prayer)) continue

            val obj = org.json.JSONObject()

            obj.put("name", prayer.name)
            obj.put("hour", prayer.hour)
            obj.put("minute", prayer.minute)

            jsonArray.put(obj)
        }

        context.getSharedPreferences(
            PREFS_NAME,
            Context.MODE_PRIVATE
        ).edit()
            .putString(
                PRAYERS_JSON_KEY,
                jsonArray.toString()
            )
            .apply()
    }

    fun loadPrayers(context: Context): List<PrayerAlarmEntry> {
        val prefs = context.getSharedPreferences(
            PREFS_NAME,
            Context.MODE_PRIVATE
        )

        val raw = prefs.getString(
            PRAYERS_JSON_KEY,
            null
        ) ?: return emptyList()

        return try {
            val arr = org.json.JSONArray(raw)
            val result = mutableListOf<PrayerAlarmEntry>()

            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)

                val name = obj.optString("name", "")
                val hour = obj.optInt("hour", -1)
                val minute = obj.optInt("minute", -1)

                val prayer = PrayerAlarmEntry(
                    name,
                    hour,
                    minute
                )

                if (isValidPrayer(prayer)) {
                    result.add(prayer)
                }
            }

            // ضمان عدم تكرار اسم الصلاة في البيانات المخزنة
            result.distinctBy { it.name }

        } catch (e: Exception) {
            Log.e(
                TAG,
                "Failed to load saved prayers",
                e
            )

            emptyList()
        }
    }

    fun scheduleAll(
        context: Context,
        prayers: List<PrayerAlarmEntry>
    ) {
        val validFive = FIVE_PRAYERS.mapNotNull { name ->
            prayers.firstOrNull {
                it.name == name &&
                        it.hour in 0..23 &&
                        it.minute in 0..59
            }
        }

        if (validFive.size != FIVE_PRAYERS.size) {
            Log.w(
                TAG,
                "Skipping scheduleAll: expected 5 prayers, got ${validFive.size}"
            )

            return
        }

        // إلغاء المواعيد القديمة قبل إنشاء الجديدة
        cancelAll(context)

        // حفظ المواقيت الجديدة
        savePrayers(
            context,
            validFive
        )

        if (!isMasterEnabled(context)) {
            Log.i(
                TAG,
                "Adhan disabled; alarms cancelled"
            )

            return
        }

        for (prayer in validFive) {
            schedulePrayer(
                context,
                prayer,
                isNextDay = false
            )
        }

        Log.i(
            TAG,
            "All five prayer alarms scheduled"
        )
    }

    fun rescheduleSaved(context: Context) {
        val saved = loadPrayers(context)

        if (saved.size != FIVE_PRAYERS.size) {
            Log.w(
                TAG,
                "Cannot reschedule: saved prayer times incomplete"
            )

            return
        }

        scheduleAll(
            context,
            saved
        )
    }

    fun schedulePrayer(
        context: Context,
        prayer: PrayerAlarmEntry,
        isNextDay: Boolean
    ) {
        if (!isValidPrayer(prayer)) {
            Log.w(
                TAG,
                "Invalid prayer entry: ${prayer.name}"
            )

            return
        }

        if (!isMasterEnabled(context)) {
            cancelPrayer(
                context,
                prayer.name
            )

            return
        }

        if (!isPrayerEnabled(context, prayer.name)) {
            cancelPrayer(
                context,
                prayer.name
            )

            return
        }

        val now = Calendar.getInstance()

        val target = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, prayer.hour)
            set(Calendar.MINUTE, prayer.minute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }

        /*
         * إذا كان الموعد قد مر اليوم أو كانت الجدولة لليوم التالي،
         * نضيف يومًا كاملًا.
         */
        if (
            isNextDay ||
            target.timeInMillis <= now.timeInMillis + 1500L
        ) {
            target.add(
                Calendar.DAY_OF_YEAR,
                1
            )
        }

        setAlarm(
            context,
            prayer,
            target.timeInMillis
        )
    }

    fun scheduleNextDay(
        context: Context,
        prayerName: String,
        hour: Int,
        minute: Int
    ) {
        if (prayerName !in FIVE_PRAYERS) return

        if (hour !in 0..23 || minute !in 0..59) {
            Log.w(
                TAG,
                "Invalid next day prayer time: $prayerName"
            )

            return
        }

        if (!isMasterEnabled(context)) return

        if (!isPrayerEnabled(context, prayerName)) {
            cancelPrayer(
                context,
                prayerName
            )

            return
        }

        val entry = PrayerAlarmEntry(
            prayerName,
            hour,
            minute
        )

        val saved = loadPrayers(context).toMutableList()

        val index = saved.indexOfFirst {
            it.name == prayerName
        }

        if (index >= 0) {
            saved[index] = entry
        } else {
            saved.add(entry)
        }

        savePrayers(
            context,
            saved
        )

        schedulePrayer(
            context,
            entry,
            isNextDay = true
        )

        Log.d(
            TAG,
            "Next day scheduled for $prayerName"
        )
    }

    private fun setAlarm(
        context: Context,
        prayer: PrayerAlarmEntry,
        triggerAtMillis: Long
    ) {
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE)
                    as? AlarmManager ?: return

        val pendingIntent = buildPendingIntent(
            context,
            prayer
        )

        // إزالة الموعد السابق للصلاة نفسها
        alarmManager.cancel(pendingIntent)

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {

                if (alarmManager.canScheduleExactAlarms()) {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent
                    )
                } else {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent
                    )
                }

            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {

                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pendingIntent
                )

            } else {

                alarmManager.setExact(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pendingIntent
                )
            }

            val formattedTime = String.format(
                Locale.US,
                "%02d:%02d",
                prayer.hour,
                prayer.minute
            )

            Log.d(
                TAG,
                "Scheduled ${prayer.name} at $formattedTime -> $triggerAtMillis"
            )

        } catch (e: SecurityException) {
            Log.w(
                TAG,
                "Exact alarm permission unavailable",
                e
            )

            try {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pendingIntent
                )

            } catch (inner: Exception) {
                Log.e(
                    TAG,
                    "Fallback alarm failed for ${prayer.name}",
                    inner
                )
            }

        } catch (e: Exception) {
            Log.e(
                TAG,
                "Failed to schedule ${prayer.name}",
                e
            )
        }
    }

    fun cancelPrayer(
        context: Context,
        prayerName: String
    ) {
        if (prayerName !in FIVE_PRAYERS) return

        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE)
                    as? AlarmManager ?: return

        val pendingIntent = buildCancellationPendingIntent(
            context,
            prayerName
        ) ?: return

        try {
            alarmManager.cancel(pendingIntent)
            pendingIntent.cancel()

            Log.d(
                TAG,
                "Cancelled alarm for $prayerName"
            )

        } catch (e: Exception) {
            Log.e(
                TAG,
                "Failed to cancel $prayerName",
                e
            )
        }
    }

    fun cancelAll(context: Context) {
        for (name in FIVE_PRAYERS) {
            cancelPrayer(
                context,
                name
            )
        }

        Log.d(
            TAG,
            "All prayer alarms cancelled"
        )
    }

    private fun buildPendingIntent(
        context: Context,
        prayer: PrayerAlarmEntry
    ): PendingIntent {
        val index = prayerIndex(prayer.name)

        val intent = Intent(
            context,
            AdhanAlarmReceiver::class.java
        ).apply {
            action = ACTION_PREFIX + index

            putExtra(
                EXTRA_PRAYER_NAME,
                prayer.name
            )

            putExtra(
                EXTRA_PRAYER_HOUR,
                prayer.hour
            )

            putExtra(
                EXTRA_PRAYER_MINUTE,
                prayer.minute
            )

            putExtra(
                EXTRA_IS_NEXT_DAY,
                false
            )
        }

        val flags =
            PendingIntent.FLAG_UPDATE_CURRENT or
                    PendingIntent.FLAG_IMMUTABLE

        return PendingIntent.getBroadcast(
            context,
            7100 + index,
            intent,
            flags
        )
    }

    private fun buildCancellationPendingIntent(
        context: Context,
        prayerName: String
    ): PendingIntent? {
        val index = prayerIndex(prayerName)

        val intent = Intent(
            context,
            AdhanAlarmReceiver::class.java
        ).apply {
            action = ACTION_PREFIX + index
        }

        val flags =
            PendingIntent.FLAG_NO_CREATE or
                    PendingIntent.FLAG_IMMUTABLE

        return PendingIntent.getBroadcast(
            context,
            7100 + index,
            intent,
            flags
        )
    }
}
