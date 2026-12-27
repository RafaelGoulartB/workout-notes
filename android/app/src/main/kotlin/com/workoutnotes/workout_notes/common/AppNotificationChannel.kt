package com.workoutnotes.workout_notes.common

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.NotificationManager.IMPORTANCE_DEFAULT
import android.app.NotificationManager.IMPORTANCE_HIGH
import android.app.NotificationManager.IMPORTANCE_LOW
import android.content.Context
import android.os.Build
import android.os.LocaleList
import androidx.annotation.StringRes
import androidx.core.app.NotificationCompat
import com.workoutnotes.workout_notes.R

/** Stable IDs preserve the channel settings chosen by the user. */
internal enum class AppNotificationChannel(
    private val id: String,
    @StringRes private val title: Int,
    @StringRes private val description: Int?,
    private val importance: Int,
    private val silent: Boolean = false,
    private val publicOnLockScreen: Boolean = false,
) {
    RUN_TRACKING(
        "run_tracking", R.string.run_tracking_channel_name, R.string.run_tracking_channel_description,
        IMPORTANCE_LOW, silent = true, publicOnLockScreen = true,
    ),
    RUN_RECOVERY("run_recovery", R.string.run_recovery_channel_name, null, IMPORTANCE_DEFAULT),
    SLEEP_MONITOR(
        "sleep_monitoring", R.string.sleep_monitor_channel_name, R.string.sleep_monitor_channel_description,
        IMPORTANCE_LOW, silent = true,
    ),
    SLEEP_ALARM(
        "sleep_alarm", R.string.sleep_alarm_channel_name, R.string.sleep_alarm_channel_description,
        IMPORTANCE_HIGH, silent = true, publicOnLockScreen = true,
    ),
    SLEEP_SNOOZE(
        "sleep_alarm_snooze", R.string.sleep_alarm_snooze_channel_name, R.string.sleep_alarm_snooze_channel_description,
        IMPORTANCE_LOW,
    ),
    ALARM(
        "traditional_alarm", R.string.traditional_alarm_channel_name, R.string.traditional_alarm_channel_description,
        IMPORTANCE_HIGH, silent = true, publicOnLockScreen = true,
    ),
    MISSED_ALARM(
        "traditional_alarm_missed", R.string.traditional_alarm_missed_channel_name,
        R.string.traditional_alarm_missed_channel_description, IMPORTANCE_DEFAULT,
    ),
    MEDICATION_REMINDER(
        "medication_reminder", R.string.medication_reminder_channel_name, R.string.medication_reminder_channel_description,
        IMPORTANCE_HIGH, publicOnLockScreen = true,
    ),
    MEDICATION_ALARM(
        "medication_alarm", R.string.medication_alarm_channel_name, R.string.medication_alarm_channel_description,
        IMPORTANCE_HIGH, silent = true, publicOnLockScreen = true,
    );

    @Volatile private var registeredLocales: LocaleList? = null

    fun builder(context: Context): NotificationCompat.Builder {
        // Both dose channels must be available in system settings from the first reminder.
        if (this == MEDICATION_REMINDER || this == MEDICATION_ALARM) {
            MEDICATION_REMINDER.ensure(context)
            MEDICATION_ALARM.ensure(context)
        } else {
            ensure(context)
        }
        return NotificationCompat.Builder(context, id)
    }

    private fun ensure(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val locales = context.resources.configuration.locales
        if (registeredLocales == locales) return
        val channel = NotificationChannel(id, context.getString(title), importance)
        if (description != null) channel.description = context.getString(description)
        if (publicOnLockScreen) channel.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        if (silent) {
            // Ringing services play their own alarm sound.
            channel.setSound(null, null)
            channel.enableVibration(false)
        }
        if (this == MEDICATION_REMINDER) channel.enableVibration(true)
        if (this == SLEEP_SNOOZE) channel.setShowBadge(false)
        context.getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        registeredLocales = locales
    }
}
