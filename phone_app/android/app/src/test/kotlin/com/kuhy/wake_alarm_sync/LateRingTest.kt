package com.kuhy.wake_alarm_sync

import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * A ring that stopped without a dismiss, or an alarm the phone was off for:
 * back within minutes it rings, back hours later it does not (kuhy,
 * 2026-12-25). Both come back quietly.
 */
class LateRingTest {
    private val zone = ZoneId.of("Europe/Warsaw")
    private val armed = RingRecord(alarm = LocalTime.of(7, 18), armedAt = at(24, 7, 20).millis())

    private fun at(day: Int, hour: Int, minute: Int): ZonedDateTime =
        ZonedDateTime.of(2026, 12, day, hour, minute, 0, 0, zone)

    private fun ZonedDateTime.millis(): Long = toInstant().toEpochMilli()

    private fun decide(record: RingRecord, now: ZonedDateTime, boot: Int = 5): LateRing? =
        LateRing.decide(record, now, boot)

    private fun rang(until: ZonedDateTime, boot: Int = 5, back: LateRing? = null) = armed.copy(
        handledOn = "2026-12-25",
        live = LiveRing(until.millis(), boot, back),
    )

    @Test
    fun `restarted mid-ring and back in two minutes rings again`() {
        assertEquals(LateRing.RESTARTED, decide(rang(at(25, 7, 20), boot = 4), at(25, 7, 22)))
    }

    @Test
    fun `switched off mid-ring and back three hours later does not ring`() {
        assertNull(decide(rang(at(25, 7, 20), boot = 4), at(25, 10, 20)))
    }

    @Test
    fun `fifteen minutes is the last one that rings`() {
        assertEquals(LateRing.RESTARTED, decide(rang(at(25, 7, 20), boot = 4), at(25, 7, 35)))
        assertNull(decide(rang(at(25, 7, 20), boot = 4), at(25, 7, 36)))
    }

    @Test
    fun `the limit runs from the last sound, not from the alarm`() {
        assertEquals(LateRing.RESTARTED, decide(rang(at(25, 7, 50), boot = 4), at(25, 7, 52)))
    }

    @Test
    fun `killed without a restart goes on as it was`() {
        assertEquals(LateRing.AGAIN, decide(rang(at(25, 7, 20)), at(25, 7, 21)))
    }

    @Test
    fun `a restarted ring stays one when it is killed without another restart`() {
        assertEquals(LateRing.RESTARTED, decide(rang(at(25, 7, 20), back = LateRing.RESTARTED), at(25, 7, 21)))
    }

    @Test
    fun `a missed alarm that is killed goes on, and a restart is told apart`() {
        val missed = rang(at(25, 7, 25), back = LateRing.MISSED)
        assertEquals(LateRing.AGAIN, decide(missed, at(25, 7, 26)))
        assertEquals(LateRing.RESTARTED, decide(missed, at(25, 7, 26), boot = 6))
    }

    @Test
    fun `a clock corrected backwards does not lose the ring`() {
        assertEquals(LateRing.RESTARTED, decide(rang(at(25, 7, 20), boot = 4), at(25, 7, 19)))
    }

    @Test
    fun `off at the alarm time and back in minutes rings for the first time`() {
        assertEquals(LateRing.MISSED, decide(armed, at(25, 7, 25)))
    }

    @Test
    fun `off at the alarm time and back hours later does not ring`() {
        assertNull(decide(armed, at(25, 10, 18)))
    }

    @Test
    fun `before the alarm nothing is late`() {
        assertNull(decide(armed, at(25, 7, 17)))
    }

    @Test
    fun `an alarm already handled today is not missed`() {
        assertNull(decide(armed.copy(handledOn = "2026-12-25"), at(25, 7, 25)))
    }

    @Test
    fun `dismissed, free and sick days do not ring late`() {
        assertNull(decide(armed.copy(dismissedOn = "2026-12-25"), at(25, 7, 25)))
        assertNull(decide(armed.copy(skipDays = setOf("2026-12-25")), at(25, 7, 25)))
    }

    @Test
    fun `yesterday's marks do not cover today`() {
        val record = armed.copy(
            handledOn = "2026-12-24",
            dismissedOn = "2026-12-24",
            skipDays = setOf("2026-12-24"),
        )
        assertEquals(LateRing.MISSED, decide(record, at(25, 7, 25)))
    }

    @Test
    fun `a ring that died yesterday does not hide today's missed alarm`() {
        val record = armed.copy(
            handledOn = "2026-12-24",
            live = LiveRing(at(24, 7, 30).millis(), 4),
        )
        assertEquals(LateRing.MISSED, decide(record, at(25, 7, 25)))
    }

    @Test
    fun `a time armed after its own instant was never missed`() {
        val picked = armed.copy(armedAt = at(25, 7, 22).millis())
        assertNull(decide(picked, at(25, 7, 25)))
    }

    @Test
    fun `an alarm just before midnight is found after it`() {
        val late = armed.copy(alarm = LocalTime.of(23, 55), handledOn = "2026-12-23")
        assertEquals(LateRing.MISSED, decide(late, at(25, 0, 3)))
    }

    @Test
    fun `nothing armed and nothing rung is nothing`() {
        assertNull(decide(RingRecord(), at(25, 7, 25)))
    }
}
