package com.kuhy.wake_alarm_sync

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import java.time.LocalTime
import java.time.format.DateTimeFormatter

/**
 * The ring's notification, which is also what puts the ring screen up: its
 * full-screen intent opens [AlarmActivity] over the lockscreen, or
 * [LockedRingActivity] before the first unlock after a restart, when Flutter
 * cannot run.
 */
object RingNotice {
    private const val CHANNEL_ID = NotifState.RING_CHANNEL_ID

    // Two ids: after the unlock a new notification replaces the locked one,
    // and a new one gets its full-screen intent. 43 is the session's.
    private const val UNLOCKED_ID = 42
    private const val LOCKED_ID = 44

    fun id(context: Context): Int = if (DirectBoot.unlocked(context)) UNLOCKED_ID else LOCKED_ID

    fun build(context: Context): Notification {
        createChannel(context)
        val locked = !DirectBoot.unlocked(context)
        val screen = PendingIntent.getActivity(
            context,
            if (locked) LOCKED_ID else 0,
            Intent(
                context,
                if (locked) LockedRingActivity::class.java else AlarmActivity::class.java,
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setCategory(Notification.CATEGORY_ALARM)
            .setContentTitle(LocalTime.now().format(DateTimeFormatter.ofPattern("HH:mm")))
            .setContentIntent(screen)
            .setOngoing(true)
        // Without this Android holds the notification, and with it the ring
        // screen, back for 10 seconds: only some service types are exempt.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        if (locked) builder.setContentText(UNLOCK_TEXT)
        if (AlarmActivity.visible) {
            // The ring screen is already in front: opening it again would
            // throw its progress away, and a banner would cover it.
            builder.setGroup(CHANNEL_ID).setGroupAlertBehavior(Notification.GROUP_ALERT_SUMMARY)
        } else {
            builder.setFullScreenIntent(screen, true)
        }
        return builder.build()
    }

    /** The only instruction on the ring before the first unlock. */
    const val UNLOCK_TEXT = "Tap to unlock and stop the alarm"

    private fun createChannel(context: Context) {
        // IMPORTANCE_HIGH is required for a full-screen intent to be honoured.
        val channel = NotificationChannel(
            CHANNEL_ID,
            APP_NAME,
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            // The service owns sound and vibration, so the channel must not add
            // its own — a channel sound would play on the notification stream
            // and be silenced by DND, unlike STREAM_ALARM.
            setSound(null, null)
            enableVibration(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
            .createNotificationChannel(channel)
    }
}
