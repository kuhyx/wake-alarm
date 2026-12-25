package com.kuhy.wake_alarm_sync

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log

/**
 * Foreground service that rings until the alarm is dismissed.
 *
 * Holds a PARTIAL_WAKE_LOCK so the CPU keeps running with the screen off (it
 * does **not** wake the screen — [AlarmActivity]'s turnScreenOn does that), and
 * posts the notification that opens the dismiss screen ([RingNotice]).
 *
 * Nothing else backs this ring up, so it looks after itself: every
 * [BEAT_MS] it writes a sign of life ([RingState.beat]), moves the alarm that
 * would restart it ahead ([RingResume.guard]) and checks that its sound and
 * vibration are still going. Whether it has sound at all is
 * [LiveRing.silent]: after a restart it has none.
 */
class AlarmService : Service() {

    private val handler = Handler(Looper.getMainLooper())
    private val sound by lazy { RingSound(this) }
    private var wakeLock: PowerManager.WakeLock? = null
    private var silent = false

    companion object {
        private const val TAG = "AlarmService"
        private const val BEAT_MS = 15_000L

        /** Vibration: 1s buzz, 1s gap, repeating from index 0. */
        private val VIBRATION_PATTERN = longArrayOf(0, 1000, 1000)

        /**
         * Whether the ring is on, from the moment Android accepts its start.
         * Same process as both activities, so a launch during a ring can
         * route to the dismiss screen instead of the home screen or a
         * session checklist.
         */
        @Volatile
        var running: Boolean = false
            private set

        /** Whether the service got as far as its notification; see [stop]. */
        private var foreground = false

        /**
         * Starts the ring. Safe to call when already ringing — start is
         * idempotent. [silent] null leaves that to [LateRing]: without sound
         * when the ring being brought back was cut off by a restart.
         *
         * Never throws. A start Android refuses is tried again
         * ([RingResume.retry]).
         */
        fun start(context: Context, silent: Boolean? = null) {
            if (!ProductionInstall.allows(context, "ring start")) return
            RingState.begin(context, silent ?: (RingState.late(context) == LateRing.SILENT))
            try {
                context.startForegroundService(Intent(context, AlarmService::class.java))
                running = true
                RingResume.guard(context)
            } catch (e: RuntimeException) {
                Log.w(TAG, "the ring was refused; trying again", e)
                RingResume.retry(context)
            }
        }

        /** Stops the ring and releases every resource it holds. */
        fun stop(context: Context) {
            // Cleared here, not only in onDestroy: stopService is
            // asynchronous, and the session screen that follows a dismiss
            // polls this flag from its first tick -- a stale true would
            // re-ring the alarm it had just silenced.
            running = false
            RingState.stopped(context)
            RingResume.disarm(context)
            // Stopping a service between its start and its notification
            // crashes the app; that start finds the ring gone and stops itself.
            if (foreground) context.stopService(Intent(context, AlarmService::class.java))
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!enterForeground()) {
            running = false
            RingResume.retry(this)
            stopSelf()
            return START_NOT_STICKY
        }
        // Read back rather than passed in: after a kill the system starts the
        // service again with no intent.
        val live = RingState.load(this).live
        if (live == null) {
            Log.i(TAG, "dismissed before it started")
            stopSelf()
            return START_NOT_STICKY
        }
        silent = live.silent
        running = true
        acquireWakeLock()
        if (silent) sound.stop() else sound.start()
        handler.removeCallbacks(beat)
        beat.run()
        // START_STICKY: if the system kills us under memory pressure while the
        // user is still asleep, the alarm comes back rather than going silent.
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        foreground = false
        handler.removeCallbacksAndMessages(null)
        sound.stop()
        vibrator()?.cancel()
        wakeLock?.takeIf { it.isHeld }?.release()
        wakeLock = null
        super.onDestroy()
    }

    private val beat = object : Runnable {
        override fun run() {
            if (!RingState.beat(this@AlarmService)) return
            handler.postDelayed(this, BEAT_MS)
            RingResume.guard(this@AlarmService)
            if (!silent) sound.check()
            vibrate()
        }
    }

    /**
     * Posts the notification; false when Android refuses it.
     *
     * The type must be passed here AND declared on the <service> in the
     * manifest; omitting either is a hard crash at ring time on API 34+.
     * "systemExempted" is the one meant for alarm clocks and, unlike
     * "mediaPlayback", is allowed right after a boot.
     */
    private fun enterForeground(): Boolean {
        val types = listOfNotNull(
            ServiceInfo.FOREGROUND_SERVICE_TYPE_SYSTEM_EXEMPTED
                .takeIf { Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE },
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
        )
        foreground = types.any { type ->
            try {
                startForeground(RingNotice.id(this), RingNotice.build(this), type)
                true
            } catch (e: RuntimeException) {
                Log.w(TAG, "foreground type $type refused", e)
                false
            }
        }
        return foreground
    }

    private fun acquireWakeLock() {
        if (wakeLock != null) return
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = power.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "wake_alarm_sync:ring",
        ).apply { acquire() }
    }

    /** Alarm usage, so Do Not Disturb and a dark screen do not end it. */
    private fun vibrate() {
        val effect = VibrationEffect.createWaveform(VIBRATION_PATTERN, 0)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            vibrator()?.vibrate(
                effect,
                VibrationAttributes.createForUsage(VibrationAttributes.USAGE_ALARM),
            )
        } else {
            @Suppress("DEPRECATION")
            vibrator()?.vibrate(
                effect,
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build(),
            )
        }
    }

    private fun vibrator(): Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)
                ?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
}
