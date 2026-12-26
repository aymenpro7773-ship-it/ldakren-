package com.example.muslim_adhkar

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import android.util.Log

class AdhanBootReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "AdhanBootReceiver"
    }

    override fun onReceive(
        context: Context,
        intent: Intent
    ) {
        val action = intent.action ?: return

        when (action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_LOCKED_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_DATE_CHANGED,
            "android.intent.action.QUICKBOOT_POWERON",
            "com.htc.intent.action.QUICKBOOT_POWERON",
            "android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED" -> {

                val pendingResult = goAsync()

                Thread {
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
                            acquire(15000L)
                        }

                        try {
                            DhikrOverlayScheduler.restoreAll(context)
                        } catch (e: Exception) {
                            Log.e(
                                TAG,
                                "Failed to restore dhikr overlays",
                                e
                            )
                        }

                        try {
                            val prayers =
                                AdhanScheduler.loadPrayers(context)

                            if (prayers.size == AdhanScheduler.FIVE_PRAYERS.size) {
                                AdhanScheduler.scheduleAll(
                                    context,
                                    prayers,
                                    force = true
                                )

                                Log.d(
                                    TAG,
                                    "Prayer alarms restored successfully"
                                )
                            } else {
                                Log.w(
                                    TAG,
                                    "Saved prayer times incomplete: ${prayers.size}"
                                )
                            }

                            AdhanKeepAliveService.syncState(context)

                        } catch (e: Exception) {
                            Log.e(
                                TAG,
                                "Failed to restore prayer alarms",
                                e
                            )
                        }

                    } catch (e: Exception) {
                        Log.e(
                            TAG,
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

                        pendingResult.finish()
                    }

                }.start()
            }
        }
    }
}
