package com.blubberandbyte.waddlewars.platform

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import java.util.Calendar
import java.util.TimeZone

internal object StreakReminderScheduler {
    private const val PREFS_NAME = "waddle_streak_reminder"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_HOUR = "hour"
    private const val KEY_MINUTE = "minute"
    private const val KEY_TITLE = "title"
    private const val KEY_BODY = "body"
    private const val KEY_NEXT_TRIGGER_MS = "next_trigger_ms"
    private const val KEY_PERMISSION_REQUESTED = "permission_requested"

    const val CHANNEL_ID = "waddle_streak_reminders"
    const val NOTIFICATION_ID = 1206
    const val REQUEST_CODE_ALARM = 1206
    const val ACTION_FIRE_REMINDER = "com.blubberandbyte.waddlewars.platform.FIRE_STREAK_REMINDER"

    private const val DEFAULT_TITLE = "Waddle Wars Streak"
    private const val DEFAULT_BODY = "Jump into one quick run before midnight to keep your streak alive!"

    fun computeNextTriggerMillis(
        nowMillis: Long,
        hour: Int,
        minute: Int,
        skipToday: Boolean,
        timeZone: TimeZone = TimeZone.getDefault()
    ): Long {
        val safeHour = hour.coerceIn(0, 23)
        val safeMinute = minute.coerceIn(0, 59)
        val cal = Calendar.getInstance(timeZone).apply {
            timeInMillis = nowMillis
            set(Calendar.HOUR_OF_DAY, safeHour)
            set(Calendar.MINUTE, safeMinute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        if (skipToday || cal.timeInMillis <= nowMillis) {
            cal.add(Calendar.DAY_OF_YEAR, 1)
        }
        return cal.timeInMillis
    }

    fun markPermissionRequested(context: Context) {
        prefs(context).edit().putBoolean(KEY_PERMISSION_REQUESTED, true).apply()
    }

    fun permissionStatus(context: Context): String {
        val manager = context.getSystemService(NotificationManager::class.java)
        val appEnabled = manager?.areNotificationsEnabled() ?: true
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return if (appEnabled) "authorized" else "denied"
        }
        val granted = context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        if (granted) {
            return if (appEnabled) "authorized" else "denied"
        }
        return if (prefs(context).getBoolean(KEY_PERMISSION_REQUESTED, false)) "denied" else "not_determined"
    }

    fun canPostNotifications(context: Context): Boolean = permissionStatus(context) == "authorized"

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Daily Streak Reminders",
            NotificationManager.IMPORTANCE_DEFAULT
        ).apply {
            description = "Optional on-device daily reminder before midnight for your Waddle Wars play streak."
        }
        manager.createNotificationChannel(channel)
    }

    fun schedule(
        context: Context,
        hour: Int,
        minute: Int,
        skipToday: Boolean,
        title: String,
        body: String
    ): Boolean {
        val safeTitle = title.trim().ifEmpty { DEFAULT_TITLE }
        val safeBody = body.trim().ifEmpty { DEFAULT_BODY }
        val safeHour = hour.coerceIn(0, 23)
        val safeMinute = minute.coerceIn(0, 59)
        val now = System.currentTimeMillis()
        val triggerAt = computeNextTriggerMillis(now, safeHour, safeMinute, skipToday)

        prefs(context).edit()
            .putBoolean(KEY_ENABLED, true)
            .putInt(KEY_HOUR, safeHour)
            .putInt(KEY_MINUTE, safeMinute)
            .putString(KEY_TITLE, safeTitle)
            .putString(KEY_BODY, safeBody)
            .putLong(KEY_NEXT_TRIGGER_MS, triggerAt)
            .apply()

        if (!canPostNotifications(context)) {
            return false
        }
        ensureChannel(context)
        return armAlarm(context, triggerAt, safeTitle, safeBody)
    }

    fun rescheduleFromPrefs(context: Context, forceNextDay: Boolean = false): Boolean {
        val sp = prefs(context)
        if (!sp.getBoolean(KEY_ENABLED, false)) return false
        if (!canPostNotifications(context)) return false
        val safeHour = sp.getInt(KEY_HOUR, 20)
        val safeMinute = sp.getInt(KEY_MINUTE, 0)
        val safeTitle = sp.getString(KEY_TITLE, DEFAULT_TITLE) ?: DEFAULT_TITLE
        val safeBody = sp.getString(KEY_BODY, DEFAULT_BODY) ?: DEFAULT_BODY
        val now = System.currentTimeMillis()
        val savedTrigger = sp.getLong(KEY_NEXT_TRIGGER_MS, 0L)
        val triggerAt = if (!forceNextDay && savedTrigger > now + 60_000L) {
            savedTrigger
        } else {
            computeNextTriggerMillis(now, safeHour, safeMinute, skipToday = forceNextDay)
        }
        sp.edit().putLong(KEY_NEXT_TRIGGER_MS, triggerAt).apply()
        ensureChannel(context)
        return armAlarm(context, triggerAt, safeTitle, safeBody)
    }

    fun cancel(context: Context) {
        prefs(context).edit()
            .putBoolean(KEY_ENABLED, false)
            .remove(KEY_NEXT_TRIGGER_MS)
            .apply()
        val alarmManager = context.getSystemService(AlarmManager::class.java)
        alarmPendingIntent(context, PendingIntent.FLAG_NO_CREATE)?.let { pending ->
            alarmManager?.cancel(pending)
            pending.cancel()
        }
        context.getSystemService(NotificationManager::class.java)?.cancel(NOTIFICATION_ID)
    }

    fun onReminderAlarmFired(context: Context) {
        val sp = prefs(context)
        if (!sp.getBoolean(KEY_ENABLED, false) || !canPostNotifications(context)) return
        val title = sp.getString(KEY_TITLE, DEFAULT_TITLE) ?: DEFAULT_TITLE
        val body = sp.getString(KEY_BODY, DEFAULT_BODY) ?: DEFAULT_BODY
        ensureChannel(context)

        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val smallIcon = context.applicationInfo.icon.takeIf { it != 0 } ?: android.R.drawable.ic_dialog_info
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        builder
            .setSmallIcon(smallIcon)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
        context.packageManager.getLaunchIntentForPackage(context.packageName)?.let { launchIntent ->
            launchIntent.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            val launchPending = PendingIntent.getActivity(
                context,
                NOTIFICATION_ID,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            builder.setContentIntent(launchPending)
        }
        manager.notify(NOTIFICATION_ID, builder.build())
        rescheduleFromPrefs(context, forceNextDay = true)
    }

    private fun armAlarm(context: Context, triggerAtMillis: Long, title: String, body: String): Boolean {
        val alarmManager = context.getSystemService(AlarmManager::class.java) ?: return false
        val intent = Intent(context, StreakReminderReceiver::class.java).apply {
            action = ACTION_FIRE_REMINDER
            putExtra(KEY_TITLE, title)
            putExtra(KEY_BODY, body)
        }
        val pending = PendingIntent.getBroadcast(
            context,
            REQUEST_CODE_ALARM,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pending)
        return true
    }

    private fun alarmPendingIntent(context: Context, extraFlags: Int): PendingIntent? {
        val intent = Intent(context, StreakReminderReceiver::class.java).apply {
            action = ACTION_FIRE_REMINDER
        }
        return PendingIntent.getBroadcast(
            context,
            REQUEST_CODE_ALARM,
            intent,
            extraFlags or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
}
