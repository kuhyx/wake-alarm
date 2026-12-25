package com.kuhy.wake_alarm_sync

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import java.io.IOException

/**
 * The sound of the ring, which has to come out whatever is wrong with the
 * chosen alarm tone.
 *
 * The phone's alarm tone first, then its ringtone, then the beep inside this
 * app: a deleted file, a missing setting or a player that dies moves on to
 * the next one, and after the last it starts over.
 */
class RingSound(private val context: Context) {

    private val handler = Handler(Looper.getMainLooper())
    private var player: MediaPlayer? = null
    private var on = false
    private var peak = AlarmVolume.FULL_GAIN

    /**
     * The sound starts almost silent and climbs, [quiet] only part of the way;
     * see [AlarmVolume].
     */
    fun start(quiet: Boolean) {
        peak = if (quiet) AlarmVolume.QUIET_PEAK_GAIN else AlarmVolume.FULL_GAIN
        if (on) return
        on = true
        AlarmVolume.raiseStream(context)
        play(0)
        AlarmVolume.startRamp(handler, { peak }) { player }
    }

    fun stop() {
        on = false
        // Before releasing the player: a queued step that runs afterwards
        // would touch a released MediaPlayer.
        handler.removeCallbacksAndMessages(null)
        release()
    }

    /** Starts over when the sound should be on and nothing is playing. */
    fun check() {
        val playing = player?.let { runCatching { it.isPlaying }.getOrDefault(false) } ?: false
        if (!on || playing) return
        Log.w(TAG, "the alarm sound died; starting it again")
        play(0)
    }

    private fun sources(): List<Uri> = listOfNotNull(
        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
        Uri.parse("android.resource://${context.packageName}/raw/ring_fallback"),
    )

    private fun play(index: Int) {
        release()
        handler.removeCallbacks(retry)
        val source = sources().getOrNull(index)
        if (source == null) {
            handler.postDelayed(retry, RETRY_MS)
            return
        }
        val next = MediaPlayer()
        try {
            // USAGE_ALARM maps to STREAM_ALARM, which is what ignores DND and
            // silent mode. Never USAGE_MEDIA here — it would be muted exactly
            // when the alarm matters most.
            next.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            next.setDataSource(context, source)
            next.isLooping = true
            next.setOnErrorListener { failed, what, extra ->
                Log.w(TAG, "$source broke off ($what, $extra)")
                if (failed === player) play(index + 1)
                true
            }
            next.prepare()
            // The stream is at its maximum, so a stream muted to zero cannot
            // silence the alarm -- it is the player's own gain that climbs.
            next.setVolume(AlarmVolume.RAMP_START_GAIN, AlarmVolume.RAMP_START_GAIN)
            next.start()
            player = next
        } catch (e: IOException) {
            skip(next, source, index, e)
        } catch (e: RuntimeException) {
            skip(next, source, index, e)
        }
    }

    private val retry = Runnable { play(0) }

    private fun skip(failed: MediaPlayer, source: Uri, index: Int, why: Exception) {
        Log.w(TAG, "$source does not play", why)
        failed.release()
        play(index + 1)
    }

    private fun release() {
        player?.release()
        player = null
    }

    private companion object {
        const val TAG = "WakeAlarmSound"

        /** Pause before the tones are tried again from the first. */
        const val RETRY_MS = 3_000L
    }
}
