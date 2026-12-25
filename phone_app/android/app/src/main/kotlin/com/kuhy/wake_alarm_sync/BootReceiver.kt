package com.kuhy.wake_alarm_sync

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * Re-arms the stored alarm after a reboot.
 *
 * AlarmManager drops every alarm across a reboot, so without this the phone
 * silently stops being an alarm clock until the user next edits the time.
 *
 * Twice: LOCKED_BOOT_COMPLETED comes at once and arms what rings, from
 * [RingState]. BOOT_COMPLETED waits for the first unlock, which after a
 * restart at night is too late for the alarm, and does everything else.
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_LOCKED_BOOT_COMPLETED -> {
                val rearmed = AlarmScheduler.rearmFromStorage(context)
                val rering = SessionReRing.restore(context)
                Log.i(TAG, "boot, still locked: rearmed=$rearmed rering=$rering")
            }
            Intent.ACTION_BOOT_COMPLETED -> unlocked(context)
        }
    }

    private fun unlocked(context: Context) {
        // First: the rest asks whether today's alarm has fired.
        DailyRing.adopt(context)
        val rearmed = AlarmScheduler.rearmFromStorage(context)
        // A reboot mid-session must not end the session silently: the live
        // leg's deadline is stored alongside the daily time. Not only after
        // a reboot, either -- see restore for the launch-time replay.
        val rering = SessionReRing.restore(context)
        Log.i(TAG, "boot: rearmed=$rearmed rering=$rering")
        EventLog.append(context, "boot", mapOf("rearmed" to rearmed, "rering" to rering))
        // setInexactRepeating does not survive a reboot, so the daily check
        // has to be re-established here or it silently stops after the first
        // restart — exactly when a watchdog is most needed.
        AlarmWatchdog.schedule(context)
        // The 21:00 notifications check, also with no alarm stored.
        NotifAlarm.schedule(context)
        // A phone switched off before the alarm and back on after A + 15 has
        // missed: this is the path that closes that hole (rearmFromStorage
        // above has already armed the exact check for a phone back earlier).
        StickRunner.run(context, "boot")
        // Switched off mid-ring and back on the same day: the ring was killed.
        Bypass.checkRingKilled(context, atBoot = true)
        // A ring that came back before the unlock shows the locked screen;
        // starting it again puts the real one up.
        if (AlarmService.running) AlarmService.start(context)
    }

    private companion object {
        const val TAG = "WakeAlarmBoot"
    }
}

/**
 * The clock was set or the time zone changed. The alarm is armed as an
 * absolute instant, so it has to be computed again; one the change jumped
 * over rings late ([RingResume], through the re-arm).
 */
class ClockChangeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED -> {
                val rearmed = AlarmScheduler.rearmFromStorage(context)
                Log.i("WakeAlarmClock", "${intent.action}: rearmed=$rearmed")
            }
        }
    }
}
