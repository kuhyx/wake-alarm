package com.kuhy.wake_alarm_sync

import android.content.Context
import android.content.Intent
import android.util.Log
import java.time.LocalDate
import java.time.LocalTime

/**
 * Tells `focus-owner` (`~/src/phone-focus-mode`) that the alarm rings at
 * 07:00 or earlier, so its night curfew starts at 22:00 instead of 22:30 from
 * the ring day on (kuhy, 2026-12-13). The PC side of the same switch is
 * `wake_alarm/_seven_latch.py`.
 *
 * Sent on every arm with a qualifying time, not once: focus-owner keeps the
 * earliest date it has seen, so a repeat is harmless and a missed first
 * broadcast (focus-owner not installed yet, process dead) is retried for free.
 */
object SevenSignal {
    /** The ring time at or before which the switch fires; mirrors the PC. */
    val SEVEN: LocalTime = LocalTime.of(7, 0)

    private const val ACTION = "com.kuhy.focus_owner.action.SEVEN_REACHED"
    private const val EXTRA_FROM = "from"
    private const val PERMISSION_SIGNAL = "com.kuhy.focus_owner.permission.SIGNAL_LOCKDOWN"
    private const val FOCUS_OWNER_PACKAGE = "com.kuhy.focus_owner"
    private const val TAG = "WakeAlarmSevenSignal"

    /** Whether a ring at [time] counts as reaching 07:00. */
    fun reached(time: LocalTime): Boolean = !time.isAfter(SEVEN)

    /** Signals focus-owner when [time] qualifies; [ringDay] is the `from` date. */
    fun maybeSend(context: Context, time: LocalTime, ringDay: LocalDate) {
        if (!reached(time)) return
        if (!ProductionInstall.allows(context, "seven signal")) return
        Log.i(TAG, "alarm $time reached 07:00: curfew 22:00 from $ringDay")
        context.sendBroadcast(
            Intent(ACTION)
                .setPackage(FOCUS_OWNER_PACKAGE)
                .putExtra(EXTRA_FROM, ringDay.toString()),
            PERMISSION_SIGNAL,
        )
    }
}
