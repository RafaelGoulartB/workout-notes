package com.workoutnotes.workout_notes.sleep

import android.app.Notification
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import com.workoutnotes.workout_notes.MainActivity
import com.workoutnotes.workout_notes.R
import com.workoutnotes.workout_notes.common.AppNotificationChannel
import com.workoutnotes.workout_notes.common.PendingIntentFlags

object SleepMonitorNotification {
    const val NOTIFICATION_ID = 1101
    const val ACTION_STOP = "com.workoutnotes.workout_notes.sleep.STOP"

    fun build(
        context: Context,
        startedAt: Long,
        monitorMode: String = "alarm_without_mission",
    ): Notification {
        val openIntent = PendingIntent.getActivity(
            context,
            1102,
            Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            },
            PendingIntentFlags.UPDATE_IMMUTABLE,
        )
        val builder = AppNotificationChannel.SLEEP_MONITOR.builder(context)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle(context.getString(R.string.sleep_monitor_title))
            .setContentText(context.getString(R.string.sleep_monitor_text))
            .setContentIntent(openIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(true)
            .setWhen(startedAt)
            .setUsesChronometer(true)
        if (monitorMode != "alarm_with_mission") {
            val stopIntent = PendingIntent.getBroadcast(
                context,
                1103,
                Intent(context, StopSleepMonitoringReceiver::class.java).apply {
                    action = ACTION_STOP
                },
                PendingIntentFlags.UPDATE_IMMUTABLE,
            )
            builder.addAction(
                android.R.drawable.ic_media_pause,
                context.getString(R.string.sleep_monitor_stop),
                stopIntent,
            )
        }
        return builder.build()
    }
}
