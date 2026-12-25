package com.kuhy.wake_alarm_sync

import android.content.Context
import android.util.Log
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/**
 * The daily alarm: rings, or stays quiet on a free or sick day.
 *
 * It works before the first unlock too. Then only [RingState] is readable, so
 * the ring starts from that and [adopt] writes the usual records afterwards.
 */
object DailyRing {
    private const val TAG = "WakeAlarmDaily"

    /** The daily alarm went off. */
    fun due(context: Context) {
        val quiet = if (DirectBoot.unlocked(context)) standsDown(context) else standsDownLocked(context)
        if (quiet) RingState.markHandled(context) else fire(context, "daily")
        // Tomorrow's alarm at once, not at the dismiss: a morning that is
        // never dismissed must not cost the next one. After the ring, which
        // is what the few seconds of this broadcast are for.
        AlarmScheduler.rearmFromStorage(context)
    }

    /**
     * Starts today's ring. [reason] is `daily`, or `missed` when the phone was
     * off at the alarm time and is back within minutes; [back] is then
     * [LateRing.MISSED], which makes it quiet.
     */
    fun fire(context: Context, reason: String, back: LateRing? = null) {
        val unlocked = DirectBoot.unlocked(context)
        // Recorded here, not in Dart, so a poweroff mid-ring can never race
        // it: the alarm has already woken the CPU by the time this line runs.
        RingState.markHandled(context)
        if (unlocked) RingWatch.markFired(context) else RingState.markLockedFire(context)
        AlarmService.start(context, back)
        if (!unlocked) return
        EventLog.append(context, "alarm_fired", mapOf("reason" to reason))
        // After the sound is started, never before: tells the PC the phone
        // is ringing even when the ring screen never opens.
        HeadlessRingStart.start(context)
        // Notifications or the full-screen intent switched off: the ring has
        // no screen, so the morning counts as bypassed.
        Bypass.checkPermissions(context)
    }

    /** After the unlock: records the ring that started before it. */
    fun adopt(context: Context) {
        val at = Instant.ofEpochMilli(RingState.takeLockedFire(context) ?: return)
            .atZone(ZoneId.systemDefault())
        RingWatch.markFired(context, at.toLocalDate())
        EventLog.append(
            context,
            "alarm_fired",
            mapOf("reason" to "daily", "locked" to true),
            at.toOffsetDateTime(),
        )
        if (at.toLocalDate() == LocalDate.now()) HeadlessRingStart.start(context)
    }

    /**
     * A shared free or sick day means the alarm does not ring -- not later,
     * not quieter, not at all -- and nothing ring-related is recorded: no
     * markFired and no ring_started for the PC. Only the skip itself is
     * latched, so the stick still stands the day down if the mark is cleared
     * after the ring time. Both caches fail closed: unreadable means ring.
     */
    private fun standsDown(context: Context): Boolean {
        val skip = RingDecision.skip(FreeDays.isToday(context), SickDays.isToday(context))
        if (skip != null) {
            Log.i(TAG, "${skip.label}: not ringing")
            RingWatch.markSkipped(context, skip)
            EventLog.append(context, "alarm_fired", mapOf("reason" to skip.wire))
            return true
        }
        if (RingWatch.dismissedOn(context, LocalDate.now())) {
            Log.i(TAG, "already dismissed today: skipping duplicate daily ring")
            EventLog.append(context, "alarm_skipped_already_dismissed")
            return true
        }
        return false
    }

    private fun standsDownLocked(context: Context): Boolean {
        val today = LocalDate.now().toString()
        val state = RingState.load(context)
        return today in state.skipDays || today == state.dismissedOn
    }
}
