package com.workoutnotes.workout_notes.sleep

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.core.net.toUri
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicReference

class SleepMonitorBridge(private val context: Context) :
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {
    companion object {
        const val PERMISSION_REQUEST_CODE = 8451
        const val SCAN_REQUEST_CODE = 8453
        private const val MIN_ALARM_LEAD_MILLIS = 60_000L
        private const val MAX_ALARM_LEAD_MILLIS = 16L * 60L * 60L * 1_000L
    }

    private var activity: Activity? = null
    private var installedSink: ((Map<String, Any?>) -> Unit)? = null
    private val pendingPermission = AtomicReference<MethodChannel.Result?>(null)
    private val pendingScan = AtomicReference<MethodChannel.Result?>(null)
    private val spool by lazy { SleepSessionSpool(context.applicationContext) }
    private val mainHandler = Handler(Looper.getMainLooper())

    // Spool reads, listings and deletions touch the disk (a night's segments
    // can be large), so they run on one sequential worker, in call order, and
    // the reply goes back to the platform thread.
    private val spoolExecutor: ExecutorService = Executors.newSingleThreadExecutor { task ->
        Thread(task, "sleep-spool").apply { isDaemon = true }
    }

    private fun <T> onSpool(work: () -> T, done: (Result<T>) -> Unit) {
        spoolExecutor.execute {
            val outcome = runCatching(work)
            mainHandler.post { done(outcome) }
        }
    }

    fun setUiVisible(visible: Boolean) {
        SleepMonitoringService.setUiVisible(this, visible)
    }

    fun attachActivity(value: Activity) {
        activity = value
    }

    fun detachActivity() {
        activity = null
    }

    fun dispose() {
        activity = null
        SleepMonitoringService.setUiVisible(this, false)
        SleepMonitoringService.clearEventSink(installedSink)
        installedSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getCapabilities" -> result.success(
                mapOf(
                    "supported" to true,
                    "microphone_granted" to microphoneGranted(),
                    "notifications_permission_required" to (Build.VERSION.SDK_INT >= 33),
                    "device_manufacturer" to Build.MANUFACTURER,
                    "device_model" to Build.MODEL,
                    "android_sdk_int" to Build.VERSION.SDK_INT,
                    "android_release" to Build.VERSION.RELEASE,
                    "exact_alarm_granted" to SleepAlarmScheduler.canScheduleExact(context),
                    "full_screen_intent_granted" to
                        SleepAlarmScheduler.canUseFullScreenIntent(context),
                ),
            )
            "getAlarmCapabilities" -> result.success(alarmCapabilities())
            "getState" -> result.success(SleepMonitoringService.currentState(context))
            "getLiveLevel" -> result.success(SleepMonitoringService.liveLevel())
            "requestMicrophonePermission" -> requestMicrophonePermission(result)
            "openCameraSettings" -> {
                val visibleActivity = activity
                if (visibleActivity == null) {
                    result.error("activity_unavailable", "A visible Activity is required", null)
                } else {
                    visibleActivity.startActivity(
                        Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            "package:${visibleActivity.packageName}".toUri(),
                        ),
                    )
                    result.success(true)
                }
            }
            "scanBarcodeForMission" -> scanBarcodeForMission(result)
            "requestExactAlarmPermission" -> {
                val visibleActivity = activity
                if (visibleActivity == null) {
                    result.error("activity_unavailable", "A visible Activity is required", null)
                } else {
                    SleepAlarmScheduler.openExactAlarmSettings(visibleActivity)
                    result.success(SleepAlarmScheduler.canScheduleExact(context))
                }
            }
            "requestFullScreenPermission" -> {
                val visibleActivity = activity
                if (visibleActivity == null) {
                    result.error("activity_unavailable", "A visible Activity is required", null)
                } else {
                    SleepAlarmScheduler.openFullScreenIntentSettings(visibleActivity)
                    result.success(SleepAlarmScheduler.canUseFullScreenIntent(context))
                }
            }
            "startMonitoring" -> startMonitoring(call, result)
            "updateAlarm" -> updateAlarm(call, result)
            "openAlarmScreen" -> openAlarmScreen(result)
            "dismissSnoozedAlarm" -> dismissSnoozedAlarm(result)
            "stopMonitoring" -> result.success(SleepMonitoringService.stopCurrent("user"))
            "discardSession" -> {
                SleepMonitoringService.discardCurrent()
                val id = call.arguments as? String
                onSpool({ if (id != null) spool.delete(id) }) { outcome ->
                    outcome.fold(
                        { result.success(null) },
                        { error -> result.error("delete_failed", error.message, null) },
                    )
                }
            }
            "listPendingSessions" -> onSpool({ spool.listPending() }) { outcome ->
                outcome.fold(
                    { sessions -> result.success(sessions) },
                    { error -> result.error("list_failed", error.message, null) },
                )
            }
            "readSession" -> {
                val id = call.arguments as? String
                if (id == null) result.error("invalid_id", "Missing session id", null)
                else onSpool({ spool.read(id) }) { outcome ->
                    outcome.fold(
                        { session -> result.success(session) },
                        { error -> result.error("read_failed", error.message, null) },
                    )
                }
            }
            "deleteSpool" -> {
                val id = call.arguments as? String
                onSpool({ if (id != null) spool.delete(id) }) { outcome ->
                    outcome.fold(
                        { result.success(null) },
                        { error -> result.error("delete_failed", error.message, null) },
                    )
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun requestMicrophonePermission(result: MethodChannel.Result) {
        if (microphoneGranted()) {
            result.success(true)
            return
        }
        val visibleActivity = activity
        if (visibleActivity == null) {
            result.error("activity_unavailable", "A visible Activity is required", null)
            return
        }
        if (!pendingPermission.compareAndSet(null, result)) {
            result.error("permission_pending", "Permission request already pending", null)
            return
        }
        visibleActivity.requestPermissions(
            arrayOf(Manifest.permission.RECORD_AUDIO),
            PERMISSION_REQUEST_CODE,
        )
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode == PERMISSION_REQUEST_CODE) {
            val result = pendingPermission.getAndSet(null)
            result?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            return true
        }
        return false
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != SCAN_REQUEST_CODE) return false
        val result = pendingScan.getAndSet(null)
        if (result == null) return true
        if (resultCode != BarcodeScannerActivity.RESULT_SUCCESS || data == null) {
            result.success(null)
            return true
        }
        result.success(
            mapOf(
                "hash" to data.getStringExtra("hash"),
                "salt" to data.getStringExtra("salt"),
                "format" to data.getStringExtra(BarcodeScannerActivity.EXTRA_FORMAT),
                "registered_at" to java.time.Instant.now().toString(),
            ),
        )
        return true
    }

    private fun scanBarcodeForMission(result: MethodChannel.Result) {
        val visibleActivity = activity
        if (visibleActivity == null) {
            result.error("activity_unavailable", "A visible Activity is required", null)
            return
        }
        if (!pendingScan.compareAndSet(null, result)) {
            result.error("scan_pending", "A barcode scan is already pending", null)
            return
        }
        visibleActivity.startActivityForResult(
            Intent(visibleActivity, BarcodeScannerActivity::class.java).apply {
                putExtra(BarcodeScannerActivity.EXTRA_ENROLLMENT, true)
            },
            SCAN_REQUEST_CODE,
        )
    }

    private fun startMonitoring(call: MethodCall, result: MethodChannel.Result) {
        if (!microphoneGranted()) {
            result.error("microphone_denied", "Microphone permission denied", null)
            return
        }
        val monitorMode = call.argument<String>(SleepAlarmScheduler.EXTRA_MONITOR_MODE)
            ?: "alarm_without_mission"
        if (monitorMode !in setOf("alarm_without_mission", "alarm_with_mission", "monitoring_only")) {
            result.error("invalid_monitor_mode", "Unsupported monitoring mode", null)
            return
        }
        if (monitorMode != "monitoring_only" && !SleepAlarmScheduler.canScheduleExact(context)) {
            result.error("exact_alarm_denied", "Exact alarm permission denied", null)
            return
        }
        val alarmAt = call.argument<Number>(SleepAlarmScheduler.EXTRA_ALARM_AT)?.toLong()
        val now = System.currentTimeMillis()
        if (monitorMode == "monitoring_only" && alarmAt != null) {
            result.error("invalid_alarm_time", "Monitoring-only sessions cannot have an alarm", null)
            return
        }
        if (monitorMode != "monitoring_only" &&
            (alarmAt == null ||
                alarmAt - now < MIN_ALARM_LEAD_MILLIS ||
                alarmAt - now > MAX_ALARM_LEAD_MILLIS)
        ) {
            result.error("invalid_alarm_time", "Alarm time must be in the future", null)
            return
        }
        val missionType = call.argument<String>(SleepAlarmScheduler.EXTRA_MISSION_TYPE)
        val missionHash = call.argument<String>(SleepAlarmScheduler.EXTRA_MISSION_HASH)
        val missionSalt = call.argument<String>(SleepAlarmScheduler.EXTRA_MISSION_SALT)
        val missionFormat = call.argument<String>(SleepAlarmScheduler.EXTRA_MISSION_FORMAT)
        val maxSnoozes = (call.argument<Int>(SleepAlarmScheduler.EXTRA_MAX_SNOOZES) ?: 3).coerceIn(0, 10)
        val smartWindowMinutes = if (monitorMode == "monitoring_only") 0 else {
            (call.argument<Int>(SleepAlarmScheduler.EXTRA_SMART_WINDOW_MINUTES) ?: 0)
                .coerceIn(0, SleepAlarmScheduler.MAX_SMART_WINDOW_MINUTES)
        }
        val smartThreshold =
            call.argument<Number>(SleepAlarmScheduler.EXTRA_SMART_THRESHOLD)?.toDouble() ?: 0.5
        if (monitorMode == "alarm_with_mission" &&
            (missionType != "barcode" || missionHash.isNullOrBlank() ||
                missionSalt.isNullOrBlank() || missionFormat.isNullOrBlank())
        ) {
            result.error("mission_not_configured", "A valid barcode mission is required", null)
            return
        }
        // The check for a session still in the spool reads the disk: off the platform thread.
        onSpool({ spool.listPending() }) { outcome ->
            val activeSpool = outcome.getOrElse { error ->
                result.error("spool_unavailable", error.message, null)
                return@onSpool
            }.any {
                it["status"] == "starting" || it["status"] == "running" || it["status"] == "stopping"
            }
            if (activeSpool) {
                result.error("already_active", "A monitoring session is already active", null)
                return@onSpool
            }
            val sessionId = UUID.randomUUID().toString()
            try {
                if (monitorMode != "monitoring_only") {
                    SleepAlarmScheduler.schedule(
                        context,
                        alarmAt!!,
                        sessionId,
                        monitorMode,
                        missionType,
                        missionHash,
                        missionSalt,
                        missionFormat,
                        maxSnoozes,
                        smartWindowMinutes = smartWindowMinutes,
                        smartThreshold = smartThreshold,
                    )
                }
                val intent = Intent(context, SleepMonitoringService::class.java).apply {
                    if (alarmAt != null) putExtra(SleepAlarmScheduler.EXTRA_ALARM_AT, alarmAt)
                    putExtra(SleepAlarmScheduler.EXTRA_SESSION_ID, sessionId)
                    putExtra(SleepAlarmScheduler.EXTRA_MONITOR_MODE, monitorMode)
                    putExtra(SleepAlarmScheduler.EXTRA_MISSION_TYPE, missionType)
                    putExtra(SleepAlarmScheduler.EXTRA_MISSION_HASH, missionHash)
                    putExtra(SleepAlarmScheduler.EXTRA_MISSION_SALT, missionSalt)
                    putExtra(SleepAlarmScheduler.EXTRA_MISSION_FORMAT, missionFormat)
                    putExtra(SleepAlarmScheduler.EXTRA_SMART_WINDOW_MINUTES, smartWindowMinutes)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                result.success(
                    SleepMonitoringService.startResponse(
                        context,
                        sessionId,
                        alarmAt ?: 0L,
                        monitorMode,
                    ),
                )
            } catch (error: SecurityException) {
                if (monitorMode != "monitoring_only") SleepAlarmScheduler.cancel(context)
                result.error("exact_alarm_denied", error.message, null)
            } catch (error: Throwable) {
                if (monitorMode != "monitoring_only") SleepAlarmScheduler.cancel(context)
                result.error("alarm_schedule_failed", error.message, null)
            }
        }
    }

    /**
     * Opens the native alarm screen for a ringing alarm or a snoozed one. A
     * snoozed alarm stays silent: its mission can be completed early, and
     * backing out keeps the snooze exactly as it was.
     */
    private fun openAlarmScreen(result: MethodChannel.Result) {
        val snapshot = SleepAlarmScheduler.read(context)
        if (snapshot == null ||
            (snapshot.state != SleepAlarmScheduler.STATE_RINGING && !snapshot.isSnoozed)
        ) {
            result.error("invalid_alarm_state", "No monitored alarm is ringing or snoozed", null)
            return
        }
        val alarmIntent = SleepSnoozeNotification.alarmScreenIntent(context, snapshot.alarmAtMillis)
        val visibleActivity = activity
        if (visibleActivity != null) {
            alarmIntent.flags = alarmIntent.flags and Intent.FLAG_ACTIVITY_NEW_TASK.inv()
            visibleActivity.startActivity(alarmIntent)
        } else {
            context.startActivity(alarmIntent)
        }
        result.success(SleepMonitoringService.currentState(context))
    }

    private fun dismissSnoozedAlarm(result: MethodChannel.Result) {
        val snapshot = SleepAlarmScheduler.dismissSnooze(context)
        if (snapshot == null) {
            result.error("invalid_alarm_state", "No unprotected monitored alarm is snoozing", null)
            return
        }
        SleepMonitoringService.alarmDismissed(context, SleepMonitorSessionDismiss.BUTTON)
        result.success(SleepMonitoringService.currentState(context))
    }

    private fun updateAlarm(call: MethodCall, result: MethodChannel.Result) {
        if (!SleepAlarmScheduler.canScheduleExact(context)) {
            result.error("exact_alarm_denied", "Exact alarm permission denied", null)
            return
        }
        val alarmAt = call.argument<Number>(SleepAlarmScheduler.EXTRA_ALARM_AT)?.toLong()
        val now = System.currentTimeMillis()
        if (alarmAt == null ||
            alarmAt - now < MIN_ALARM_LEAD_MILLIS ||
            alarmAt - now > MAX_ALARM_LEAD_MILLIS
        ) {
            result.error("invalid_alarm_time", "Alarm time must be in the future", null)
            return
        }
        val state = SleepMonitoringService.currentState(context)
        val sessionId = state["session_id"]?.toString()
        if (sessionId.isNullOrBlank() || state["status"] !in setOf("starting", "running")) {
            result.error("not_active", "No active monitoring session", null)
            return
        }
        try {
            val snapshot = SleepAlarmScheduler.read(context)
            if (snapshot == null ||
                snapshot.state != SleepAlarmScheduler.STATE_SCHEDULED ||
                snapshot.monitorMode == "monitoring_only" ||
                state["monitor_mode"]?.toString() == "monitoring_only"
            ) {
                result.error("alarm_not_configured", "This session has no alarm", null)
                return
            }
            SleepAlarmScheduler.schedule(
                context,
                alarmAt,
                sessionId,
                snapshot.monitorMode,
                snapshot.missionType,
                snapshot.missionHash,
                snapshot.missionSalt,
                snapshot.missionFormat,
                snapshot.maxSnoozes,
                snapshot.snoozeCount,
                snapshot.smartWindowMinutes,
                snapshot.smartThreshold,
            )
            result.success(SleepMonitoringService.updateAlarm(alarmAt))
        } catch (error: SecurityException) {
            result.error("exact_alarm_denied", error.message, null)
        } catch (error: Throwable) {
            result.error("alarm_schedule_failed", error.message, null)
        }
    }

    private fun alarmCapabilities(): Map<String, Any?> = mapOf(
        "exact_alarm_granted" to SleepAlarmScheduler.canScheduleExact(context),
        "full_screen_intent_granted" to SleepAlarmScheduler.canUseFullScreenIntent(context),
    )

    private fun microphoneGranted(): Boolean = ContextCompat.checkSelfPermission(
        context,
        Manifest.permission.RECORD_AUDIO,
    ) == PackageManager.PERMISSION_GRANTED

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        val mainHandler = Handler(Looper.getMainLooper())
        val sink: (Map<String, Any?>) -> Unit = { event ->
            mainHandler.post { events?.success(event) }
        }
        installedSink = sink
        SleepMonitoringService.eventSink = sink
        events?.success(SleepMonitoringService.currentState(context))
    }

    override fun onCancel(arguments: Any?) {
        SleepMonitoringService.clearEventSink(installedSink)
        installedSink = null
    }
}
