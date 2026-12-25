package com.kuhy.wake_alarm_sync

import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.util.Log
import java.time.LocalDate

/**
 * How the alarm was got around; [wire] is the `bypass` event's `cause`.
 *
 * [standing] marks a cause read from a state that stays put (a permission
 * switched off), not an event: every launch sees it again, so it counts once
 * a day. Without that, leaving a live session and coming back re-rang and
 * re-penalised on every return (Pixel 6a, 2026-12-02: full-screen intents
 * off, swipe up mid-session -> ring).
 */
enum class BypassCause(val wire: String, val standing: Boolean = false) {
    SUSPENDED("suspended"),
    ADMIN_REMOVED("admin_removed"),
    FSI_REVOKED("fsi_revoked", standing = true),
    NOTIFICATIONS_OFF("notifications_off", standing = true),
    RING_KILLED("ring_killed"),
}

/** The bypass rules as pure functions; [Bypass] gathers the inputs. */
object BypassRules {
    /** A bypass counts on a ringing day while the ring or the morning session is live. */
    fun counts(ringingDay: Boolean, ringLive: Boolean, sessionLive: Boolean): Boolean =
        ringingDay && (ringLive || sessionLive)

    /** The same cause recorded less than [windowMs] ago. */
    fun isRepeat(last: Pair<String, Long>?, cause: String, now: Long, windowMs: Long): Boolean =
        last != null && last.first == cause && now - last.second in 0 until windowMs

    /**
     * A [BypassCause.standing] cause already recorded today: the same
     * switched-off permission seen again on a later launch, not a new bypass.
     * Persisted (unlike [isRepeat]'s in-memory window), so a process death
     * between the leave and the return cannot make it count twice.
     */
    fun alreadyCountedToday(cause: BypassCause, recordedToday: Boolean): Boolean =
        cause.standing && recordedToday

    /** Today's ring fired, was never dismissed, no session is live, and nothing is ringing now. */
    fun ringKilled(
        firedToday: Boolean,
        dismissedToday: Boolean,
        ringing: Boolean,
        sessionLive: Boolean = false,
    ): Boolean = firedToday && !dismissedToday && !ringing && !sessionLive

    /**
     * Names a killed ring, so it counts once however often it is seen.
     *
     * A dead ring keeps its last sign of life. One that is on again after a
     * restart ([resumed]) moves it all the time; its restart names it.
     */
    fun killKey(live: LiveRing?, boot: Int, resumed: Boolean, today: String): String = when {
        live == null -> today
        resumed -> "boot-$boot"
        else -> "at-${live.at}"
    }

    /**
     * Whether this bypass's ring is a new session re-ring to name for it.
     * One already sounding (a leg's deadline) stays that re-ring: one sound,
     * one re-ring, its reason the one that started it.
     */
    fun stampReRing(sessionLive: Boolean, ringing: Boolean): Boolean = sessionLive && !ringing

    fun encodeStamp(cause: String, date: String): String = "$date|$cause"

    /** The cause in [stored] if it was stamped on [today]; a stale one is dropped. */
    fun takeStamp(stored: String?, today: String): String? {
        val parts = stored?.split("|", limit = 2) ?: return null
        return if (parts.size == 2 && parts[0] == today) parts[1] else null
    }
}

/**
 * Records a bypass of the alarm: the app paused from the launcher
 * ("Wstrzymaj aplikację", 2026-11-20 and 11-22), its device admin removed,
 * notifications or the full-screen intent switched off, or the ring killed.
 *
 * A bypass is a miss on any ringing day ([StickCheck]), so it locks the phone
 * down through the next day and stacks the streak -- until the full dismiss
 * sequence is completed after it, which forgives it and lifts that lockdown
 * ([BypassClearance], the PC's own rule). It is published at once
 * (the `bypass` phone event), so the PC rings until a fresh dismiss, and the
 * phone rings again (a killed ring by [LateRing]'s rules): the morning goes on
 * as if the bypass never happened, one re-ring richer when a session was live.
 */
object Bypass {
    private const val TAG = "WakeAlarmBypass"

    // One launch runs the checks from MainActivity and then AlarmActivity
    // (emulator, 2026-11-22: two events, two publishes for one revoke).
    private const val REPEAT_WINDOW_MS = 60_000L
    private var lastRecorded: Pair<String, Long>? = null

