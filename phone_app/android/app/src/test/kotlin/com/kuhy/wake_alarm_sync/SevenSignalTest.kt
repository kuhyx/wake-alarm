package com.kuhy.wake_alarm_sync

import java.time.LocalTime
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SevenSignalTest {
    @Test
    fun sevenSharpCounts() {
        assertTrue(SevenSignal.reached(LocalTime.of(7, 0)))
    }

    @Test
    fun earlierCounts() {
        assertTrue(SevenSignal.reached(LocalTime.of(6, 59)))
        assertTrue(SevenSignal.reached(LocalTime.of(6, 0)))
    }

    @Test
    fun laterDoesNot() {
        assertFalse(SevenSignal.reached(LocalTime.of(7, 1)))
        assertFalse(SevenSignal.reached(LocalTime.of(8, 0)))
    }
}
