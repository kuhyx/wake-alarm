package com.kuhy.wake_alarm_sync

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DarkRoomTest {
    @Test
    fun theLightComesOnInTheDarkAndGoesOffInDaylight() {
        assertTrue(DarkRoom.wantsLight(3f, lit = false))
        assertFalse(DarkRoom.wantsLight(800f, lit = true))
    }

    @Test
    fun betweenTheTwoItStaysAsItIs() {
        assertTrue(DarkRoom.wantsLight(200f, lit = true))
        assertFalse(DarkRoom.wantsLight(200f, lit = false))
    }

    @Test
    fun withNoSensorTheLightStaysOff() {
        assertFalse(DarkRoom.wantsLight(null, lit = false))
    }
}
