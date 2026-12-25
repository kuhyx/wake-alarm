package com.kuhy.wake_alarm_sync

import java.time.LocalDate
import java.time.LocalTime
import java.time.ZonedDateTime
import kotlin.math.abs

/**
 * A ring that has not been dismissed: it last sounded [at], in boot [boot]
 * ([DirectBoot.bootCount]). [back] is how it came back, [LateRing.MISSED] or
 * [LateRing.RESTARTED]; null for a ring that started on time.
 */
data class LiveRing(val at: Long, val boot: Int, val back: LateRing? = null)

/** What [RingState] knows about the alarm; days are `yyyy-MM-dd`. */
data class RingRecord(
    val alarm: LocalTime? = null,
    /** When [alarm] was set to this time; an earlier due time was never this alarm's. */
    val armedAt: Long = 0,
    /** Free and sick days. */
    val skipDays: Set<String> = emptySet(),
    /** The day whose alarm already rang or was skipped. */
    val handledOn: String? = null,
    val dismissedOn: String? = null,
    val live: LiveRing? = null,
)

/**
 * Whether a ring that is not sounding should be, after a restart, a crash, an
 * update or a clock change (kuhy, 2026-12-25): back within minutes it rings by
 * itself but quietly, back hours later it does not ring. Quiet has sound: it
 * climbs to [AlarmVolume.QUIET_PEAK_GAIN] instead of full power.
 *
 * - [MISSED]: the alarm time passed with the phone off. It rings quietly.
 * - [AGAIN]: the ring died without a restart. It goes on as it was.
 * - [RESTARTED]: the ring was cut off by a restart. It rings on quietly.
 */
enum class LateRing {
    MISSED,
    AGAIN,
    RESTARTED,
    ;

    companion object {
        /** How long after its last sign of life a ring still comes back. */
        const val LIMIT_MS = 15 * 60_000L

        fun decide(record: RingRecord, now: ZonedDateTime, boot: Int): LateRing? {
            val nowMs = now.toInstant().toEpochMilli()
            // Both directions: a restart can bring the clock back a little early.
            record.live?.takeIf { abs(nowMs - it.at) <= LIMIT_MS }?.let {
                return if (it.back == RESTARTED || it.boot != boot) RESTARTED else AGAIN
            }
            val due = lastDue(record.alarm ?: return null, now)
            val day = due.toLocalDate().toString()
            val dueMs = due.toInstant().toEpochMilli()
            val missed = record.armedAt <= dueMs &&
                nowMs - dueMs <= LIMIT_MS &&
                day != record.handledOn &&
                day != record.dismissedOn &&
                day !in record.skipDays
            return if (missed) MISSED else null
        }

        /** The day the newest alarm time at or before [now] belongs to. */
        fun dueDay(alarm: LocalTime, now: ZonedDateTime): LocalDate =
            lastDue(alarm, now).toLocalDate()

        private fun lastDue(alarm: LocalTime, now: ZonedDateTime): ZonedDateTime {
            val today = now.toLocalDate().atTime(alarm).atZone(now.zone)
            if (!today.isAfter(now)) return today
            return now.toLocalDate().minusDays(1).atTime(alarm).atZone(now.zone)
        }
    }
}
