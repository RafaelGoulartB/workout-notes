package com.workoutnotes.workout_notes.common

import android.app.Activity
import android.os.Build
import android.view.WindowManager.LayoutParams

/** Display a ringing alarm or dose confirmation while the device is locked. */
internal fun Activity.showOverLockScreen() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
        setShowWhenLocked(true)
        setTurnScreenOn(true)
    } else {
        @Suppress("DEPRECATION")
        window.addFlags(LayoutParams.FLAG_SHOW_WHEN_LOCKED or LayoutParams.FLAG_TURN_SCREEN_ON)
    }
    window.addFlags(LayoutParams.FLAG_KEEP_SCREEN_ON)
}
