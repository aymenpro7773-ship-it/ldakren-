package com.example.muslim_adhkar

import android.app.Activity
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.atan
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.tan

data class PrayerAlarmEntry(
    val name: String,
    val hour: Int,
    val minute: Int
)

object OemPowerHelper {
    private fun brandBlob(): String {
        return "${Build.MANUFACTURER} ${Build.BRAND} ${Build.MODEL}".lowercase(Locale.US)
    }

    fun isXiaomiFamily(): Boolean {
        val b = brandBlob()
        return b.contains("xiaomi") || b.contains("redmi") || b.contains("poco") || b.contains("blackshark")
    }

    fun isOppoRealmeOnePlus(): Boolean {
        val b = brandBlob()
        return b.contains("oppo") || b.contains("realme") || b.contains("oneplus")
    }

    fun isVivoFamily(): Boolean {
        val b = brandBlob()
        return b.contains("vivo") || b.contains("iqoo")
    }

    fun isHuaweiOrHonor(): Boolean {
        val b = brandBlob()
        return b.contains("huawei") || b.contains("honor")
    }

    fun isTranssionFamily(): Boolean {
        val b = brandBlob()
        return b.contains("tecno") || b.contains("infinix") || b.contains("itel")
    }

    fun isAggressiveOem(): Boolean {
        val b = brandBlob()
        return isXiaomiFamily() ||
            isOppoRealmeOnePlus() ||
            isVivoFamily() ||
            isHuaweiOrHonor() ||
            isTranssionFamily() ||
            b.contains("meizu") ||
            b.contains("asus") ||
            b.contains("letv") ||
            b.contains("leeco") ||
            b.contains("lenovo")
    }

    private fun canResolve(context: Context, intent: Intent): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.queryIntentActivities(
                    intent,
                    PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong())
                ).isNotEmpty()
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.queryIntentActivities(
                    intent,
                    PackageManager.MATCH_DEFAULT_ONLY
                ).isNotEmpty()
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun tryStartIntents(context: Context, intents: List<Intent>): Boolean {
        for (intent in intents) {
            try {
                if (context !is Activity) {
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                if (canResolve(context, intent)) {
                    context.startActivity(intent)
                    return true
                }
            } catch (_: Exception) {
            }
        }
        return false
    }

    private fun openAppDetailsFallback(context: Context): Boolean {
        return try {
            val intent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:${context.packageName}")
            )
            if (context !is Activity) {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    fun openAutostartSettings(context: Context): Boolean {
        val pkg = context.packageName
        val candidates = mutableListOf<Intent>()

        if (isXiaomiFamily()) {
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.miui.securitycenter",
                        "com.miui.permcenter.autostart.AutoStartManagementActivity"
                    )
                )
            )
            candidates.add(
                Intent("miui.intent.action.OP_AUTO_START").addCategory(Intent.CATEGORY_DEFAULT)
            )
        }

        if (isOppoRealmeOnePlus()) {
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.coloros.safecenter",
                        "com.coloros.safecenter.permission.startup.StartupAppListActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.coloros.safecenter",
                        "com.coloros.safecenter.startupapp.StartupAppListActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.oplus.safecenter",
                        "com.oplus.safecenter.permission.startup.StartupAppListActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.oppo.safe",
                        "com.oppo.safe.permission.startup.StartupAppListActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.oneplus.security",
                        "com.oneplus.security.chainlaunch.view.ChainLaunchAppListActivity"
                    )
                )
            )
        }

        if (isVivoFamily()) {
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.vivo.permissionmanager",
                        "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.iqoo.secure",
                        "com.iqoo.secure.ui.phoneoptimize.BgStartUpManagerActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.iqoo.secure",
                        "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.vivo.permissionmanager",
                        "com.vivo.permissionmanager.activity.PurviewTabActivity"
                    )
                )
            )
        }

        if (isHuaweiOrHonor()) {
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.huawei.systemmanager",
                        "com.huawei.systemmanager.appcontrol.activity.StartupAppControlActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.huawei.systemmanager",
                        "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.huawei.systemmanager",
                        "com.huawei.systemmanager.optimize.process.ProtectActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.hihonor.systemmanager",
                        "com.hihonor.systemmanager.appcontrol.activity.StartupAppControlActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.hihonor.systemmanager",
                        "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity"
                    )
                )
            )
        }

        if (isTranssionFamily()) {
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.transsion.phonemaster",
                        "com.cyin.himgr.autostart.AutoStartActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.transsion.powercenter",
                        "com.transsion.powercenter.autostart.AutoStartActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.itel.phonemaster",
                        "com.cyin.himgr.autostart.AutoStartActivity"
                    )
                )
            )
        }

        candidates.add(
            Intent().setComponent(
                ComponentName(
                    "com.asus.mobilemanager",
                    "com.asus.mobilemanager.autostart.AutoStartActivity"
                )
            )
        )
        candidates.add(
            Intent().setComponent(
                ComponentName(
                    "com.letv.android.letvsafe",
                    "com.letv.android.letvsafe.AutobootManageActivity"
                )
            )
        )
        candidates.add(
            Intent("com.meizu.safe.security.SHOW_APPSEC")
                .addCategory(Intent.CATEGORY_DEFAULT)
                .putExtra("packageName", pkg)
        )

        if (tryStartIntents(context, candidates)) return true
        return openAppDetailsFallback(context)
    }

    fun openOemBatterySettings(context: Context): Boolean {
        val pkg = context.packageName
        val appLabel = try {
            context.applicationInfo.loadLabel(context.packageManager).toString()
        } catch (_: Exception) {
            "أذكاري"
        }

        val candidates = mutableListOf<Intent>()

        if (isXiaomiFamily()) {
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.miui.powerkeeper",
                        "com.miui.powerkeeper.ui.HiddenAppsConfigActivity"
                    )
                ).apply {
                    putExtra("package_name", pkg)
                    putExtra("package_label", appLabel)
                }
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.miui.powerkeeper",
                        "com.miui.powerkeeper.ui.HiddenAppsContainerManagementActivity"
                    )
                )
            )
        }

        if (isOppoRealmeOnePlus()) {
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.oplus.battery",
                        "com.oplus.powermanager.fuelgaue.PowerUsageModelActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.coloros.oppoguardelf",
                        "com.coloros.powermanager.fuelgaue.PowerUsageModelActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.coloros.oppoguardelf",
                        "com.coloros.powermanager.fuelgaue.PowerConsumptionActivity"
                    )
                )
            )
        }

        if (isVivoFamily()) {
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.vivo.abe",
                        "com.vivo.applicationbehaviorengine.ui.ExcessivePowerManagerActivity"
                    )
                )
            )
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.iqoo.powersaving",
                        "com.iqoo.powersaving.PowerSavingManagerActivity"
                    )
                )
            )
        }

        if (isHuaweiOrHonor()) {
            if (openAutostartSettings(context)) return true
        }

        if (tryStartIntents(context, candidates)) return true

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                val intent = Intent(
                    Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                    Uri.parse("package:$pkg")
                )
                if (context !is Activity) intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
                return true
            } catch (_: Exception) {
            }
        }

        return openAppDetailsFallback(context)
    }

    fun openOemLockscreenSettings(context: Context): Boolean {
        val pkg = context.packageName
        val candidates = mutableListOf<Intent>()

        if (isXiaomiFamily()) {
            candidates.add(
                Intent("miui.intent.action.APP_PERM_EDITOR").apply {
                    setClassName(
                        "com.miui.securitycenter",
                        "com.miui.permcenter.permissions.PermissionsEditorActivity"
                    )
                    putExtra("extra_pkgname", pkg)
                }
            )
            candidates.add(
                Intent("miui.intent.action.APP_PERM_EDITOR").apply {
                    setClassName(
                        "com.miui.securitycenter",
                        "com.miui.permcenter.permissions.AppPermissionsEditorActivity"
                    )
                    putExtra("extra_pkgname", pkg)
                }
            )
        }

        if (isOppoRealmeOnePlus()) {
            candidates.add(
                Intent().setComponent(
                    ComponentName(
                        "com.coloros.safecenter",
                        "com.coloros.safecenter.permission.floatwindow.FloatWindowListActivity"
                    )
                )
            )
        }

        if (tryStartIntents(context, candidates)) return true
        return openAppDetailsFallback(context)
    }

    fun getDeviceInfoMap(context: Context): Map<String, Any> {
        return mapOf(
            "manufacturer" to Build.MANUFACTURER,
            "brand" to Build.BRAND,
            "model" to Build.MODEL,
            "isAggressiveOem" to isAggressiveOem(),
            "isXiaomi" to isXiaomiFamily(),
            "isOppoRealme" to isOppoRealmeOnePlus(),
            "isVivo" to isVivoFamily(),
            "isHuaweiOrHonor" to isHuaweiOrHonor(),
            "isTranssion" to isTranssionFamily(),
            "keepAliveEnabled" to AdhanScheduler.isKeepAliveEnabled(context),
            "keepAliveServiceDeclared" to AdhanKeepAliveService.isServiceDeclared(context),
            "keepAliveRunning" to AdhanKeepAliveService.isRunningNow
        )
    }
}

