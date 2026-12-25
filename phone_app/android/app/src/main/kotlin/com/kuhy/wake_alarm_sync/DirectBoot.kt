package com.kuhy.wake_alarm_sync

import android.content.Context
import android.content.SharedPreferences
import android.os.UserManager
import android.provider.Settings

/**
 * The phone between a restart and its first unlock ("direct boot").
 *
 * Until then every normal store is encrypted and reading one throws, so the
 * parts of the ring that have to work after a restart at night keep what they
 * need in device-protected storage ([prefs]) and ask [unlocked] before
 * touching anything else.
 */
object DirectBoot {
    /** Whether the normal stores are readable: the user has unlocked since the restart. */
    fun unlocked(context: Context): Boolean =
        (context.getSystemService(Context.USER_SERVICE) as UserManager).isUserUnlocked

    /** Counts up by one with every restart, so a stored value tells "before" from "since". */
    fun bootCount(context: Context): Int =
        Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, 0)

    /** Preferences that are readable before the first unlock. */
    fun prefs(context: Context, name: String): SharedPreferences =
        context.createDeviceProtectedStorageContext()
            .getSharedPreferences(name, Context.MODE_PRIVATE)
}
