package com.kuhy.wake_alarm_sync

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent

/**
 * The morning session's re-ring: the one live deadline, armed as an absolute
 * instant and stored where a restart can restore it before the first unlock.
 */
object SessionReRing {
    /**
     * Distinct from the daily alarm's on purpose: a PendingIntent is keyed by
     * request code, so sharing one would silently replace tomorrow's wake
     * alarm with a one-shot twenty minutes from now.
     */
    private const val REQUEST_CODE = 1003

    /** [AlarmScheduler.EXTRA_REASON] value for a session deadline. */
    const val REASON = "rering"

    /**
     * Arms the re-ring for [atMillis].
     *
     * Same [AlarmManager.setAlarmClock] path as the daily alarm: it is the
     * one this repo has proved starts the foreground service with the screen
     * off. Replaces any earlier re-ring — the session has exactly one live
     * deadline at a time.
     */
    fun schedule(context: Context, atMillis: Long) {
        if (!ProductionInstall.allows(context, "re-ring arm")) return
        RingState.setReRingAt(context, atMillis)
        manager(context).setAlarmClock(
            AlarmManager.AlarmClockInfo(atMillis, AlarmScheduler.showIntent(context)),
            pendingIntent(context),
        )
        SessionWarn.arm(context, atMillis)
    }

    /**
     * Drops the pending re-ring. Reached only from the session's own finish
     * path (`finishSession`); there is no Dart-facing cancel for the alarm
     * itself.
     */
    fun clear(context: Context) {
        manager(context).cancel(pendingIntent(context))
        SessionWarn.clear(context)
        RingState.setReRingAt(context, null)
    }

    /**
     * Re-arms a stored re-ring after a reboot; false when none is still due.
     *
     * A past instant is dropped, never fired: a session whose deadline
     * passed while the phone was off is over, and a stale instant is not
     * confined to reboots -- Android re-delivered BOOT_COMPLETED to a
     * force-stopped app on its next launch (Pixel 6a, 2026-09-16), which
     * fired a nine-minute-old deadline into an evening with no session.
     */
    fun restore(context: Context): Boolean {
        val at = RingState.reRingAt(context) ?: return false
        if (at <= System.currentTimeMillis()) {
            RingState.setReRingAt(context, null)
            return false
        }
        schedule(context, at)
        return true
    }

    private fun manager(context: Context) =
        context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

    /** The extra is how the receiver tells this alarm from the daily one. */
    private fun pendingIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context,
        REQUEST_CODE,
        Intent(context, AlarmReceiver::class.java)
            .putExtra(AlarmScheduler.EXTRA_REASON, REASON),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
}
