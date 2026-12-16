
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
        val action = intent.action ?: return

        when (action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_DATE_CHANGED -> {

                var wakeLock: PowerManager.WakeLock? = null

                try {
                    val pm = context.getSystemService(
                        Context.POWER_SERVICE
                    ) as? PowerManager

                    wakeLock = pm?.newWakeLock(
                        PowerManager.PARTIAL_WAKE_LOCK,
                        "muslim_adhkar:BootRestore"
                    )?.apply {
                        setReferenceCounted(false)
                        acquire(8_000L)
                    }

                    try {
                        DhikrOverlayScheduler.restoreAll(context)
                    } catch (e: Exception) {
                        Log.e(
                            "AdhanBootReceiver",
                            "Failed to restore dhikr overlays",
                            e
                        )
                    }

                    try {
                        val prayers =
                            AdhanScheduler.loadSavedPrayers(context)

                        if (prayers.isNotEmpty()) {
                            AdhanScheduler.scheduleAll(
                                context,
                                prayers
                            )
                        }
                    } catch (e: Exception) {
                        Log.e(
                            "AdhanBootReceiver",
                            "Failed to restore prayer alarms",
                            e
                        )
                    }

                } catch (e: Exception) {
                    Log.e(
                        "AdhanBootReceiver",
                        "Failed to restore schedules",
                        e
                    )
                } finally {
                    try {
                        if (wakeLock?.isHeld == true) {
                            wakeLock.release()
                        }
                    } catch (_: Exception) {
                    }
                }
            }
        }
    }
}
