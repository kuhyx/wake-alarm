package com.kuhy.wake_alarm_sync

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * Re-arms the alarm right after this app is updated (which also brings back a
 * ring the update cut off, [RingResume]) and runs the stick once, so a build that
 * changes the stick's rules applies them to today at once instead of at the
 * next exact check, watchdog or boot (2026-12-02: the build that forgives a
 * cleared bypass had to lift a lockdown bought that morning).
 */
class UpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        AlarmScheduler.rearmFromStorage(context)
        val verdict = StickRunner.run(context, "updated")
        Log.i(TAG, "updated: stick ${verdict.wire}")
    }

    private companion object {
        const val TAG = "WakeAlarmUpdate"
    }
}
