package com.kuhy.wake_alarm_sync

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

/** One killed ring is one bypass, however many launches and boots see it. */
class BypassKillKeyTest {
    private val dead = LiveRing(at = 1_000, boot = 4, silent = false)

    private fun key(live: LiveRing?, boot: Int = 5, resumed: Boolean = false) =
        BypassRules.killKey(live, boot, resumed, "2026-12-25")

    @Test
    fun `a dead ring keeps its name across launches and restarts`() {
        assertEquals(key(dead, boot = 4), key(dead, boot = 5))
    }

    @Test
    fun `a ring on again after a restart is named by the restart, not by its beat`() {
        val on = LiveRing(at = 2_000, boot = 5, silent = true)
        assertEquals(key(on, resumed = true), key(on.copy(at = 17_000), resumed = true))
        assertNotEquals(key(on, boot = 5, resumed = true), key(on, boot = 6, resumed = true))
    }

    @Test
    fun `the next ring that dies is a new one`() {
        assertNotEquals(key(dead), key(dead.copy(at = 90_000)))
    }

    @Test
    fun `without a sign of life the day names it`() {
        assertEquals("2026-12-25", key(null))
    }
}