object AdhanScheduler {

    private const val TAG = "AdhanScheduler"

    const val PREFS_NAME = "azkari_native_adhan_prefs"
    const val PRAYERS_JSON_KEY = "scheduled_prayers_json"
    const val MASTER_ENABLED_KEY = "adhan_master_enabled"
    const val DISABLED_PRAYERS_KEY = "adhan_disabled_prayers"
    private const val LAST_SCHEDULE_SIG_KEY = "last_schedule_signature_v1"

    @Volatile
    private var lastScheduleSigMem: String? = null
    @Volatile
    private var lastScheduleAtMs: Long = 0L
    private const val RAPID_DUP_WINDOW_MS = 2_500L

    private val schedulerExecutor = Executors.newSingleThreadExecutor()

    private const val FLUTTER_PREFS = "FlutterSharedPreferences"
    private const val FLUTTER_MASTER_KEY = "flutter.azkari_adhan_master_enabled_v1"
    private const val FLUTTER_DISABLED_KEY = "flutter.azkari_adhan_disabled_prayers_v1"
    private const val FLUTTER_MANUAL_MODE_KEY = "flutter.azkari_manual_prayers_mode_v1"
    private const val FLUTTER_MANUAL_PRAYERS_KEY = "flutter.azkari_prayer_times_v1"
    private const val FLUTTER_ONLINE_CACHE_KEY = "flutter.azkari_online_prayer_cache_v1"
    private const val FLUTTER_METHOD_KEY = "flutter.azkari_prayer_calc_method_v1"
    private const val FLUTTER_LOCATION_KEY = "flutter.azkari_user_location_v1"
    private const val FLUTTER_KEEP_ALIVE_KEY = "flutter.azkari_adhan_keep_alive_mode_v1"

    const val EXTRA_PRAYER_NAME = "extra_prayer_name"
    const val EXTRA_PRAYER_HOUR = "extra_prayer_hour"
    const val EXTRA_PRAYER_MINUTE = "extra_prayer_minute"
    const val EXTRA_IS_NEXT_DAY = "extra_is_next_day"
    const val EXTRA_IS_PRE_ADHAN = "extra_is_pre_adhan"

