package com.kuhy.wake_alarm_sync

import android.content.Context
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Handler
import android.os.SystemClock
import android.util.Log

/**
 * How loud the alarm is, and how it gets there.
 *
 * Split out of [AlarmService] for the repo's 250-line cap, along a real seam:
 * the service owns the ring's lifecycle, this owns its loudness.
 *
 * **Two knobs, deliberately not merged.** [raiseStream] fixes the *system
 * stream*, which must be at max or a stream someone left at zero silences the
 * alarm outright. [startRamp] shapes the *player's own gain* within it.
 * Collapsing them into one would trade a gentle start for a silent alarm.
 */
object AlarmVolume {

    private const val TAG = "AlarmVolume"

    /** Player gain the ring starts at: audible in a quiet room, not a jolt. */
    const val RAMP_START_GAIN = 0.04f

    /** Player gain an alarm that started on time climbs to. */
    const val FULL_GAIN = 1f

    /**
     * Player gain a ring that came back after a restart or a late power-on
     * climbs to ([LateRing]): 10 dB under full, about half as loud. Somebody
     * just switched the phone on, so it need not ring with full power.
     */
    const val QUIET_PEAK_GAIN = 0.3f

    /**
     * How long the climb from [RAMP_START_GAIN] to the peak takes.
     *
     * Ten minutes, up from one on 2026-09-16: a minute to full blast is a
     * jolt, not a wake-up, and with the dismiss walk taking a few minutes
     * the whole sequence was done at maximum volume.
     */
    private const val RAMP_DURATION_MS = 600_000L

    /** Gap between gain updates; also how late a [noteActivity] is heard. */
    private const val RAMP_STEP_MS = 500L

    /** How long one sign of the user keeps the ring at [RAMP_START_GAIN]. */
    const val QUIET_HOLD_MS = 15_000L

    /** How long the way back up to the climb takes once the signs stop. */
    const val QUIET_RETURN_MS = 30_000L

    /** Uptime of the last [noteActivity] in this ring, or null for none. */
    private var lastActivityAt: Long? = null

    /**
     * An alarm stream turned down to zero must not silence the alarm.
     *
     * Guarded: setStreamVolume can throw under an active zen rule, and by the
     * time this runs startForeground() has already posted — an exception here
     * would take the whole ring down over a volume bump that is only an
     * improvement, not the mechanism.
     */
    fun raiseStream(context: Context) {
        try {
            val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val max = audio.getStreamMaxVolume(AudioManager.STREAM_ALARM)
            audio.setStreamVolume(AudioManager.STREAM_ALARM, max, 0)
        } catch (e: SecurityException) {
            Log.w(TAG, "could not raise the alarm volume; ringing anyway", e)
        }
    }

    /**
     * The user is walking or answering right now: ring quietly for a while.
     *
     * Quiet is never silent and never lasts: see [gainAt].
     */
    fun noteActivity() {
        lastActivityAt = SystemClock.uptimeMillis()
    }

    /**
     * Player gain [elapsedMs] into the ring, [idleMs] after the last sign of
     * the user (null when there was none), climbing to [peak].
     *
     * The climb is quadratic because perceived loudness is not linear in
     * amplitude: a linear ramp lurches at the start and crawls at the end.
     *
     * Activity hides the climb, it does not restart it. After the hold the
     * gain returns to where the climb would be by now, so shaking the phone
     * once buys [QUIET_HOLD_MS], not another ten quiet minutes.
     */
    fun gainAt(elapsedMs: Long, idleMs: Long?, peak: Float = FULL_GAIN): Float {
        val climb = (elapsedMs.toFloat() / RAMP_DURATION_MS).coerceIn(0f, 1f)
        val back =
            if (idleMs == null) {
                1f
            } else {
                ((idleMs - QUIET_HOLD_MS).toFloat() / QUIET_RETURN_MS).coerceIn(0f, 1f)
            }
        return RAMP_START_GAIN + (peak - RAMP_START_GAIN) * climb * climb * back * back
    }

    /**
     * Keeps the player's gain at [gainAt] for as long as the ring lasts.
     *
     * Waking someone at full blast is not more effective, only harsher.
     * Measured on the Pixel 6a at the old one-minute duration: -28 dB at
     * 3s, -21 dB at 15s, -12 dB at 30s, 0 dB at 62s; the shape is the same,
     * stretched tenfold.
     *
     * [peak] and [player] are re-read every step, so the climb goes on when
     * [RingSound] changes players. Clearing [handler] ends the loop, which
     * [RingSound.stop] does before it releases the player.
     */
    fun startRamp(handler: Handler, peak: () -> Float, player: () -> MediaPlayer?) {
        val startedAt = SystemClock.uptimeMillis()
        lastActivityAt = null
        val step = object : Runnable {
            override fun run() {
                handler.postDelayed(this, RAMP_STEP_MS)
                val live = player() ?: return
                val now = SystemClock.uptimeMillis()
                val gain = gainAt(now - startedAt, lastActivityAt?.let { now - it }, peak())
                runCatching { live.setVolume(gain, gain) }
                    .onFailure { Log.w(TAG, "volume ramp step failed", it) }
            }
        }
        handler.postDelayed(step, RAMP_STEP_MS)
    }
}
