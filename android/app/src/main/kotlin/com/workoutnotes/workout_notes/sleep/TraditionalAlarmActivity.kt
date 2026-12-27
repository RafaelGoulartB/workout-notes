package com.workoutnotes.workout_notes.sleep

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color
import android.os.Bundle
import android.os.UserManager
import android.text.format.DateFormat
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import com.workoutnotes.workout_notes.R
import com.workoutnotes.workout_notes.common.showOverLockScreen
import java.util.Date

class TraditionalAlarmActivity : ComponentActivity() {
    private var id: String? = null
    private var error: String? = null

    // A ringing alarm has to be answered: back does nothing. (A dispatcher
    // callback, because onBackPressed() is not called with predictive back.)
    private val backCallback = object : OnBackPressedCallback(true) {
        override fun handleOnBackPressed() { }
    }

    // The ring ended without this screen (timeout, notification action).
    private val ringEnded = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.getStringExtra(TraditionalAlarmScheduler.EXTRA_ID) == id) {
                finishAndRemoveTask()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        onBackPressedDispatcher.addCallback(this, backCallback)
        ContextCompat.registerReceiver(
            this,
            ringEnded,
            IntentFilter(TraditionalAlarmRingingService.ACTION_RING_ENDED),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        showOverLockScreen()
        id = intent.getStringExtra(TraditionalAlarmScheduler.EXTRA_ID)
        render()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        id = intent.getStringExtra(TraditionalAlarmScheduler.EXTRA_ID)
        error = null
        render()
    }

    override fun onDestroy() {
        unregisterReceiver(ringEnded)
        super.onDestroy()
    }

    private val scanner = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val alarmId = id ?: return@registerForActivityResult
        val raw = result.data?.getStringExtra(BarcodeScannerActivity.EXTRA_RAW_VALUE)
        val format = result.data?.getStringExtra(BarcodeScannerActivity.EXTRA_FORMAT)
        error = when {
            result.resultCode != BarcodeScannerActivity.RESULT_SUCCESS || raw == null || format == null ->
                getString(R.string.traditional_alarm_mission_cancelled)
            !TraditionalAlarmScheduler.verifyMission(this, alarmId, raw, format) ->
                getString(R.string.traditional_alarm_mission_wrong_code)
            else -> {
                TraditionalAlarmRingingService.missionComplete(this, alarmId)
                finishAndRemoveTask()
                return@registerForActivityResult
            }
        }
        render()
    }

    private fun render() {
        val alarmId = id ?: return finish()
        val snapshot = TraditionalAlarmScheduler.read(this, alarmId) ?: return finish()
        if (snapshot.state != "ringing") return finishAndRemoveTask()

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(28), dp(48), dp(28), dp(36))
            setBackgroundColor(Color.rgb(19, 24, 54))
        }
        fun label(value: String, size: Float? = null, color: Int? = null) {
            root.addView(TextView(this).apply {
                text = value
                gravity = Gravity.CENTER
                if (size != null) textSize = size
                if (color != null) setTextColor(color)
            })
        }
        fun action(value: String, height: Int, margin: Int = 0, onClick: () -> Unit) {
            val button = Button(this).apply {
                text = value
                setOnClickListener { onClick() }
            }
            root.addView(button, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(height)).apply {
                topMargin = dp(margin)
            })
        }

        label("⏰", 56f)
        label(getString(R.string.traditional_alarm_wake_title), 26f, Color.WHITE)
        label(DateFormat.getTimeFormat(this).format(Date(snapshot.alarmAtMillis)), 68f, Color.WHITE)
        val body = if (snapshot.requiresMission) R.string.traditional_alarm_mission_body
            else R.string.traditional_alarm_ringing_body
        label(getString(body), 16f, Color.LTGRAY)
        error?.let { label(it, color = Color.rgb(255, 180, 180)) }
        root.addView(View(this), LinearLayout.LayoutParams(1, 0, 1f))

        if (snapshot.snoozeEnabled && snapshot.snoozeCount < snapshot.maxSnoozes) {
            val text = getString(
                R.string.traditional_alarm_snooze_detail,
                snapshot.snoozeMinutes,
                snapshot.snoozeCount + 1,
                snapshot.maxSnoozes,
            )
            action(text, 54) {
                TraditionalAlarmRingingService.snooze(this, alarmId)
                finishAndRemoveTask()
            }
        }
        if (snapshot.requiresMission) {
            action(getString(R.string.traditional_alarm_open_mission), 56, 12, ::openScanner)
        } else {
            action(getString(R.string.traditional_alarm_dismiss), 56, 12) {
                TraditionalAlarmRingingService.dismiss(this, alarmId)
                finishAndRemoveTask()
            }
        }
        setContentView(root)
    }

    private fun openScanner() {
        // The scanner (camera, ML Kit) is not available before the first unlock after a reboot.
        if (!getSystemService(UserManager::class.java).isUserUnlocked) {
            error = getString(R.string.alarm_mission_unlock_required)
            render()
            return
        }
        scanner.launch(Intent(this, BarcodeScannerActivity::class.java))
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()
}