    private const val ACTION_PREFIX =
        "com.example.muslim_adhkar.ACTION_TRIGGER_ADHAN_"
    const val PRE_ADHAN_ACTION_PREFIX =
        "com.example.muslim_adhkar.ACTION_PRE_ADHAN_5MIN_"
    private const val PRE_ADHAN_LEAD_MS = 5 * 60_000L
    private const val PRE_ADHAN_REQUEST_BASE = 7600

    private const val NON_OEM_DAYS_AHEAD = 30
    private const val AGGRESSIVE_OEM_DAYS_AHEAD = 5
    private const val HUAWEI_HONOR_DAYS_AHEAD = 2
    private const val AGGRESSIVE_PRE_ADHAN_DAYS_AHEAD = 2
    private const val SLOT_MOD = 31

    val FIVE_PRAYERS = listOf(
        "الفجر",
        "الظهر",
        "العصر",
        "المغرب",
        "العشاء"
    )

    private fun mainDaysAhead(): Int {
        return when {
            OemPowerHelper.isHuaweiOrHonor() -> HUAWEI_HONOR_DAYS_AHEAD
            OemPowerHelper.isAggressiveOem() -> AGGRESSIVE_OEM_DAYS_AHEAD
            else -> NON_OEM_DAYS_AHEAD
        }
    }

    private fun preAdhanDaysAhead(): Int {
        return if (OemPowerHelper.isAggressiveOem()) {
            AGGRESSIVE_PRE_ADHAN_DAYS_AHEAD
        } else {
            NON_OEM_DAYS_AHEAD
        }
    }

    private fun prayerIndex(name: String): Int {
        val idx = FIVE_PRAYERS.indexOf(name)
        return if (idx >= 0) idx else 99
    }

    private fun isValidPrayer(prayer: PrayerAlarmEntry): Boolean {
        return prayer.name in FIVE_PRAYERS &&
            prayer.hour in 0..23 &&
            prayer.minute in 0..59
    }

    private fun slotForCalendar(date: Calendar): Int {
        val localMillis = date.timeInMillis + date.timeZone.getOffset(date.timeInMillis)
        val epochDay = (localMillis / 86_400_000L).toInt()
        return ((epochDay % SLOT_MOD) + SLOT_MOD) % SLOT_MOD
    }

    private fun isManualModeEnabled(context: Context): Boolean {
        return try {
            context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
                .getBoolean(FLUTTER_MANUAL_MODE_KEY, false)
        } catch (_: Exception) {
            false
        }
    }

    fun isKeepAliveEnabled(context: Context): Boolean {
        return try {
            val flutterPrefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            if (flutterPrefs.contains(FLUTTER_KEEP_ALIVE_KEY)) {
                flutterPrefs.getBoolean(FLUTTER_KEEP_ALIVE_KEY, OemPowerHelper.isAggressiveOem())
            } else {
                OemPowerHelper.isAggressiveOem()
            }
        } catch (_: Exception) {
            OemPowerHelper.isAggressiveOem()
        }
    }

    fun setKeepAliveEnabled(context: Context, enabled: Boolean) {
        try {
            context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(FLUTTER_KEEP_ALIVE_KEY, enabled)
                .apply()
        } catch (_: Exception) {
        }
        AdhanKeepAliveService.syncState(context)
    }

    fun isMasterEnabled(context: Context): Boolean {
        val flutterPrefs = context.getSharedPreferences(
            FLUTTER_PREFS,
            Context.MODE_PRIVATE
        )
        if (flutterPrefs.contains(FLUTTER_MASTER_KEY)) {
            return flutterPrefs.getBoolean(FLUTTER_MASTER_KEY, true)
        }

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

        context.getSharedPreferences(
            FLUTTER_PREFS,
            Context.MODE_PRIVATE
        ).edit()
            .putBoolean(FLUTTER_MASTER_KEY, enabled)
            .apply()

        if (!enabled) {
            cancelAll(context)
        } else {
            rescheduleSaved(context)
        }
    }

