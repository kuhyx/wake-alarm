package com.kuhy.wake_alarm_sync

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * Receives every exact alarm that can ring and hands straight off to
 * [AlarmService].
 *
 * Deliberately does no work of its own: a receiver gets ~10s and no wakelock,
 * so anything that must outlive it (sound, the wakelock, the full-screen
 * intent) belongs to the foreground service. Starting that service from here
 * is legal with the screen off only because an exact alarm grants an
 * exemption to the broadcast.
 */
class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.getStringExtra(AlarmScheduler.EXTRA_REASON)) {
            // A session deadline: the user dismissed the alarm and then
            // stalled. No free/sick-day check (neither ever starts a session)
            // and no daily re-arm -- that is the wake alarm's business.
            SessionReRing.REASON -> {
                Log.i(TAG, "session deadline missed: re-ringing")
                EventLog.append(context, "alarm_fired", mapOf("reason" to SessionReRing.REASON))
                AlarmService.start(context)
            }
            RingResume.REASON -> RingResume.ring(context)
            else -> DailyRing.due(context)
        }
    }

    private companion object {
        const val TAG = "WakeAlarmReceiver"
    }
}
