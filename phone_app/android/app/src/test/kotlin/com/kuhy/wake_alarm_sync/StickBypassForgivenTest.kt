package com.kuhy.wake_alarm_sync

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.OffsetDateTime

/**
 * Doing the challenges again after a bypass forgives it, 2026-12-02: a
 * full-screen-intent permission nobody switched off counted as a bypass at
 * 07:33, the morning was then completed, and the phone stayed locked down
 * through the next day anyway.
 */
class StickBypassForgivenTest {
    // 2026-12-02 is a Wednesday (a stick day), 12-01 a Tuesday.
    private val tue = LocalDate.of(2026, 12, 1)
    private val wed = LocalDate.of(2026, 12, 2)
    private val thu = wed.plusDays(1)

    private fun inputs(
        now: LocalDateTime,
        bypass: Set<LocalDate> = setOf(wed),
        cleared: Set<LocalDate> = emptySet(),
        state: StickState = StickState(),
        checkedThrough: LocalDate? = null,
    ) = StickInputs(
        now = now,
        alarm = LocalTime.of(7, 30),
        dismissedOn = { it in cleared },
        escapedOn = { false },
        isFree = { false },
        isSick = { false },
        state = state,
        checkedThrough = checkedThrough,
        bypassOn = { it in bypass },
        bypassClearedOn = { it in cleared },
    )

    @Test
    fun anUnclearedBypassIsStillAMiss() {
        val run = StickCheck.run(inputs(wed.atTime(7, 35)))
        assertEquals(StickVerdict.MISS, run.verdicts.single().verdict)
        assertEquals(thu, run.signalUntil)
        assertFalse(run.lift)
    }

    @Test
    fun aBypassClearedBeforeTheStickRanIsNoMissAndSendsNothing() {
        val run = StickCheck.run(inputs(wed.atTime(7, 50), cleared = setOf(wed)))
        assertEquals(StickVerdict.FORGIVEN, run.verdicts.single().verdict)
        assertEquals(StickState(), run.state)
        assertNull(run.signalUntil)
        assertFalse(run.lift)
    }

    @Test
    fun aPenalisedBypassClearedLaterIsUndoneAndLifted() {
        // The phone on 2026-12-02: the bypass already bought a lockdown.
        val penalised = StickState(streak = 1, lockedThrough = thu, lastMiss = wed)
        val run = StickCheck.run(
            inputs(wed.atTime(11, 20), cleared = setOf(wed), state = penalised, checkedThrough = wed),
        )
        assertEquals(StickVerdict.FORGIVEN, run.verdicts.single().verdict)
        assertEquals(StickState(), run.state)
        assertNull(run.signalUntil)
        assertTrue(run.lift)
    }

    @Test
    fun theUndoLiftsOnceAndLaterRunsStayQuiet() {
        val penalised = StickState(streak = 1, lockedThrough = thu, lastMiss = wed)
        val first = StickCheck.run(
            inputs(wed.atTime(11, 20), cleared = setOf(wed), state = penalised, checkedThrough = wed),
        )
        val second = StickCheck.run(
            inputs(wed.atTime(12, 0), cleared = setOf(wed), state = first.state, checkedThrough = first.checkedThrough),
        )
        assertEquals(StickVerdict.FORGIVEN, second.verdicts.single().verdict)
        assertFalse(second.lift)
        assertNull(second.signalUntil)
    }

    @Test
    fun aForgivenDayAlsoEndsYesterdaysLockdown() {
        // Tuesday's miss locked through Wednesday; Wednesday's bypass was
        // then made up for: the bonus ends Tuesday's lockdown as well.
        val run = StickCheck.run(
            inputs(wed.atTime(8, 0), cleared = setOf(wed), state = StickState(2, wed, tue)),
        )
        assertEquals(StickVerdict.FORGIVEN, run.verdicts.single().verdict)
        assertEquals(StickState(), run.state)
        assertTrue(run.lift)
    }

    // --- The bonus: any completed morning ends a lockdown in force ---

