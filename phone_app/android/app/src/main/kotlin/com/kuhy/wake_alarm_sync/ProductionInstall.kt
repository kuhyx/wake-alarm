package com.kuhy.wake_alarm_sync

import android.content.Context
import android.util.Log

/**
 * Only the real install may ring the phone or talk to focus-owner.
 *
 * phone_deploy's `--slot` mode installs scratch builds of this same source as
 * `com.kuhy.slotN`: hidden from the launcher, appops-silenced, syncing to a
 * sandbox. Silencing covers sound and notifications but NOT exact alarms,
 * full-screen intents or broadcasts, so a slot armed from a worktree test
 * kept a full ring schedule of its own. On 2026-12-08 a stale slot rang at
 * 07:27 in the same instant as the real app; the two full-screen launches
 * raced and the real ring screen stayed behind a never-removed splash
 * window (black screen, NFC dead behind the keyguard). The undismissed slot
 * then armed its own stick check, which would have sent focus-owner a real
 * LOCKDOWN_UNTIL_EOD.
 *
 * So every path that rings, arms a ring, or signals focus-owner asks here
 * first. Keyed on the runtime package name, not BuildConfig: the slot id
 * override is applied at install time and the code is otherwise identical.
 */
object ProductionInstall {
    const val PACKAGE = "com.kuhy.wake_alarm_sync"
    private const val TAG = "WakeAlarmInstall"

    /** Pure decision, unit-tested. */
    fun isProduction(packageName: String): Boolean = packageName == PACKAGE

    /** True on the real install; otherwise logs [what] as suppressed. */
    fun allows(context: Context, what: String): Boolean {
        if (isProduction(context.packageName)) return true
        Log.w(TAG, "${context.packageName} is not $PACKAGE: suppressed $what")
        return false
    }
}
