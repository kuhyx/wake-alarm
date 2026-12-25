package com.kuhy.wake_alarm_sync

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.util.Log

/**
 * Brings back a ring that should be on and is not ([LateRing]).
 *
 * Always through an alarm of its own, never by starting the service straight
 * from a boot or update broadcast: an exact alarm is what lets Android start a
 * foreground service from the background. The decision is made again when that
 * alarm fires, so arming one too many does nothing.
 */
object RingResume {
    private const val TAG = "WakeAlarmResume"

    /** Not 1001 to 1007: a PendingIntent with a used code replaces that alarm. */
    private const val REQUEST_CODE = 1008

    /** [AlarmScheduler.EXTRA_REASON] value for this alarm. */
    const val REASON = "resume"

    private const val DELAY_MS = 5_000L
    private const val RETRY_MS = 30_000L

    /** Four missed signs of life of [AlarmService]. */
    private const val GUARD_MS = 60_000L

    /** Rings in a few seconds if a ring is missing now. Part of every arm path. */
    fun arm(context: Context) = armIn(context, DELAY_MS)

    /** Android refused the ring: try again shortly, for as long as [LateRing] says. */
    fun retry(context: Context) = armIn(context, RETRY_MS)

    private fun armIn(context: Context, delayMs: Long) {
        if (AlarmService.running) return
        val late = RingState.late(context) ?: return
        if (!ProductionInstall.allows(context, "resume arm")) return
        Log.i(TAG, "a ring is missing ($late): in ${delayMs / 1000} s")
        val at = System.currentTimeMillis() + delayMs
        manager(context).setAlarmClock(
            AlarmManager.AlarmClockInfo(at, AlarmScheduler.showIntent(context)),
            pendingIntent(context),
        )
    }

    /**
     * A dead man's switch, moved ahead with every sign of life: when the
     * process dies mid-ring, this alarm goes off and the ring comes back.
     */
    fun guard(context: Context) {
        try {
            manager(context).setExactAndAllowWhileIdle(
                AlarmManager.ELAPSED_REALTIME_WAKEUP,
                SystemClock.elapsedRealtime() + GUARD_MS,
                pendingIntent(context),
            )
        } catch (e: SecurityException) {
            // The ring itself must go on without its safety net.
            Log.w(TAG, "exact alarms refused; no guard", e)
        }
    }

    fun disarm(context: Context) = manager(context).cancel(pendingIntent(context))

    /** Rings now if a ring is missing: this alarm fired, or the app was opened. */
    fun ring(context: Context) {
        if (AlarmService.running) return
        when (RingState.late(context)) {
            null -> return
            LateRing.MISSED -> DailyRing.fire(context, "missed", LateRing.MISSED)
            LateRing.AGAIN, LateRing.RESTARTED -> {
                val back = RingState.back(context)
                Log.i(TAG, "the ring was cut off: again, back=$back")
                AlarmService.start(context, back)
                EventLog.append(
                    context,
                    "alarm_fired",
                    mapOf("reason" to REASON, "quiet" to (back != null)),
                )
            }
        }
    }

    private fun manager(context: Context) =
        context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

    private fun pendingIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context,
        REQUEST_CODE,
        Intent(context, AlarmReceiver::class.java)
            .putExtra(AlarmScheduler.EXTRA_REASON, REASON),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
}
