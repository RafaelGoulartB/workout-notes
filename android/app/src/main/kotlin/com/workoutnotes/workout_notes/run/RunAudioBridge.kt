package com.workoutnotes.workout_notes.run

import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** The recording screen and the background voice coach use the same audio checks. */
class RunAudioBridge(private val context: Context) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getCapabilities" -> result.success(
                mapOf(
                    "headset_connected" to context.isHeadsetConnected(),
                    "in_call" to context.isInCall(),
                ),
            )
            else -> result.notImplemented()
        }
    }
}

internal fun Context.isInCall(): Boolean = try {
    when (getSystemService(AudioManager::class.java).mode) {
        AudioManager.MODE_IN_CALL, AudioManager.MODE_IN_COMMUNICATION -> true
        else -> false
    }
} catch (_: RuntimeException) {
    false
}

internal fun Context.isHeadsetConnected(): Boolean = try {
    getSystemService(AudioManager::class.java).getDevices(AudioManager.GET_DEVICES_OUTPUTS).any {
        when (it.type) {
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_HEARING_AID,
            -> true
            AudioDeviceInfo.TYPE_BLE_HEADSET,
            AudioDeviceInfo.TYPE_BLE_SPEAKER,
            -> Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
            else -> false
        }
    }
} catch (_: RuntimeException) {
    false
}
