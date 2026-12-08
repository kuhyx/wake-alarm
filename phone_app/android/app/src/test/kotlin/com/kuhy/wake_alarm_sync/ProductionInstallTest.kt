package com.kuhy.wake_alarm_sync

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ProductionInstallTest {
    @Test
    fun realPackageIsProduction() {
        assertTrue(ProductionInstall.isProduction("com.kuhy.wake_alarm_sync"))
    }

    @Test
    fun slotBuildsAreNotProduction() {
        for (n in 1..8) assertFalse(ProductionInstall.isProduction("com.kuhy.slot$n"))
    }

    @Test
    fun lookalikesAreNotProduction() {
        assertFalse(ProductionInstall.isProduction("com.kuhy.wake_alarm_sync.debug"))
        assertFalse(ProductionInstall.isProduction(""))
    }
}
