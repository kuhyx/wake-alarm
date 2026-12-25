package com.kuhy.wake_alarm_sync

import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import java.util.Calendar

/**
 * Arms and cancels the one exact alarm this app owns.
 *
 * Uses [AlarmManager.setAlarmClock] rather than setExactAndAllowWhileIdle: it is
 * the only API that is Doze-exempt *and* needs no SCHEDULE_EXACT_ALARM user
 * prompt (USE_EXACT_ALARM covers an alarm-clock app), and it is what grants the
 * receiver its brief foreground-service exemption when it fires with the screen
 * off. Everything else about the ring path depends on that exemption.
 */
object AlarmScheduler {

    /** Request code for the single alarm PendingIntent; reused so re-arming replaces. */
    private const val REQUEST_CODE = 1001

    /**
     * Intent extra naming why the receiver fired ([SessionReRing.REASON],
     * [RingResume.REASON]); absent on the daily alarm.
     */
    const val EXTRA_REASON = "reason"

    /** SharedPreferences file holding the armed time, so boot can re-arm it. */
    private const val PREFS = "wake_alarm_scheduler"
    private const val KEY_HOUR = "hour"
    private const val KEY_MINUTE = "minute"

    /** Sentinel for "no alarm stored", distinguishable from a valid 0. */
    private const val NONE = -1

    /**
     * Arms the alarm for the next occurrence of [hour]:[minute] in local time,
     * and persists it so [rearmFromStorage] can restore it after a reboot.
     */
    fun schedule(context: Context, hour: Int, minute: Int) {
        persist(context, hour, minute)
        if (!ProductionInstall.allows(context, "alarm arm")) return
        // The time, free days and dismiss, readable before the first unlock.
        RingState.mirror(context)
        val at = armDaily(context, LocalTime.of(hour, minute))
        // Every arm path (picker, boot, dismiss, free-day skip, watchdog)
        // ends here, so the stick's own check can never be left unarmed.
        StickAlarm.schedule(context, LocalTime.of(hour, minute))
        // Same funnel for the pre-alarm day-pool sync (PoolSyncAlarm.kt).
        PoolSyncAlarm.schedule(context, LocalTime.of(hour, minute))
        // And the 21:00 notifications check (NotifAlarm.kt).
        NotifAlarm.schedule(context)
        // At 07:00 or earlier the phone curfew moves to 22:00 (SevenSignal.kt).
        SevenSignal.maybeSend(
            context,
            LocalTime.of(hour, minute),
            Instant.ofEpochMilli(at).atZone(ZoneId.systemDefault()).toLocalDate(),
        )
        // Last: a ring that should be on right now and is not (RingResume.kt).
        RingResume.arm(context)
    }

    /** Arms the one daily alarm; returns its instant. */
    private fun armDaily(context: Context, time: LocalTime): Long {
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val at = nextOccurrence(time.hour, time.minute)
        // showIntent is what the system Clock surfaces; the fire intent is separate.
        manager.setAlarmClock(
            AlarmManager.AlarmClockInfo(at, showIntent(context)),
            firePendingIntent(context),
        )
        return at
    }

    /** Cancels the armed alarm and forgets the stored time. */
    fun cancel(context: Context) {
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        manager.cancel(firePendingIntent(context))
        StickAlarm.cancel(context)
        PoolSyncAlarm.cancel(context)
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .remove(KEY_HOUR).remove(KEY_MINUTE).apply()
        RingState.mirror(context)
    }

    /**
     * Re-arms from the persisted time, returning false when nothing was stored.
     *
     * Called after a boot, an update, a clock change, every ring and every
     * dismiss: an alarm clock that only armed on user edit would ring exactly
     * once.
     */
    fun rearmFromStorage(context: Context): Boolean {
        if (!DirectBoot.unlocked(context)) return rearmLocked(context)
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val hour = prefs.getInt(KEY_HOUR, NONE)
        val minute = prefs.getInt(KEY_MINUTE, NONE)
        if (hour == NONE || minute == NONE) return false
        schedule(context, hour, minute)
        return true
    }

    /** The stored daily time `A`, or null when none was ever armed. */
    fun storedAlarm(context: Context): LocalTime? {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val hour = prefs.getInt(KEY_HOUR, NONE)
        val minute = prefs.getInt(KEY_MINUTE, NONE)
        if (hour == NONE || minute == NONE) return null
        return LocalTime.of(hour, minute)
    }

    /**
     * The part of [schedule] that works between a restart and the first
     * unlock: only what rings, from [RingState]. The unlock brings the rest.
     */
    private fun rearmLocked(context: Context): Boolean {
        val alarm = RingState.load(context).alarm ?: return false
        if (!ProductionInstall.allows(context, "alarm arm")) return false
        armDaily(context, alarm)
        RingResume.arm(context)
        return true
    }

    /**
     * Whether the system will actually honour a full-screen intent.
     *
     * Requires BOTH the API 34 full-screen-intent grant AND notifications
     * being enabled at all: with notifications blocked the post is dropped
     * before the full-screen intent is ever considered, so the alarm rings
     * with no dismiss screen. Measured on the API 36 AVD, where a freshly
     * installed app sits at importance=NONE and the op logs a rejectTime.
     *
     * The caller must treat a false here as a hard failure rather than
     * logging and continuing — the sleeping user never sees a notification.
     */
    fun canUseFullScreenIntent(context: Context): Boolean {
        val notifications =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!notifications.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return true
        return notifications.canUseFullScreenIntent()
    }

    private fun persist(context: Context, hour: Int, minute: Int) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putInt(KEY_HOUR, hour).putInt(KEY_MINUTE, minute).apply()
    }

    /** Next local-time instant matching [hour]:[minute]; tomorrow if today has passed. */
    private fun nextOccurrence(hour: Int, minute: Int): Long {
        val now = Calendar.getInstance()
        val at = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, hour)
            set(Calendar.MINUTE, minute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        if (!at.after(now)) at.add(Calendar.DAY_OF_YEAR, 1)
        return at.timeInMillis
    }

    /** FLAG_IMMUTABLE is mandatory from API 31; without it this throws at arm time. */
    private fun firePendingIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context,
        REQUEST_CODE,
        Intent(context, AlarmReceiver::class.java),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    /** Tapping the clock's alarm chip opens the app rather than the ring screen. */
    fun showIntent(context: Context): PendingIntent = PendingIntent.getActivity(
        context,
        REQUEST_CODE + 1,
        Intent(context, MainActivity::class.java),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
}