    fun getDisabledPrayers(context: Context): Set<String> {
        val flutterPrefs = context.getSharedPreferences(
            FLUTTER_PREFS,
            Context.MODE_PRIVATE
        )
        if (flutterPrefs.contains(FLUTTER_DISABLED_KEY)) {
            val rawFlutter = flutterPrefs.getString(FLUTTER_DISABLED_KEY, "[]") ?: "[]"
            try {
                val arr = JSONArray(rawFlutter)
                val set = mutableSetOf<String>()
                for (i in 0 until arr.length()) {
                    val item = arr.optString(i).trim()
                    if (item.isNotEmpty()) set.add(item)
                }
                return set
            } catch (_: Exception) {
            }
        }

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
            rescheduleSaved(context)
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
        val jsonArray = JSONArray()

        for (prayer in prayers) {
            if (!isValidPrayer(prayer)) continue

            val obj = JSONObject()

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
            .commit()
    }

    private fun parseHhMm(raw: String?): Pair<Int, Int>? {
        if (raw.isNullOrBlank()) return null
        val match = Regex("(\\d{1,2})\\s*:\\s*(\\d{2})").find(raw) ?: return null
        val h = match.groupValues[1].toIntOrNull() ?: return null
        val m = match.groupValues[2].toIntOrNull() ?: return null
        if (h !in 0..23 || m !in 0..59) return null
        return Pair(h, m)
    }

    private fun parseFiveFromJsonObject(obj: JSONObject?): List<PrayerAlarmEntry>? {
        if (obj == null) return null
        val entries = mutableListOf<PrayerAlarmEntry>()
        for (name in FIVE_PRAYERS) {
            val hm = parseHhMm(obj.optString(name, "")) ?: return null
            entries.add(PrayerAlarmEntry(name, hm.first, hm.second))
        }
        return entries
    }

    private fun resolveMethodAngles(methodIdRaw: String?, lat: Double, lng: Double): Triple<Double, Double, Int> {
        val methodId = when {
            !methodIdRaw.isNullOrBlank() && methodIdRaw != "auto" -> methodIdRaw
            lat in 22.0..26.5 && lng in 51.0..56.5 -> "dubai"
            lat in 28.5..30.2 && lng in 46.5..48.7 -> "kuwait"
            lat in 24.4..26.3 && lng in 50.7..51.7 -> "qatar"
            (lat in 12.0..19.0 && lng in 42.5..54.0) ||
                (lat in 16.6..26.4 && lng in 52.0..60.0) ||
                (lat in 29.2..37.5 && lng in 34.2..48.6) ||
                (lat in 8.0..32.0 && lng in 10.0..37.0) -> "egypt"
            lat in 16.5..32.2 && lng in 34.5..55.7 -> "makkah"
            lat in 35.8..42.5 && lng in 25.5..45.0 -> "turkey"
            lat in 5.0..37.5 && lng in 60.5..97.5 -> "karachi"
            lng < -30.0 -> "isna"
            else -> "mwl"
        }
        return when (methodId) {
            "makkah" -> Triple(18.5, 0.0, 90)
            "qatar" -> Triple(18.0, 0.0, 90)
            "egypt" -> Triple(19.5, 17.5, 0)
            "dubai" -> Triple(18.2, 18.2, 0)
            "kuwait" -> Triple(18.0, 17.5, 0)
            "karachi" -> Triple(18.0, 18.0, 0)
            "isna" -> Triple(15.0, 15.0, 0)
            "turkey" -> Triple(18.0, 17.0, 0)
            else -> Triple(18.0, 17.0, 0)
        }
    }

    private fun computeOfflineForDate(
        lat: Double,
        lng: Double,
        tzHours: Double,
        methodIdRaw: String?,
        date: Calendar
    ): List<PrayerAlarmEntry> {
        val doy = date.get(Calendar.DAY_OF_YEAR)
        fun deg2rad(deg: Double) = deg * Math.PI / 180.0
        fun rad2deg(rad: Double) = rad * 180.0 / Math.PI

        val g = (2.0 * Math.PI / 365.0) * (doy - 1)
        val eqTime = 229.18 * (
            0.000075 +
                0.001868 * cos(g) -
                0.032077 * sin(g) -
                0.014615 * cos(2.0 * g) -
                0.040849 * sin(2.0 * g)
        )
        val decl = 0.006918 -
            0.399912 * cos(g) +
            0.070257 * sin(g) -
            0.006758 * cos(2.0 * g) +
            0.000907 * sin(2.0 * g) -
            0.002697 * cos(3.0 * g) +
            0.00148 * sin(3.0 * g)

        val solarNoonMin = 720.0 - 4.0 * lng - eqTime + (tzHours * 60.0)
        val latRad = deg2rad(lat)

        fun hourAngleMinutes(zenithDeg: Double): Double {
            val denom = cos(latRad) * cos(decl)
            if (abs(denom) < 1e-9) return 0.0
            val cosH = ((cos(deg2rad(zenithDeg)) - sin(latRad) * sin(decl)) / denom)
                .coerceIn(-1.0, 1.0)
            return rad2deg(acos(cosH)) * 4.0
        }

        val (fajrDeg, ishaDeg, ishaFixedMins) = resolveMethodAngles(methodIdRaw, lat, lng)
        val fajrMin = (solarNoonMin - hourAngleMinutes(90.0 + fajrDeg)).roundToInt()
        val dhuhrMin = solarNoonMin.roundToInt()

        val tanAsr = 1.0 / (1.0 + tan(abs(latRad - decl)))
        val asrAltRad = atan(tanAsr)
        val cosAsrH = ((sin(asrAltRad) - sin(latRad) * sin(decl)) / (cos(latRad) * cos(decl)))
            .coerceIn(-1.0, 1.0)
        val asrMin = (solarNoonMin + rad2deg(acos(cosAsrH)) * 4.0).roundToInt()

        val maghribMin = (solarNoonMin + hourAngleMinutes(90.833)).roundToInt()
        val ishaMin = if (ishaFixedMins > 0) {
            maghribMin + ishaFixedMins
        } else {
            (solarNoonMin + hourAngleMinutes(90.0 + ishaDeg)).roundToInt()
        }

        fun toEntry(name: String, mins: Int): PrayerAlarmEntry {
            val norm = ((mins % 1440) + 1440) % 1440
            return PrayerAlarmEntry(name, norm / 60, norm % 60)
        }

        return listOf(
            toEntry("الفجر", fajrMin),
            toEntry("الظهر", dhuhrMin),
            toEntry("العصر", asrMin),
            toEntry("المغرب", maghribMin),
            toEntry("العشاء", ishaMin)
        )
    }

    fun loadPrayersForDate(context: Context, date: Calendar = Calendar.getInstance()): List<PrayerAlarmEntry> {
        try {
            val flutterPrefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            val manualMode = flutterPrefs.getBoolean(FLUTTER_MANUAL_MODE_KEY, false)

            if (!manualMode) {
                val cacheRaw = flutterPrefs.getString(FLUTTER_ONLINE_CACHE_KEY, null)
                if (!cacheRaw.isNullOrBlank()) {
                    try {
                        val root = JSONObject(cacheRaw)
                        val daysObj = root.optJSONObject("days")
                        val dateKey = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(date.time)
                        val dayObj = daysObj?.optJSONObject(dateKey)
                        val fromCache = parseFiveFromJsonObject(dayObj)
                        if (fromCache != null && fromCache.size == FIVE_PRAYERS.size) {
                            return fromCache
                        }
                    } catch (_: Exception) {
                    }
                }

                val locRaw = flutterPrefs.getString(FLUTTER_LOCATION_KEY, null)
                if (!locRaw.isNullOrBlank()) {
                    try {
                        val loc = JSONObject(locRaw)
                        if (loc.has("lat") && loc.has("lng")) {
                            val lat = loc.getDouble("lat")
                            val lng = loc.getDouble("lng")
                            val tzHours = if (loc.has("tz") && !loc.isNull("tz")) {
                                loc.getDouble("tz")
                            } else {
                                TimeZone.getDefault().getOffset(date.timeInMillis) / 3_600_000.0
                            }
                            val methodId = flutterPrefs.getString(FLUTTER_METHOD_KEY, "auto")
                            return computeOfflineForDate(lat, lng, tzHours, methodId, date)
                        }
                    } catch (_: Exception) {
                    }
                }
            }

            val flutterSavedRaw = flutterPrefs.getString(FLUTTER_MANUAL_PRAYERS_KEY, null)
            if (!flutterSavedRaw.isNullOrBlank()) {
                try {
                    val parsed = parseFiveFromJsonObject(JSONObject(flutterSavedRaw))
                    if (parsed != null && parsed.size == FIVE_PRAYERS.size) {
                        return parsed
                    }
                } catch (_: Exception) {
                }
            }
        } catch (_: Exception) {
        }

        return loadNativeSavedPrayers(context)
    }

    private fun loadNativeSavedPrayers(context: Context): List<PrayerAlarmEntry> {
        val prefs = context.getSharedPreferences(
            PREFS_NAME,
            Context.MODE_PRIVATE
        )

        val raw = prefs.getString(
            PRAYERS_JSON_KEY,
            null
        ) ?: return emptyList()

        return try {
            val arr = JSONArray(raw)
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

    fun loadPrayers(context: Context): List<PrayerAlarmEntry> {
        return loadPrayersForDate(context, Calendar.getInstance())
    }

    private fun buildScheduleSignature(
        dayKey: String,
        validFive: List<PrayerAlarmEntry>,
        masterEnabled: Boolean,
        manualMode: Boolean,
        disabledPrayers: Set<String>,
        methodId: String,
        locRaw: String
    ): String {
        val timesPart = validFive.joinToString(",") { "${it.name}=${it.hour}:${it.minute}" }
        val disabledPart = disabledPrayers.sorted().joinToString(",")
        return "$dayKey|$masterEnabled|$manualMode|$methodId|$disabledPart|$timesPart|${locRaw.hashCode()}"
    }

    fun scheduleAllAsync(
        context: Context,
        prayers: List<PrayerAlarmEntry>,
        force: Boolean = false
    ) {
        val appContext = context.applicationContext
        schedulerExecutor.execute {
            try {
                scheduleAll(appContext, prayers, force = force)
            } catch (e: Exception) {
                Log.e(TAG, "Background scheduleAll failed", e)
            }
        }
    }

    fun rescheduleSavedAsync(
        context: Context,
        force: Boolean = false
    ) {
        val appContext = context.applicationContext
        schedulerExecutor.execute {
            try {
                rescheduleSaved(appContext, force = force)
            } catch (e: Exception) {
                Log.e(TAG, "Background rescheduleSaved failed", e)
            }
        }
    }

    fun cancelAllAsync(context: Context) {
        val appContext = context.applicationContext
        schedulerExecutor.execute {
            try {
                cancelAll(appContext)
            } catch (e: Exception) {
                Log.e(TAG, "Background cancelAll failed", e)
            }
        }
    }

    @Synchronized
    fun scheduleAll(
        context: Context,
        prayers: List<PrayerAlarmEntry>,
        force: Boolean = false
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

        val flutterPrefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        val nativePrefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val now = Calendar.getInstance()
        val dateFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        val todayKey = dateFmt.format(now.time)

        val masterEnabled = isMasterEnabled(context)
        val manualMode = flutterPrefs.getBoolean(FLUTTER_MANUAL_MODE_KEY, false)
        val disabledPrayers = getDisabledPrayers(context)
        val methodId = flutterPrefs.getString(FLUTTER_METHOD_KEY, "auto") ?: "auto"
        val locRaw = flutterPrefs.getString(FLUTTER_LOCATION_KEY, "") ?: ""

        val signature = buildScheduleSignature(
            dayKey = todayKey,
            validFive = validFive,
            masterEnabled = masterEnabled,
            manualMode = manualMode,
            disabledPrayers = disabledPrayers,
            methodId = methodId,
            locRaw = locRaw
        )

        val nowMs = System.currentTimeMillis()
        if (!force && lastScheduleSigMem == signature && (nowMs - lastScheduleAtMs) in 0L until RAPID_DUP_WINDOW_MS) {
            AdhanKeepAliveService.syncState(context)
            Log.d(TAG, "Skipping rapid duplicate scheduleAll")
            return
        }

        savePrayers(
            context,
            validFive
        )

        if (!masterEnabled) {
            cancelAll(context)
            lastScheduleSigMem = signature
            lastScheduleAtMs = nowMs
            nativePrefs.edit().putString(LAST_SCHEDULE_SIG_KEY, signature).apply()
            Log.i(
                TAG,
                "Adhan disabled; alarms cancelled"
            )
            return
        }

        for (disabledName in disabledPrayers) {
            if (disabledName in FIVE_PRAYERS) {
                cancelPrayer(context, disabledName)
            }
        }

        val cachedDaysObj: JSONObject? = if (!manualMode) {
            val cacheRaw = flutterPrefs.getString(FLUTTER_ONLINE_CACHE_KEY, null)
            if (!cacheRaw.isNullOrBlank()) {
                try {
                    JSONObject(cacheRaw).optJSONObject("days")
                } catch (_: Exception) {
                    null
                }
            } else null
        } else null

        val parsedLoc: Triple<Double, Double, Double?>? = if (!manualMode && locRaw.isNotBlank()) {
            try {
                val loc = JSONObject(locRaw)
                if (loc.has("lat") && loc.has("lng")) {
                    val tzOpt = if (loc.has("tz") && !loc.isNull("tz")) loc.getDouble("tz") else null
                    Triple(loc.getDouble("lat"), loc.getDouble("lng"), tzOpt)
                } else null
            } catch (_: Exception) {
                null
            }
        } else null

        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return

        val showIntentsByPrayer = Array<PendingIntent?>(FIVE_PRAYERS.size) { idx ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                context.packageManager.getLaunchIntentForPackage(context.packageName)?.let { launch ->
                    launch.addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP
                    )
                    PendingIntent.getActivity(
                        context,
                        7200 + idx,
                        launch,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                }
            } else null
        }

        val daysWindow = mainDaysAhead()
        val preAdhanWindow = preAdhanDaysAhead()
        val scheduledDaySlots = mutableSetOf<Int>()
        val preAdhanDaySlots = mutableSetOf<Int>()

        for (dayOffset in 0 until daysWindow) {
            val targetDate = (now.clone() as Calendar).apply {
                add(Calendar.DAY_OF_YEAR, dayOffset)
            }
            val slot = slotForCalendar(targetDate)
            scheduledDaySlots.add(slot)
            val includePreAdhan = dayOffset < preAdhanWindow
            if (includePreAdhan) {
                preAdhanDaySlots.add(slot)
            }

            val dayPrayers = when {
                dayOffset == 0 -> validFive
                manualMode -> validFive
                else -> {
                    val dateKey = dateFmt.format(targetDate.time)
                    val fromCache = parseFiveFromJsonObject(cachedDaysObj?.optJSONObject(dateKey))
                    if (fromCache != null && fromCache.size == FIVE_PRAYERS.size) {
                        fromCache
                    } else if (parsedLoc != null) {
                        val tzHours = parsedLoc.third
                            ?: (TimeZone.getDefault().getOffset(targetDate.timeInMillis) / 3_600_000.0)
                        computeOfflineForDate(
                            parsedLoc.first,
                            parsedLoc.second,
                            tzHours,
                            methodId,
                            targetDate
                        )
                    } else {
                        validFive
                    }
                }
            }

            for (prayer in dayPrayers) {
                if (prayer.name in disabledPrayers) continue
                val pIdx = prayerIndex(prayer.name)
                val showIntent = if (pIdx in showIntentsByPrayer.indices) showIntentsByPrayer[pIdx] else null
                schedulePrayerForDateFast(
                    context = context,
                    alarmManager = alarmManager,
                    cachedShowIntent = showIntent,
                    prayer = prayer,
                    date = targetDate,
                    now = now,
                    schedulePreAdhan = includePreAdhan
                )
            }
        }

        for (unusedSlot in 0 until SLOT_MOD) {
            if (unusedSlot !in scheduledDaySlots) {
                for (index in FIVE_PRAYERS.indices) {
                    val pi = buildCancellationPendingIntent(
                        context,
                        actionName = "${ACTION_PREFIX}${unusedSlot}_$index",
                        requestCode = 7100 + (unusedSlot * 10) + index
                    )
                    if (pi != null) {
                        try {
                            alarmManager.cancel(pi)
                            pi.cancel()
                        } catch (_: Exception) {
                        }
                    }
                }
            }
            if (unusedSlot !in preAdhanDaySlots) {
                for (index in FIVE_PRAYERS.indices) {
                    val prePi = buildCancellationPendingIntent(
                        context,
                        actionName = "${PRE_ADHAN_ACTION_PREFIX}${unusedSlot}_$index",
                        requestCode = PRE_ADHAN_REQUEST_BASE + (unusedSlot * 10) + index
                    )
                    if (prePi != null) {
                        try {
                            alarmManager.cancel(prePi)
                            prePi.cancel()
                        } catch (_: Exception) {
                        }
                    }
                }
            }
        }

        lastScheduleSigMem = signature
        lastScheduleAtMs = nowMs
        nativePrefs.edit().putString(LAST_SCHEDULE_SIG_KEY, signature).apply()
        AdhanKeepAliveService.syncState(context)

        Log.i(
            TAG,
            "All prayer alarms scheduled for $daysWindow days (preAdhan=$preAdhanWindow, force=$force, manual=$manualMode)"
        )
    }

    @Synchronized
    fun rescheduleSaved(context: Context, force: Boolean = false) {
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
            saved,
            force = force
        )
    }

    private fun schedulePrayerForDateFast(
        context: Context,
        alarmManager: AlarmManager,
        cachedShowIntent: PendingIntent?,
        prayer: PrayerAlarmEntry,
        date: Calendar,
        now: Calendar,
        schedulePreAdhan: Boolean = true
    ) {
        if (!isValidPrayer(prayer)) return

        val target = (date.clone() as Calendar).apply {
            set(Calendar.HOUR_OF_DAY, prayer.hour)
            set(Calendar.MINUTE, prayer.minute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }

        val isToday = target.get(Calendar.YEAR) == now.get(Calendar.YEAR) &&
            target.get(Calendar.DAY_OF_YEAR) == now.get(Calendar.DAY_OF_YEAR)
        val formattedTime = String.format(Locale.US, "%02d:%02d", prayer.hour, prayer.minute)
        if (isToday && AdhanPlaybackService.isSlotRecentlyTriggered(context, prayer.name, formattedTime)) {
            return
        }

        if (target.timeInMillis <= now.timeInMillis + 500L) {
            return
        }

        val slot = slotForCalendar(target)
        setAlarmForSlotFast(
            context = context,
            alarmManager = alarmManager,
            cachedShowIntent = cachedShowIntent,
            prayer = prayer,
            slot = slot,
            triggerAtMillis = target.timeInMillis
        )
        if (schedulePreAdhan) {
            schedulePreAdhan5MinFast(
                context = context,
                alarmManager = alarmManager,
                prayer = prayer,
                slot = slot,
                adhanTriggerAtMillis = target.timeInMillis,
                nowMillis = now.timeInMillis
            )
        }
    }

    private fun setAlarmForSlotFast(
        context: Context,
        alarmManager: AlarmManager,
        cachedShowIntent: PendingIntent?,
        prayer: PrayerAlarmEntry,
        slot: Int,
        triggerAtMillis: Long
    ) {
        val pendingIntent = buildPendingIntent(
            context,
            prayer,
            slot
        )

        try {
            val canExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                alarmManager.canScheduleExactAlarms()

            if (canExact && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                alarmManager.setAlarmClock(
                    AlarmManager.AlarmClockInfo(triggerAtMillis, cachedShowIntent),
                    pendingIntent
                )
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                try {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent
                    )
                } catch (_: SecurityException) {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent
                    )
                }
            } else {
                alarmManager.set(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pendingIntent
                )
            }
        } catch (e: SecurityException) {
            try {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pendingIntent
                )
            } catch (inner: Exception) {
                Log.e(TAG, "Fallback alarm failed for ${prayer.name}", inner)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to schedule ${prayer.name}", e)
        }
    }

