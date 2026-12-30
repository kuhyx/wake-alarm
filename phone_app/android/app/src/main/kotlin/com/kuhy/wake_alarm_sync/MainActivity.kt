package com.kuhy.wake_alarm_sync

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The normal app entry point (the time picker).
 *
 * Registers the same alarm channel as [AlarmActivity] so the picker can arm,
 * cancel and re-arm without going through the ring screen.
 */
class MainActivity : FlutterActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A ring that fired, went undismissed and is not sounding was killed
        // (force stop, a pause that got through): a bypass, and within
        // minutes it rings again.
        Bypass.checkOnLaunch(this)
        if (resumeMorning()) return
        requestAlarmPermissions()
    }

    /**
     * Steps aside into [AlarmActivity] while the morning is live: a ring is
     * sounding, or today's session is still on a leg.
     *
     * Decided here, natively, before any Dart runs: the home screen must
     * never come up mid-session (a home gesture used to be a way out with
     * no way back, 2026-09-17), and the permission prompt above must never
     * appear over a ring. Checked on resume as well as create -- this
     * activity is `singleTop`, and a warm instance brought back from the
     * launcher never re-runs onCreate.
     */
    private fun resumeMorning(): Boolean {
        if (!AlarmService.running && !SessionNotice.isLiveToday(this)) return false
        startActivity(SessionNotice.resumeIntent(this))
        finishAndRemoveTask()
        return true
    }

    /**
     * Asks for the two runtime permissions the alarm cannot work without.
     *
     * POST_NOTIFICATIONS (API 33+): without the grant the app sits at
     * importance=NONE, the full-screen intent is rejected before it is even
     * considered, and the alarm rings with no dismiss screen. Measured on the
     * API 36 AVD, where a freshly installed app is blocked by default.
     *
     * ACTIVITY_RECOGNITION (API 29+): TYPE_STEP_COUNTER delivers nothing
     * without it, so the steps fallback would report "sensor unavailable"
     * forever. That matters because a room proof that can never be satisfied
     * makes the alarm undismissable, not merely degraded.
     *
     * ACCESS_FINE_LOCATION (API 23+): without it the connected Wi-Fi's BSSID
     * comes back redacted and every provider is silent, so HomePresence can
     * never answer. Unreadable means away, so a missing grant would drop the
     * strict tag stages at home too. This is the ONLY place it is asked for:
     * a permission dialog must never appear over a ringing alarm.
     */
    private fun requestAlarmPermissions() {
        val wanted = arrayOf(
            Manifest.permission.POST_NOTIFICATIONS,
            Manifest.permission.ACTIVITY_RECOGNITION,
            Manifest.permission.ACCESS_FINE_LOCATION,
        )
        val missing = wanted.filter {
            ContextCompat.checkSelfPermission(this, it) !=
                PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) return
        ActivityCompat.requestPermissions(
            this,
            missing.toTypedArray(),
            NOTIFICATION_REQUEST_CODE,
        )
    }

    /** Kept so NFC reader mode can push tag ids back to the Settings screen. */
    private var alarmChannel: MethodChannel? = null

    /** True while Settings is waiting for a tag to register. */
    private var registeringTag = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AlarmChannel.register(this, flutterEngine)
        CodeCamera.register(this, flutterEngine)
        val channel = AlarmActivity.channel(flutterEngine)
        alarmChannel = channel
        // Registration needs an Activity for reader mode, which the shared
        // channel handler cannot supply — it holds applicationContext.
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startTagRegistration" -> {
                    registeringTag = NfcReader.start(this, channel)
                    result.success(registeringTag)
                }
                // Finishes the picker after starting a test ring, so it
                // cannot sit on top of AlarmActivity — that pause used to
                // tear NFC reader mode down for the whole ring.
                "ringNow" -> {
                    AlarmChannel.handleCall(applicationContext, call, result)
                    // An unlocked, in-use device downgrades the full-screen
                    // intent to a heads-up notification (appops logs a
                    // rejectTime), so the ring screen would never appear on
                    // its own during a hardware test. Launch it directly and
                    // step out of the way: leaving the picker in front pauses
                    // AlarmActivity, which used to kill NFC reader mode.
                    startActivity(
                        Intent(this, AlarmActivity::class.java).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        },
                    )
                    finishAndRemoveTask()
                }
                "stopTagRegistration" -> {
                    registeringTag = false
                    NfcReader.stop(this)
                    result.success(null)
                }
                else -> AlarmChannel.handleCall(applicationContext, call, result)
            }
        }
    }

    override fun onPause() {
        if (registeringTag) NfcReader.stop(this)
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        if (resumeMorning()) return
        if (registeringTag) alarmChannel?.let { NfcReader.start(this, it) }
    }

    private companion object {
        /** Request code for the notification permission prompt. */
        const val NOTIFICATION_REQUEST_CODE = 2001
    }
}
