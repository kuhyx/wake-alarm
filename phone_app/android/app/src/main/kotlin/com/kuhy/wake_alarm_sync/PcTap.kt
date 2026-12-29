package com.kuhy.wake_alarm_sync

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.util.Log
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodChannel

/**
 * Lets the PC stand in for a dead session tag, or register a new one, over
 * adb, on a release build.
 *
 * The sender must hold DUMP: the adb shell does, an installed app cannot. The
 * id travels the same road as a real tag, so the leg order and the shower
 * floor still hold, and the ring's own two tags never match it.
 */
class PcTap(private val channel: MethodChannel) : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val slot = intent.getStringExtra("slot") ?: return
        val tag = intent.getStringExtra("tag")
        val word = if (tag == null) "backup:$slot" else "register:$slot:$tag"
        Log.i(TAG, "from the PC: $word")
        channel.invokeMethod("onNfcTag", word)
    }

    /** Listens for as long as [activity] lives. */
    fun register(activity: Activity) {
        ContextCompat.registerReceiver(
            activity,
            this,
            IntentFilter(ACTION),
            android.Manifest.permission.DUMP,
            null,
            ContextCompat.RECEIVER_EXPORTED,
        )
    }

    private companion object {
        const val TAG = "WakeAlarmPcTap"
        const val ACTION = "com.kuhy.wake_alarm_sync.PC_TAP"
    }
}
