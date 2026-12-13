package com.example.muslim_adhkar

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import android.util.Log

class AdhanBootReceiver : BroadcastReceiver() {

    override fun onReceive(
        context: Context,
        intent: Intent
    ) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_DATE_CHANGED -> {
                val wakeLock = try {
                    val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
                    pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "muslim_adhkar:BootRestore").apply {
                        acquire(8_000L)
                    }
                } catch (_: Exception) {
                    null
                }
                try {
                    DhikrOverlayScheduler.restoreAll(context)
                    val prayers = AdhanScheduler.loadSavedPrayers(context)
                    if (prayers.size == 5) {
                        AdhanScheduler.scheduleAll(context, prayers)
                    }
                } catch (e: Exception) {
                    Log.e("AdhanBootReceiver", "Failed to restore prayer alarms", e)
                } finally {
                    try {
                        if (wakeLock?.isHeld == true) wakeLock.release()
                    } catch (_: Exception) {
                    }
                }
            }
        }
    }
}
