package com.kuhy.wake_alarm_sync

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AlarmVolumeTest {
    private val quiet = AlarmVolume.RAMP_START_GAIN
    private val tenMinutes = 600_000L
    private val returned = AlarmVolume.QUIET_HOLD_MS + AlarmVolume.QUIET_RETURN_MS

    private fun assertGain(expected: Float, actual: Float) =
        assertEquals(expected, actual, 0.0001f)

    @Test
    fun withoutActivityItClimbsToFullAndStaysThere() {
        assertGain(quiet, AlarmVolume.gainAt(0, null))
        assertGain(0.28f, AlarmVolume.gainAt(tenMinutes / 2, null))
        assertGain(1f, AlarmVolume.gainAt(tenMinutes, null))
        assertGain(1f, AlarmVolume.gainAt(tenMinutes * 3, null))
    }

    @Test
    fun aRingThatCameBackHasSoundButNeverFullPower() {
        val peak = AlarmVolume.QUIET_PEAK_GAIN
        assertGain(quiet, AlarmVolume.gainAt(0, null, peak))
        assertGain(0.105f, AlarmVolume.gainAt(tenMinutes / 2, null, peak))
        assertGain(0.3f, AlarmVolume.gainAt(tenMinutes, null, peak))
        assertGain(0.3f, AlarmVolume.gainAt(tenMinutes * 3, null, peak))
        assertGain(quiet, AlarmVolume.gainAt(tenMinutes, 0, peak))
    }

    @Test
    fun activityHoldsEvenAFullRingAtItsStartingLevel() {
        assertGain(quiet, AlarmVolume.gainAt(tenMinutes, 0))
        assertGain(quiet, AlarmVolume.gainAt(tenMinutes, AlarmVolume.QUIET_HOLD_MS))
    }

    @Test
    fun afterTheHoldItComesBackGradually() {
        val half = AlarmVolume.QUIET_HOLD_MS + AlarmVolume.QUIET_RETURN_MS / 2
        assertGain(0.28f, AlarmVolume.gainAt(tenMinutes, half))
        assertGain(1f, AlarmVolume.gainAt(tenMinutes, returned))
    }

    @Test
    fun activityHidesTheClimbButNeverRestartsIt() {
        val at = tenMinutes / 2
        assertGain(AlarmVolume.gainAt(at, null), AlarmVolume.gainAt(at, returned))
    }

    @Test
    fun itIsNeverSilentAndNeverLouderThanTheClimb() {
        for (elapsed in 0L..tenMinutes step 30_000L) {
            for (idle in 0L..60_000L step 5_000L) {
                val gain = AlarmVolume.gainAt(elapsed, idle)
                assertTrue(gain >= quiet)
                assertTrue(gain <= AlarmVolume.gainAt(elapsed, null))
            }
        }
    }
}
