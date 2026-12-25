package com.kuhy.wake_alarm_sync

import android.app.Activity
import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextClock
import android.widget.TextView

/**
 * The ring screen between a restart and the first unlock. The real one
 * ([AlarmActivity]) needs stores that are still encrypted, so this shows the
 * time, asks for the unlock and hands over the moment it happens.
 */
class LockedRingActivity : Activity() {

    private val onUnlock = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = handOver()
    }
    private var listening = false
    private val handler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setShowWhenLocked(true)
        setTurnScreenOn(true)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setContentView(content())
        // A system broadcast; no other app can send it.
        registerReceiver(onUnlock, IntentFilter(Intent.ACTION_USER_UNLOCKED))
        listening = true
    }

    override fun onResume() {
        super.onResume()
        if (DirectBoot.unlocked(this)) {
            handOver()
            return
        }
        askUnlock()
        // Asked while the lock screen is still making way for this one, it is
        // dropped without a word, so once more when that is over.
        handler.postDelayed({ askUnlock() }, ASK_AGAIN_MS)
    }

    override fun onPause() {
        handler.removeCallbacksAndMessages(null)
        super.onPause()
    }

    override fun onDestroy() {
        if (listening) unregisterReceiver(onUnlock)
        super.onDestroy()
    }

    /** The alarm goes on, so back does nothing here either. */
    @Suppress("MissingSuperCall", "OVERRIDE_DEPRECATION")
    override fun onBackPressed() = Unit

    /** Brings up the PIN pad. */
    private fun askUnlock() {
        (getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager)
            .requestDismissKeyguard(this, null)
    }

    private fun handOver() {
        if (isFinishing) return
        if (AlarmService.running) {
            startActivity(
                Intent(this, AlarmActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        }
        finishAndRemoveTask()
    }

    private fun content() = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER
        // The whole screen: whoever closed the PIN pad needs a way back to it.
        setOnClickListener { askUnlock() }
        addView(
            TextClock(context).apply {
                format12Hour = "HH:mm"
                format24Hour = "HH:mm"
                gravity = Gravity.CENTER
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 72f)
            },
        )
        addView(
            TextView(context).apply {
                text = RingNotice.UNLOCK_TEXT
                gravity = Gravity.CENTER
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
            },
        )
    }

    private companion object {
        const val ASK_AGAIN_MS = 1_000L
    }
}
