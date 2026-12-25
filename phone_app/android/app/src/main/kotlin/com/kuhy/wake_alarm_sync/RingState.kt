package com.kuhy.wake_alarm_sync

import android.content.Context
import android.content.SharedPreferences
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZonedDateTime

/**
 * What the ring needs to know before the first unlock after a restart, in
 * device-protected storage ([DirectBoot]).
 *
 * Two kinds of facts. The alarm time, the free and sick days and today's
 * dismiss are copies of the normal stores, refreshed by [mirror]. The ring
 * itself ([begin], [beat], [stopped]) lives only here: the service writes a
 * sign of life while it rings, so whoever looks later can tell how long ago
 * it went quiet ([LateRing]).
 */
object RingState {
    private const val PREFS = "wake_alarm_ring_state"
    private const val KEY_ALARM = "alarm_minutes"
    private const val KEY_ARMED_AT = "armed_at"
    private const val KEY_SKIP_DAYS = "skip_days"
    private const val KEY_HANDLED_ON = "handled_on"
    private const val KEY_DISMISSED_ON = "dismissed_on"
    private const val KEY_LIVE_AT = "live_at"
    private const val KEY_LIVE_BOOT = "live_boot"
    private const val KEY_LIVE_BACK = "live_back"
    private const val KEY_LOCKED_FIRE = "locked_fire_at"
    private const val KEY_LAST_KILL = "last_kill"
    private const val KEY_RERING_AT = "rering_at"

    /** How far ahead free and sick days are copied: a phone left locked for two months. */
    private const val MIRROR_DAYS = 60L
    private const val NONE = -1

    fun load(context: Context): RingRecord {
        val prefs = prefs(context)
        val minutes = prefs.getInt(KEY_ALARM, NONE)
        return RingRecord(
            alarm = if (minutes == NONE) null else LocalTime.of(minutes / 60, minutes % 60),
            armedAt = prefs.getLong(KEY_ARMED_AT, 0),
            skipDays = prefs.getStringSet(KEY_SKIP_DAYS, emptySet())?.toSet() ?: emptySet(),
            handledOn = prefs.getString(KEY_HANDLED_ON, null),
            dismissedOn = prefs.getString(KEY_DISMISSED_ON, null),
            live = live(prefs),
        )
    }

    /** What to do about a ring that should be on and is not; see [LateRing]. */
    fun late(context: Context): LateRing? =
        LateRing.decide(load(context), ZonedDateTime.now(), DirectBoot.bootCount(context))

    /** Copies the normal stores here. Called whenever one of them changes. */
    fun mirror(context: Context) {
        if (!DirectBoot.unlocked(context)) return
        val prefs = prefs(context)
        val now = System.currentTimeMillis()
        val today = LocalDate.now()
        val minutes = AlarmScheduler.storedAlarm(context)?.let { it.hour * 60 + it.minute } ?: NONE
        // Yesterday too: an alarm just before midnight is looked at after it.
        val skipDays = (-1L..MIRROR_DAYS).map(today::plusDays)
            .filter { FreeDays.isFree(context, it) || SickDays.isSick(context, it) }
            .map(LocalDate::toString)
            .toSet()
        val edit = prefs.edit().putStringSet(KEY_SKIP_DAYS, skipDays)
        if (minutes != prefs.getInt(KEY_ALARM, NONE) || prefs.getLong(KEY_ARMED_AT, 0) > now) {
            edit.putInt(KEY_ALARM, minutes).putLong(KEY_ARMED_AT, now)
        }
        if (RingWatch.dismissedOn(context, today)) edit.putString(KEY_DISMISSED_ON, today.toString())
        edit.commit()
    }

    /** The newest alarm has rung or was skipped, so it can no longer be missed. */
    fun markHandled(context: Context) {
        val alarm = load(context).alarm ?: return
        val day = LateRing.dueDay(alarm, ZonedDateTime.now())
        prefs(context).edit().putString(KEY_HANDLED_ON, day.toString()).commit()
    }

    /**
     * A ring is about to start. Written before the start, so one that Android
     * refuses is still known and tried again. The last sign of life of a ring
     * that is being brought back stays: it is what ends the attempts.
     */
    fun begin(context: Context, back: LateRing?) {
        val now = System.currentTimeMillis()
        val since = live(prefs(context))?.at?.takeIf { now - it in 0..LateRing.LIMIT_MS } ?: now
        prefs(context).edit()
            .putLong(KEY_LIVE_AT, since)
            .putInt(KEY_LIVE_BOOT, DirectBoot.bootCount(context))
            .putString(KEY_LIVE_BACK, back?.name)
            .commit()
    }

    /** [LiveRing.back] for a ring that goes on from the live one; null for a new one. */
    fun back(context: Context): LateRing? = when (late(context)) {
        LateRing.RESTARTED -> LateRing.RESTARTED
        LateRing.AGAIN -> load(context).live?.back
        LateRing.MISSED, null -> null
    }

    /** The ring is on right now; false when it was dismissed in the meantime. */
    fun beat(context: Context): Boolean {
        val prefs = prefs(context)
        if (!prefs.contains(KEY_LIVE_AT)) return false
        prefs.edit().putLong(KEY_LIVE_AT, System.currentTimeMillis()).apply()
        return true
    }

    /** The ring was dismissed: nothing brings it back. */
    fun stopped(context: Context) {
        prefs(context).edit()
            .remove(KEY_LIVE_AT).remove(KEY_LIVE_BOOT).remove(KEY_LIVE_BACK)
            .commit()
    }

    /** The daily alarm rang before the first unlock; [DailyRing.adopt] records it later. */
    fun markLockedFire(context: Context) {
        prefs(context).edit().putLong(KEY_LOCKED_FIRE, System.currentTimeMillis()).commit()
    }

    /** When the daily alarm rang before the first unlock, once; null when it did not. */
    fun takeLockedFire(context: Context): Long? {
        val at = prefs(context).getLong(KEY_LOCKED_FIRE, 0)
        if (at == 0L) return null
        prefs(context).edit().remove(KEY_LOCKED_FIRE).commit()
        return at
    }

    /** Whether the dead ring named [key] ([BypassRules.killKey]) is seen for the first time. */
    fun firstKill(context: Context, key: String): Boolean {
        if (prefs(context).getString(KEY_LAST_KILL, null) == key) return false
        prefs(context).edit().putString(KEY_LAST_KILL, key).commit()
        return true
    }

    /** The morning session's one live deadline ([SessionReRing]), or null. */
    fun reRingAt(context: Context): Long? =
        prefs(context).getLong(KEY_RERING_AT, 0).takeIf { it != 0L }

    fun setReRingAt(context: Context, atMillis: Long?) {
        val edit = prefs(context).edit()
        if (atMillis == null) edit.remove(KEY_RERING_AT) else edit.putLong(KEY_RERING_AT, atMillis)
        edit.commit()
    }

    private fun live(prefs: SharedPreferences): LiveRing? {
        val at = prefs.getLong(KEY_LIVE_AT, 0)
        if (at == 0L) return null
        val back = prefs.getString(KEY_LIVE_BACK, null)
        return LiveRing(at, prefs.getInt(KEY_LIVE_BOOT, 0), LateRing.entries.find { it.name == back })
    }

    private fun prefs(context: Context) = DirectBoot.prefs(context, PREFS)
}