    private fun plain(now: LocalDateTime, dismissed: Set<LocalDate>, state: StickState) = StickInputs(
        now = now,
        alarm = LocalTime.of(7, 30),
        dismissedOn = { it in dismissed },
        escapedOn = { false },
        isFree = { false },
        isSick = { false },
        state = state,
        checkedThrough = now.toLocalDate().minusDays(1),
    )

    @Test
    fun aDismissedStickDayEndsAnEarlierMissesLockdown() {
        val run = StickCheck.run(plain(wed.atTime(7, 40), setOf(wed), StickState(1, wed, tue)))
        assertEquals(StickVerdict.DISMISSED, run.verdicts.single().verdict)
        assertEquals(StickState(), run.state)
        assertTrue(run.lift)
        assertNull(run.signalUntil)
    }

    @Test
    fun aDismissOnANonStickDayEndsALockdownCoveringIt() {
        // 2026-11-29 a Sunday bypass locked through Monday 11-30.
        val sun = LocalDate.of(2026, 11, 29)
        val mon = sun.plusDays(1)
        val run = StickCheck.run(plain(mon.atTime(7, 40), setOf(mon), StickState(1, mon, sun)))
        assertEquals(StickVerdict.DISMISSED, run.verdicts.single().verdict)
        assertEquals(StickState(), run.state)
        assertTrue(run.lift)
    }

    @Test
    fun aNonStickDayWithNoLockdownStaysNotAStickDay() {
        val mon = LocalDate.of(2026, 11, 30)
        val run = StickCheck.run(plain(mon.atTime(7, 40), setOf(mon), StickState()))
        assertEquals(StickVerdict.NOT_STICK_DAY, run.verdicts.single().verdict)
        assertFalse(run.lift)
    }

    @Test
    fun aDismissWithNothingInForceLiftsNothing() {
        val run = StickCheck.run(plain(wed.atTime(7, 40), setOf(wed), StickState(1, tue, LocalDate.of(2026, 11, 26))))
        assertEquals(StickVerdict.DISMISSED, run.verdicts.single().verdict)
        assertFalse(run.lift)
    }

    @Test
    fun aLateDismissDoesNotUndoTheDaysOwnTimedOutMiss() {
        val own = StickState(1, thu, wed)
        val run = StickCheck.run(plain(wed.atTime(9, 0), setOf(wed), own).copy(checkedThrough = wed))
        assertEquals(StickVerdict.ALREADY_PENALISED, run.verdicts.single().verdict)
        assertEquals(own, run.state)
        assertFalse(run.lift)
        assertEquals(thu, run.signalUntil)
    }

    // --- BypassClearance: the PC's bypass_on rule over the event log ---

    private fun at(hhmm: String) = OffsetDateTime.parse("2026-12-02T$hhmm:00+01:00")
    private fun bypass(hhmm: String, date: String = "2026-12-02") =
        BypassClearance.Logged("bypass", at(hhmm), date)
    private fun dismissed(hhmm: String) = BypassClearance.Logged("dismissed", at(hhmm), null)

    @Test
    fun aDismissAfterTheNewestBypassClearsIt() {
        assertTrue(BypassClearance.cleared(listOf(dismissed("07:50"), bypass("07:33")), "2026-12-02"))
    }

    @Test
    fun aDismissBeforeTheBypassDoesNotClearIt() {
        assertFalse(BypassClearance.cleared(listOf(bypass("08:10"), dismissed("07:50")), "2026-12-02"))
    }

    @Test
    fun aSecondBypassNeedsASecondDismiss() {
        val events = listOf(bypass("08:30"), dismissed("07:50"), bypass("07:33"))
        assertFalse(BypassClearance.cleared(events, "2026-12-02"))
        assertTrue(BypassClearance.cleared(listOf(dismissed("08:40")) + events, "2026-12-02"))
    }

    @Test
    fun noBypassThatDayIsNotCleared() {
        assertFalse(BypassClearance.cleared(listOf(dismissed("07:50")), "2026-12-02"))
        assertFalse(BypassClearance.cleared(listOf(dismissed("07:50"), bypass("07:33", "2026-12-01")), "2026-12-02"))
    }
}
