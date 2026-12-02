package com.kuhy.wake_alarm_sync

import java.time.OffsetDateTime

/**
 * When a bypass is settled: a `dismissed` logged after the newest `bypass`
 * of the day. The same rule as the PC's `bypass_on` in
 * `wake_alarm/_enforcement_payload.py`, so the two halves agree on when
 * doing the challenges again has made up for a bypass. Pure, for the JVM
 * tests; [EventLog.bypassClearedOn] feeds it.
 */
object BypassClearance {
    /** One [EventLog] entry, reduced to what the rule reads. */
    data class Logged(val kind: String, val at: OffsetDateTime?, val date: String?)

    fun cleared(events: List<Logged>, day: String): Boolean {
        val newest = events
            .filter { it.kind == "bypass" && it.date == day }
            .mapNotNull { it.at }
            .maxOrNull() ?: return false
        return events.any { it.kind == "dismissed" && it.at?.isAfter(newest) == true }
    }
}