    private fun schedulePrayerForDate(
        context: Context,
        prayer: PrayerAlarmEntry,
        date: Calendar,
        now: Calendar = Calendar.getInstance(),
        schedulePreAdhan: Boolean = true
    ) {
        if (!isValidPrayer(prayer)) return
        if (!isMasterEnabled(context) || !isPrayerEnabled(context, prayer.name)) return

        val target = (date.clone() as Calendar).apply {
            set(Calendar.HOUR_OF_DAY, prayer.hour)
            set(Calendar.MINUTE, prayer.minute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }

        val isToday = target.get(Calendar.YEAR) == now.get(Calendar.YEAR) &&
            target.get(Calendar.DAY_OF_YEAR) == now.get(Calendar.DAY_OF_YEAR)
        val formattedTime = String.format(Locale.US, "%02d:%02d", prayer.hour, prayer.minute)
        if (isToday && AdhanPlaybackService.isSlotRecentlyTriggered(context, prayer.name, formattedTime)) {
            return
        }

        if (target.timeInMillis <= now.timeInMillis + 500L) {
            return
        }

        val slot = slotForCalendar(target)
        setAlarmForSlot(
            context,
            prayer,
            slot,
            target.timeInMillis
        )
        if (schedulePreAdhan) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            if (alarmManager != null) {
                schedulePreAdhan5MinFast(
                    context = context,
                    alarmManager = alarmManager,
                    prayer = prayer,
                    slot = slot,
                    adhanTriggerAtMillis = target.timeInMillis,
                    nowMillis = now.timeInMillis
                )
            }
        }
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

        if (!isMasterEnabled(context) || !isPrayerEnabled(context, prayer.name)) {
            cancelPrayer(context, prayer.name)
            return
        }

        val now = Calendar.getInstance()
        val targetDate = Calendar.getInstance()
        if (isNextDay) {
            targetDate.add(Calendar.DAY_OF_YEAR, 1)
        } else {
            val check = (targetDate.clone() as Calendar).apply {
                set(Calendar.HOUR_OF_DAY, prayer.hour)
                set(Calendar.MINUTE, prayer.minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            if (check.timeInMillis <= now.timeInMillis + 1500L) {
                targetDate.add(Calendar.DAY_OF_YEAR, 1)
            }
        }

        schedulePrayerForDate(context, prayer, targetDate, now, schedulePreAdhan = true)
    }

    @Synchronized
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

        val now = Calendar.getInstance()
        val manualMode = isManualModeEnabled(context)
        val daysWindow = mainDaysAhead()
        val preAdhanWindow = preAdhanDaysAhead()

        val offsets = listOf(1, daysWindow).distinct()
        for (offset in offsets) {
            val targetDate = Calendar.getInstance().apply {
                add(Calendar.DAY_OF_YEAR, offset)
            }
            val resolvedEntry = if (manualMode) {
                PrayerAlarmEntry(prayerName, hour, minute)
            } else {
                loadPrayersForDate(context, targetDate)
                    .firstOrNull { it.name == prayerName }
                    ?: PrayerAlarmEntry(prayerName, hour, minute)
            }
            schedulePrayerForDate(
                context = context,
                prayer = resolvedEntry,
                date = targetDate,
                now = now,
                schedulePreAdhan = (offset < preAdhanWindow)
            )
        }

        Log.d(
            TAG,
            "Rolling $daysWindow-day window updated for $prayerName"
        )
    }

    private fun setAlarmForSlot(
        context: Context,
        prayer: PrayerAlarmEntry,
        slot: Int,
        triggerAtMillis: Long
    ) {
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE)
                as? AlarmManager ?: return

        val pendingIntent = buildPendingIntent(
            context,
            prayer,
            slot
        )

        alarmManager.cancel(pendingIntent)

        try {
            val canExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                alarmManager.canScheduleExactAlarms()

            if (canExact && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                val index = prayerIndex(prayer.name)
                val showIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
                    it.addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP
                    )
                    PendingIntent.getActivity(
                        context,
                        7200 + index,
                        it,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                }
                alarmManager.setAlarmClock(
                    AlarmManager.AlarmClockInfo(triggerAtMillis, showIntent),
                    pendingIntent
                )
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                try {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent
                    )
                } catch (_: SecurityException) {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent
                    )
                }
            } else {
                alarmManager.set(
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
                "Scheduled ${prayer.name} slot=$slot at $formattedTime -> $triggerAtMillis"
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

        val index = prayerIndex(prayerName)

        for (slot in 0 until SLOT_MOD) {
            val pi = buildCancellationPendingIntent(
                context,
                actionName = "${ACTION_PREFIX}${slot}_$index",
                requestCode = 7100 + (slot * 10) + index
            )
            if (pi != null) {
                try {
                    alarmManager.cancel(pi)
                    pi.cancel()
                } catch (_: Exception) {
                }
            }
            val prePi = buildCancellationPendingIntent(
                context,
                actionName = "${PRE_ADHAN_ACTION_PREFIX}${slot}_$index",
                requestCode = PRE_ADHAN_REQUEST_BASE + (slot * 10) + index
            )
            if (prePi != null) {
                try {
                    alarmManager.cancel(prePi)
                    prePi.cancel()
                } catch (_: Exception) {
                }
            }
        }

        val legacyPi = buildCancellationPendingIntent(
            context,
            actionName = ACTION_PREFIX + index,
            requestCode = 7100 + index
        )
        if (legacyPi != null) {
            try {
                alarmManager.cancel(legacyPi)
                legacyPi.cancel()
            } catch (_: Exception) {
            }
        }
    }

    private fun schedulePreAdhan5MinFast(
        context: Context,
        alarmManager: AlarmManager,
        prayer: PrayerAlarmEntry,
        slot: Int,
        adhanTriggerAtMillis: Long,
        nowMillis: Long
    ) {
        val preTriggerAtMillis = adhanTriggerAtMillis - PRE_ADHAN_LEAD_MS
        val index = prayerIndex(prayer.name)
        val requestCode = PRE_ADHAN_REQUEST_BASE + (slot * 10) + index
        val actionName = "${PRE_ADHAN_ACTION_PREFIX}${slot}_$index"

        if (preTriggerAtMillis <= nowMillis + 1_000L) {
            val existing = buildCancellationPendingIntent(context, actionName, requestCode)
            if (existing != null) {
                try {
                    alarmManager.cancel(existing)
                    existing.cancel()
                } catch (_: Exception) {
                }
            }
            return
        }

        val intent = Intent(context, AdhanAlarmReceiver::class.java).apply {
            action = actionName
            addFlags(Intent.FLAG_RECEIVER_FOREGROUND or Intent.FLAG_INCLUDE_STOPPED_PACKAGES)
            putExtra(EXTRA_PRAYER_NAME, prayer.name)
            putExtra(EXTRA_PRAYER_HOUR, prayer.hour)
            putExtra(EXTRA_PRAYER_MINUTE, prayer.minute)
            putExtra(EXTRA_IS_PRE_ADHAN, true)
        }
        val pi = PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        try {
            val canExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                alarmManager.canScheduleExactAlarms()
            if (canExact && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    preTriggerAtMillis,
                    pi
                )
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    preTriggerAtMillis,
                    pi
                )
            } else {
                alarmManager.set(
                    AlarmManager.RTC_WAKEUP,
                    preTriggerAtMillis,
                    pi
                )
            }
        } catch (_: SecurityException) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        preTriggerAtMillis,
                        pi
                    )
                }
            } catch (_: Exception) {
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to schedule pre-adhan for ${prayer.name}", e)
        }
    }

    @Synchronized
    fun cancelAll(context: Context) {
        for (name in FIVE_PRAYERS) {
            cancelPrayer(
                context,
                name
            )
        }
        lastScheduleSigMem = null
        lastScheduleAtMs = 0L
        try {
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .remove(LAST_SCHEDULE_SIG_KEY)
                .apply()
        } catch (_: Exception) {
        }
        AdhanKeepAliveService.stop(context)

        Log.d(
            TAG,
            "All prayer alarms cancelled"
        )
    }

    private fun buildPendingIntent(
        context: Context,
        prayer: PrayerAlarmEntry,
        slot: Int
    ): PendingIntent {
        val index = prayerIndex(prayer.name)

        val intent = Intent(
            context,
            AdhanAlarmReceiver::class.java
        ).apply {
            action = "${ACTION_PREFIX}${slot}_$index"
            addFlags(Intent.FLAG_RECEIVER_FOREGROUND or Intent.FLAG_INCLUDE_STOPPED_PACKAGES)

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
            7100 + (slot * 10) + index,
            intent,
            flags
        )
    }

    private fun buildCancellationPendingIntent(
        context: Context,
        actionName: String,
        requestCode: Int
    ): PendingIntent? {
        val intent = Intent(
            context,
            AdhanAlarmReceiver::class.java
        ).apply {
            action = actionName
        }

        val flags =
            PendingIntent.FLAG_NO_CREATE or
                PendingIntent.FLAG_IMMUTABLE

        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            flags
        )
    }
}
