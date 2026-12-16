package com.blubberandbyte.waddlewars.platform

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Delivers opted-in local streak reminders and re-arms them cleanly across device reboot. */
class StreakReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        when (action) {
            StreakReminderScheduler.ACTION_FIRE_REMINDER -> {
                StreakReminderScheduler.onReminderAlarmFired(context)
            }
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED -> {
                StreakReminderScheduler.rescheduleFromPrefs(context, forceNextDay = false)
            }
        }
    }
}