    /** Records [cause] if it counts today; returns whether it did. */
    @Synchronized
    fun record(context: Context, cause: BypassCause): Boolean {
        val today = LocalDate.now()
        val ringLive = RingWatch.firedToday(context) && !RingWatch.dismissedOn(context, today)
        val sessionLive = SessionNotice.isLiveToday(context)
        if (!BypassRules.counts(ringingDay(context, today), ringLive, sessionLive)) {
            Log.i(TAG, "${cause.wire}: no ring or session live; not a bypass")
            EventLog.append(context, "bypass_ignored", mapOf("cause" to cause.wire))
            return false
        }
        if (BypassRules.alreadyCountedToday(cause, RingWatch.bypassCauseOn(context, cause, today))) {
            Log.i(TAG, "bypass: ${cause.wire} still in place; already counted today")
            EventLog.append(
                context,
                "bypass_ignored",
                mapOf("cause" to cause.wire, "reason" to "already_counted_today"),
            )
            return true
        }
        val now = System.currentTimeMillis()
        if (BypassRules.isRepeat(lastRecorded, cause.wire, now, REPEAT_WINDOW_MS)) {
            Log.i(TAG, "bypass: ${cause.wire} again within a minute; already recorded")
            return true
        }
        lastRecorded = cause.wire to now
        Log.w(TAG, "bypass: ${cause.wire}")
        // A killed ring comes back by RingResume's rules: quietly after a
        // restart, not at all hours later. The PC does not ring for either.
        val rings = cause != BypassCause.RING_KILLED || RingState.late(context) == LateRing.AGAIN
        RingWatch.markBypass(context, today)
        RingWatch.markBypassCause(context, cause, today)
        EventLog.append(
            context,
            "bypass",
            mapOf(
                "cause" to cause.wire,
                "date" to today.toString(),
                "session" to sessionLive,
                "ring" to rings,
            ),
        )
        if (cause == BypassCause.SUSPENDED) WorkdayStick.sendUnsuspend(context)
        StickRunner.run(context, "bypass")
        if (BypassRules.stampReRing(sessionLive, AlarmService.running)) {
            BypassReRing.stamp(context, cause.wire, today.toString())
        }
        if (cause != BypassCause.RING_KILLED) AlarmService.start(context)
        HeadlessRingStart.start(context, HeadlessRingStart.PUBLISH_ENTRYPOINT)
        return true
    }

    /**
     * Every launch, from either activity: the launcher restores whichever
     * one was on top (the ring or the session screen), so checking only in
     * MainActivity missed a revoke made mid-morning (emulator, 2026-11-22).
     */
    fun checkOnLaunch(context: Context) {
        DailyRing.adopt(context)
        checkRingKilled(context)
        RingResume.ring(context)
        checkPermissions(context)
    }

    /** Checks the permissions the ring needs; a revoked one on a live morning is a bypass. */
    fun checkPermissions(context: Context) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (NotifState.off(context)) {
            record(context, BypassCause.NOTIFICATIONS_OFF)
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
            !manager.canUseFullScreenIntent()
        ) {
            record(context, BypassCause.FSI_REVOKED)
        }
    }

    /**
     * On a launch or boot: today's ring fired, undismissed, no session live,
     * and is not ringing. After a restart ([atBoot]) a ring marked
     * [LateRing.RESTARTED] is the killed one, brought back before the unlock.
     */
    fun checkRingKilled(context: Context, atBoot: Boolean = false) {
        val live = RingState.load(context).live
        val resumed = atBoot && AlarmService.running && live?.back == LateRing.RESTARTED
        val today = LocalDate.now()
        val killed = BypassRules.ringKilled(
            firedToday = RingWatch.firedToday(context),
            dismissedToday = RingWatch.dismissedOn(context, today),
            ringing = AlarmService.running && !resumed,
            sessionLive = SessionNotice.isLiveToday(context),
        )
        if (!killed) return
        val key = BypassRules.killKey(live, DirectBoot.bootCount(context), resumed, today.toString())
        if (RingState.firstKill(context, key)) record(context, BypassCause.RING_KILLED)
    }

    private fun ringingDay(context: Context, day: LocalDate): Boolean =
        AlarmScheduler.storedAlarm(context) != null &&
            !FreeDays.isFree(context, day) &&
            !SickDays.isSick(context, day) &&
            RingWatch.skippedOn(context, day) == null
}
