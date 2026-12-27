package com.workoutnotes.workout_notes.sleep

import android.Manifest
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import androidx.core.content.ContextCompat
import java.time.Instant
import java.time.ZoneId
import java.util.UUID
import kotlin.math.ceil
import kotlin.math.roundToInt

class SleepMonitoringService : Service() {
    companion object {
        private const val MAX_SESSION_MILLIS = 16L * 60L * 60L * 1_000L
        private const val SESSION_FLUSH_INTERVAL_SEGMENTS = 10
        private const val LIVE_WAVEFORM_HOLD_MILLIS = 3_000L
        @Volatile private var activeInstance: SleepMonitoringService? = null
        @Volatile private var lastState: Map<String, Any?>? = null
        @Volatile var eventSink: ((Map<String, Any?>) -> Unit)? = null
        @Volatile var uiVisible: Boolean = false
            private set
        private var visibleOwner: Any? = null
        @Volatile private var lastLiveLevelRequestedElapsed: Long = 0L

        /**
         * Tracks whether [MainActivity] is started/visible. Keyed by owner so
         * an older Activity's teardown never clears a newer Activity's state.
         */
        @Synchronized
        fun setUiVisible(owner: Any, visible: Boolean) {
            if (visible) {
                visibleOwner = owner
                uiVisible = true
                if (eventSink != null) {
                    activeInstance?.publish()
                }
            } else if (visibleOwner === owner) {
                visibleOwner = null
                uiVisible = false
            }
        }

        /** Clears [eventSink] only when it still matches the caller's sink. */
        @Synchronized
        fun clearEventSink(sink: ((Map<String, Any?>) -> Unit)?) {
            if (sink != null && eventSink === sink) {
                eventSink = null
            }
        }

        fun startResponse(
            context: android.content.Context,
            sessionId: String,
            alarmAtMillis: Long,
            monitorMode: String,
        ): Map<String, Any?> {
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.RECORD_AUDIO,
            ) == PackageManager.PERMISSION_GRANTED
            return state(
                context,
                status = "starting",
                microphoneGranted = granted,
            ) + mapOf(
                "session_id" to sessionId,
                "monitor_mode" to monitorMode,
                "alarm_at" to if (alarmAtMillis > 0L) {
                    Instant.ofEpochMilli(alarmAtMillis).toString()
                } else null,
                "mission_status" to if (monitorMode == "alarm_with_mission") "pending" else "unconfigured",
            )
        }

        fun stopCurrent(reason: String): Map<String, Any?> {
            val service = activeInstance
            if (service != null) {
                service.finish(reason, "completed")
                return service.stateMap()
            }
            return lastState ?: mapOf("status" to "idle")
        }

        fun discardCurrent(): Map<String, Any?> {
            val service = activeInstance
            if (service != null) {
                service.finish("user", "discarded")
                return service.stateMap()
            }
            return lastState ?: mapOf("status" to "idle")
        }

        fun updateAlarm(alarmAtMillis: Long): Map<String, Any?> {
            val service = activeInstance ?: return lastState ?: mapOf("status" to "idle")
            service.updateAlarmInternal(alarmAtMillis)
            return service.stateMap()
        }

        fun alarmDismissed(context: android.content.Context, method: String) {
            val service = activeInstance
            service?.markAlarmDismissed(method)
            val snapshot = SleepAlarmScheduler.read(context)
            if (service == null && snapshot != null) {
                try {
                    val spool = SleepSessionSpool(context)
                    val stored = spool.read(snapshot.sessionId)
                    @Suppress("UNCHECKED_CAST")
                    val session: MutableMap<String, Any?> =
                        (stored["session"] as? Map<String, Any?>)?.toMutableMap()
                            ?: mutableMapOf()
                    session["alarm_dismiss_method"] = method
                    session["alarm_dismissed_at"] = Instant.now().toString()
                    session["mission_status"] = "completed"
                    spool.updateSession(session)
                } catch (_: Throwable) {
                    // The spool will still be imported with the completed alarm
                    // state on the next Flutter launch.
                }
            }
            val updated = (lastState ?: mapOf(
                "supported" to true,
                "status" to "completed",
            )) + mapOf(
                "alarm_dismissed" to true,
                "alarm_dismiss_method" to method,
                "alarm_ringing" to false,
                "alarm_snoozing" to false,
                "alarm_state" to SleepAlarmScheduler.STATE_COMPLETED,
                "snooze_count" to (snapshot?.snoozeCount ?: 0),
                "max_snoozes" to (snapshot?.maxSnoozes ?: 0),
                "mission_status" to "completed",
                "session_id" to snapshot?.sessionId,
                "end_reason" to "alarm",
            )
            lastState = updated
            eventSink?.invoke(updated)
        }

        fun publishAlarmRinging(context: android.content.Context) {
            val snapshot = SleepAlarmScheduler.read(context)
            val base = activeInstance?.stateMap() ?: lastState ?: currentState(context)
            val updated = base + mapOf(
                "alarm_ringing" to true,
                "alarm_snoozing" to false,
                "alarm_state" to SleepAlarmScheduler.STATE_RINGING,
                "snooze_count" to (snapshot?.snoozeCount ?: 0),
                "max_snoozes" to (snapshot?.maxSnoozes ?: 0),
                "emergency_taps" to SleepAlarmScheduler.emergencyTaps(context),
                "monitor_mode" to (snapshot?.monitorMode ?: "alarm_without_mission"),
                "mission_status" to if (snapshot?.requiresMission == true) {
                    "pending"
                } else {
                    "unconfigured"
                },
                "alarm_at" to snapshot?.alarmAtMillis?.let {
                    Instant.ofEpochMilli(it).toString()
                },
                "session_id" to snapshot?.sessionId,
                "alarm_dismissed" to false,
                "alarm_dismiss_method" to null,
                "end_reason" to "alarm",
            )
            lastState = updated
            eventSink?.invoke(updated)
        }

        fun publishAlarmSnoozing(context: android.content.Context) {
            val snapshot = SleepAlarmScheduler.read(context) ?: return
            if (snapshot.state != SleepAlarmScheduler.STATE_SCHEDULED ||
                snapshot.snoozeCount <= 0
            ) return
            val base = activeInstance?.stateMap() ?: lastState ?: currentState(context)
            val updated = base + mapOf(
                "alarm_ringing" to false,
                "alarm_snoozing" to true,
                "alarm_state" to snapshot.state,
                "snooze_count" to snapshot.snoozeCount,
                "max_snoozes" to snapshot.maxSnoozes,
                "emergency_taps" to 0,
                "monitor_mode" to snapshot.monitorMode,
                "mission_status" to if (snapshot.requiresMission) "pending" else "unconfigured",
                "alarm_at" to Instant.ofEpochMilli(snapshot.alarmAtMillis).toString(),
                "session_id" to snapshot.sessionId,
                "alarm_dismissed" to false,
                "alarm_dismiss_method" to null,
                "end_reason" to "alarm",
            )
            lastState = updated
            eventSink?.invoke(updated)
        }

        /**
         * Records on the night when (and why) its alarm first rang, before the
         * monitoring stops. Falls back to the spool when the service is gone.
         */
        fun recordAlarmFired(
            context: android.content.Context,
            trigger: String,
            firedAtMillis: Long,
        ) {
            val firedAt = Instant.ofEpochMilli(firedAtMillis).toString()
            val service = activeInstance
            if (service != null) {
                service.markAlarmFired(trigger, firedAt)
                return
            }
            val snapshot = SleepAlarmScheduler.read(context) ?: return
            try {
                val spool = SleepSessionSpool(context)
                val stored = spool.read(snapshot.sessionId)
                @Suppress("UNCHECKED_CAST")
                val session: MutableMap<String, Any?> =
                    (stored["session"] as? Map<String, Any?>)?.toMutableMap() ?: return
                if (session["alarm_fired_at"] != null) return
                session["alarm_fired_at"] = firedAt
                session["alarm_trigger"] = trigger
                spool.updateSession(session)
            } catch (_: Throwable) {
                // No spool left (already imported): nothing to annotate.
            }
        }

        /** Live microphone level while recording; a UI signal, never spooled. */
        fun liveLevel(): Map<String, Any?>? {
            lastLiveLevelRequestedElapsed = SystemClock.elapsedRealtime()
            return activeInstance?.processor?.liveLevel()
        }

        fun currentState(context: android.content.Context): Map<String, Any?> {
            val service = activeInstance
            if (service != null) return service.stateMap()
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.RECORD_AUDIO,
            ) == PackageManager.PERMISSION_GRANTED
            val snapshot = SleepAlarmScheduler.read(context)
            val base = lastState ?: state(context, "idle", granted)
            if (snapshot != null &&
                (snapshot.state == SleepAlarmScheduler.STATE_RINGING ||
                    (snapshot.state == SleepAlarmScheduler.STATE_SCHEDULED &&
                        snapshot.snoozeCount > 0))
            ) {
                return base + mapOf(
                    "session_id" to snapshot.sessionId,
                    "alarm_at" to Instant.ofEpochMilli(snapshot.alarmAtMillis).toString(),
                    "monitor_mode" to snapshot.monitorMode,
                    "mission_status" to if (snapshot.requiresMission) "pending" else "unconfigured",
                    "alarm_ringing" to (snapshot.state == SleepAlarmScheduler.STATE_RINGING),
                    "alarm_snoozing" to (snapshot.state == SleepAlarmScheduler.STATE_SCHEDULED),
                    "alarm_state" to snapshot.state,
                    "snooze_count" to snapshot.snoozeCount,
                    "max_snoozes" to snapshot.maxSnoozes,
                    "alarm_dismissed" to false,
                    "alarm_dismiss_method" to null,
                    "emergency_taps" to SleepAlarmScheduler.emergencyTaps(context),
                    "end_reason" to "alarm",
                )
            }
            return base
        }

        private fun state(
            context: android.content.Context,
            status: String,
            microphoneGranted: Boolean,
        ): Map<String, Any?> = mapOf(
            "supported" to true,
            "microphone_granted" to microphoneGranted,
            "status" to status,
            "updated_at" to Instant.now().toString(),
            "exact_alarm_granted" to SleepAlarmScheduler.canScheduleExact(context),
            "full_screen_intent_granted" to
                SleepAlarmScheduler.canUseFullScreenIntent(context),
        )
    }

    private lateinit var spool: SleepSessionSpool
    private var session: MutableMap<String, Any?>? = null

    // The session map is changed by the capture thread (every window), by
    // the main thread (alarm marks, alarm moves) and by finish(), while
    // spool.updateSession() serializes it. One lock covers every change and
    // the serialization that follows, so a concurrent change can never
    // surface as a ConcurrentModificationException that ends the night's
    // recording. It is never held across processor.stop(), which joins the
    // capture thread.
    private val sessionLock = Any()
    private var processor: AudioSignalProcessor? = null
    private var deviceTracker: SleepDeviceActivityTracker? = null
    private var sessionStartedAtMillis = 0L
    private var sessionStartedElapsedMillis = 0L
    private var wakeLock: PowerManager.WakeLock? = null
    private var finished = false
    @Volatile private var finishing = false
    private var latestSegment: Map<String, Any?>? = null
    private var noiseScore: Double? = null
    private var quietSeconds = 0
    private var noisySeconds = 0
    private var noiseEvents = 0
    private var inNoiseEvent = false
    private var validFractionSum = 0.0
    private var segmentCount = 0
    private var monitorMode = "alarm_without_mission"
    private var missionType: String? = null
    private var missionHash: String? = null
    private var missionSalt: String? = null
    private var missionFormat: String? = null
    private var wakeFilter: SleepWakeFilter? = null
    private var smartWake: SmartWakePolicy? = null
    private var smartWindowMinutes = 0
    @Volatile private var smartFired = false
    private var liveSleepProbability: Double? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate() {
        super.onCreate()
        spool = SleepSessionSpool(this)
        activeInstance = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == SleepMonitorNotification.ACTION_STOP) {
            finish("notification_action", "completed")
            return START_NOT_STICKY
        }
        if (session != null) return START_NOT_STICKY

        // Foreground first: Android requires this immediately for a microphone
        // service, even though AudioRecord is opened only below after permission.
        monitorMode = intent?.getStringExtra(SleepAlarmScheduler.EXTRA_MONITOR_MODE)
            ?: "alarm_without_mission"
        missionType = intent?.getStringExtra(SleepAlarmScheduler.EXTRA_MISSION_TYPE)
        missionHash = intent?.getStringExtra(SleepAlarmScheduler.EXTRA_MISSION_HASH)
        missionSalt = intent?.getStringExtra(SleepAlarmScheduler.EXTRA_MISSION_SALT)
        missionFormat = intent?.getStringExtra(SleepAlarmScheduler.EXTRA_MISSION_FORMAT)
        smartWindowMinutes = intent?.getIntExtra(
            SleepAlarmScheduler.EXTRA_SMART_WINDOW_MINUTES,
            0,
        ) ?: 0
        val startedAt = System.currentTimeMillis()
        sessionStartedAtMillis = startedAt
        sessionStartedElapsedMillis = SystemClock.elapsedRealtime()
        val notification = SleepMonitorNotification.build(this, startedAt, monitorMode)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            startForeground(
                SleepMonitorNotification.NOTIFICATION_ID,
                notification,
                android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
            )
        } else {
            startForeground(SleepMonitorNotification.NOTIFICATION_ID, notification)
        }

        val sessionId = intent?.getStringExtra(SleepAlarmScheduler.EXTRA_SESSION_ID)
            ?: UUID.randomUUID().toString()
        val alarmAtMillis = intent?.getLongExtra(
            SleepAlarmScheduler.EXTRA_ALARM_AT,
            0L,
        ) ?: 0L
        val start = Instant.ofEpochMilli(startedAt)
        val offset = ZoneId.systemDefault().rules.getOffset(start).totalSeconds / 60
        session = mutableMapOf(
            "id" to sessionId,
            "sleep_entry_id" to null,
            "status" to "starting",
            "started_at" to start.toString(),
            "ended_at" to null,
            "alarm_at" to if (alarmAtMillis > 0L) {
                Instant.ofEpochMilli(alarmAtMillis).toString()
            } else {
                null
            },
            "monitor_mode" to monitorMode,
            "mission_type" to missionType,
            "mission_status" to if (monitorMode == "alarm_with_mission") "pending" else "unconfigured",
            "alarm_dismiss_method" to null,
            "alarm_dismissed_at" to null,
            "utc_offset_start_minutes" to offset,
            "utc_offset_end_minutes" to null,
            "sensor_mode" to "audio_bedside",
            "algorithm_version" to "audio-features-v6",
            "battery_start" to batterySnapshot(),
            "time_in_bed_minutes" to null,
            "quiet_minutes" to null,
            "noisy_minutes" to null,
            "estimated_sleep_minutes" to null,
            "noise_event_count" to 0,
            "signal_quality_score" to null,
            "analysis_status" to "pending",
            "stage_algorithm_version" to null,
            "smart_window_minutes" to smartWindowMinutes.takeIf { it > 0 },
            "alarm_fired_at" to null,
            "alarm_trigger" to null,
            "end_reason" to null,
            "created_at" to start.toString(),
        )
        spool.create(session!!)
        wakeFilter = SleepWakeFilter(sessionId)
        smartWake = SleepAlarmScheduler.read(this)
            ?.takeIf { it.sessionId == sessionId && it.hasSmartWindow }
            ?.let { SmartWakePolicy(it.smartThreshold) }
        publish()

        if (!hasMicrophonePermission()) {
            finish("permission_revoked", "failed")
            return START_NOT_STICKY
        }

        try {
            acquireWakeLock()
            deviceTracker = SleepDeviceActivityTracker(this, mainHandler).also { it.start() }
            processor = AudioSignalProcessor(
                sessionId,
                onSegment = ::onSegment,
                onError = { finish("audio_error", "failed") },
                lowLatency = {
                    uiVisible &&
                        SystemClock.elapsedRealtime() - lastLiveLevelRequestedElapsed <
                        LIVE_WAVEFORM_HOLD_MILLIS
                },
            )
            processor?.start()
            synchronized(sessionLock) {
                session!!["status"] = "running"
                spool.updateSession(session!!)
            }
            publish()
        } catch (_: SecurityException) {
            finish(if (hasMicrophonePermission()) "audio_error" else "permission_revoked", "failed")
        } catch (_: Throwable) {
            finish("audio_error", "failed")
        }
        return START_NOT_STICKY
    }

    private fun onSegment(rawSegment: Map<String, Any?>) {
        val current = session ?: return
        if (finished) return
        val deviceActivity = deviceTracker?.snapshot() ?: emptyMap()
        val segment = evaluateWake(rawSegment + deviceActivity)
        val startedMillis = Instant.parse(current["started_at"].toString()).toEpochMilli()
        if (!finishing) {
            if (!hasMicrophonePermission()) {
                finish("permission_revoked", "failed")
                return
            }
            if (sessionNowMillis() - startedMillis >= MAX_SESSION_MILLIS) {
                finish("time_limit", "completed")
                return
            }
        }
        synchronized(sessionLock) {
            latestSegment = segment
            noiseScore = (segment["noise_score"] as? Number)?.toDouble()
            val duration = (segment["duration_seconds"] as? Number)?.toInt() ?: 0
            val classification = segment["classification"]?.toString()
            if (classification == "quiet") quietSeconds += duration
            if (classification == "noise") noisySeconds += duration
            if (classification == "noise" && !inNoiseEvent) noiseEvents++
            inNoiseEvent = classification == "noise"
            validFractionSum += (segment["valid_fraction"] as? Number)?.toDouble() ?: 0.0
            segmentCount++
            current["quiet_minutes"] = (quietSeconds / 60.0).roundToInt()
            current["noisy_minutes"] = (noisySeconds / 60.0).roundToInt()
            current["noise_event_count"] = noiseEvents
            current["signal_quality_score"] =
                if (segmentCount == 0) 0.0 else validFractionSum / segmentCount
            current["time_in_bed_minutes"] =
                ((sessionNowMillis() - startedMillis) / 60_000.0).roundToInt()
            spool.appendSegment(segment)
            // Segments are durably appended every 30 s; flush session.json on
            // periodic checkpoints (and on lifecycle/alarm updates) to cut
            // atomic temp-file flash churn by ~90% overnight.
            if (segmentCount % SESSION_FLUSH_INTERVAL_SEGMENTS == 0) {
                spool.updateSession(current)
            }
        }
        // Skip Binder permission checks, map allocation and Dart isolate wakes
        // every 30 s while the app is paused/screen-off overnight.
        if (uiVisible && eventSink != null) publish()
    }

    /**
     * Runs the native sleep/wake filter on the window, keeps its probability
     * with the segment (diagnostics) and, inside a smart alarm window, asks
     * [SmartWakePolicy] whether to ring now.
     */
    private fun evaluateWake(segment: Map<String, Any?>): Map<String, Any?> {
        val filter = wakeFilter ?: return segment
        val decision = try {
            filter.add(segment)
        } catch (_: Throwable) {
            return segment
        }
        liveSleepProbability = decision.sleepProbability
        val policy = smartWake
        if (policy != null && !smartFired && !finishing) {
            val snapshot = SleepAlarmScheduler.read(this)
            val seconds = (segment["duration_seconds"] as? Number)?.toInt() ?: 0
            if (snapshot != null &&
                snapshot.sessionId == session?.get("id") &&
                snapshot.hasSmartWindow &&
                snapshot.state == SleepAlarmScheduler.STATE_SCHEDULED &&
                snapshot.snoozeCount == 0
            ) {
                val trigger = policy.onWindow(
                    decision,
                    seconds,
                    System.currentTimeMillis(),
                    snapshot.smartWindowStartMillis,
                    snapshot.alarmAtMillis,
                )
                if (trigger != null) {
                    smartFired = true
                    val deadline = snapshot.alarmAtMillis
                    // Off the capture thread: ringing stops this recording,
                    // which joins that thread.
                    // A refused early ring is not retried: the deadline,
                    // still armed, rings as usual.
                    mainHandler.post {
                        SleepAlarmScheduler.fireEarly(applicationContext, deadline, trigger)
                    }
                }
            }
        }
        return segment + ("live_sleep_probability" to decision.sleepProbability)
    }

    @Synchronized
    private fun finish(reason: String, finalStatus: String) {
        if (finished || finishing) return
        finishing = true
        val current = session
        if (current != null && finalStatus == "completed") {
            synchronized(sessionLock) {
                current["status"] = "stopping"
                spool.updateSession(current)
            }
            publish()
        }
        if (current != null) {
            // stop() emits the final partial window. Keep onSegment enabled
            // until this returns so the last seconds are durably spooled.
            try { processor?.stop() } catch (_: Throwable) {}
            processor = null
            synchronized(sessionLock) {
                val endedMillis = sessionNowMillis()
                val ended = Instant.ofEpochMilli(endedMillis)
                val elapsedMillis =
                    endedMillis - Instant.parse(current["started_at"].toString()).toEpochMilli()
                val completedWithoutData =
                    finalStatus == "completed" &&
                    segmentCount == 0 &&
                    elapsedMillis >= AudioSignalProcessor.NO_DATA_TIMEOUT_MILLIS
                current["status"] = if (completedWithoutData) "failed" else finalStatus
                current["ended_at"] = ended.toString()
                current["battery_end"] = batterySnapshot()
                current["end_reason"] = if (completedWithoutData) "no_audio_data" else reason
                current["time_in_bed_minutes"] = if (elapsedMillis <= 0) {
                    0
                } else {
                    ceil(elapsedMillis / 60_000.0).toInt()
                }
                current["quiet_minutes"] = (quietSeconds / 60.0).roundToInt()
                current["noisy_minutes"] = (noisySeconds / 60.0).roundToInt()
                current["noise_event_count"] = noiseEvents
                current["signal_quality_score"] =
                    if (segmentCount == 0) 0.0 else validFractionSum / segmentCount
                val endOffset = ZoneId.systemDefault().rules.getOffset(ended).totalSeconds / 60
                current["utc_offset_end_minutes"] = endOffset
                spool.updateSession(current)
            }
        }
        finished = true
        finishing = false
        if (
            (reason == "user" ||
                reason == "notification_action" ||
                finalStatus == "discarded") &&
                monitorMode != "alarm_with_mission"
        ) {
            SleepAlarmScheduler.cancel(this)
        }
        releaseResources()
        publish()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun releaseResources() {
        processor = null
        deviceTracker?.stop()
        deviceTracker = null
        wakeLock?.let { lock ->
            if (lock.isHeld) lock.release()
        }
        wakeLock = null
        activeInstance = null
        lastState = session?.let { stateMap() }
    }

    // Two reads per session, no polling or extra wakeups. Diagnostic only.
    private fun sessionNowMillis() = sessionStartedAtMillis +
        SystemClock.elapsedRealtime() - sessionStartedElapsedMillis

    private fun batterySnapshot(): Map<String, Any?> = try {
        val battery = getSystemService(BATTERY_SERVICE) as BatteryManager
        mapOf(
            "percent" to battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY),
            "charge_uah" to battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER),
            "charging" to battery.isCharging,
        )
    } catch (_: Throwable) { emptyMap() }

    private fun acquireWakeLock() {
        // Never orphan a previous lock if this is ever called twice.
        wakeLock?.let { if (it.isHeld) it.release() }
        val manager = getSystemService(POWER_SERVICE) as PowerManager
        wakeLock = manager.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "WorkoutNotes:SleepMonitoring",
        ).apply {
            setReferenceCounted(false)
            acquire(MAX_SESSION_MILLIS)
        }
    }

    private fun hasMicrophonePermission(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED

    private fun stateMap(): Map<String, Any?> {
        // A copy taken under the session lock: other threads keep changing the map.
        val copy = synchronized(sessionLock) { session?.toMap() }
        return mapOf(
            "supported" to true,
            "microphone_granted" to hasMicrophonePermission(),
            "status" to (copy?.get("status") ?: "idle"),
            "session_id" to copy?.get("id"),
            "started_at" to copy?.get("started_at"),
            "updated_at" to Instant.now().toString(),
            "alarm_at" to copy?.get("alarm_at"),
            "smart_window_minutes" to smartWindowMinutes,
            "live_sleep_probability" to liveSleepProbability,
            "monitor_mode" to (copy?.get("monitor_mode") ?: monitorMode),
            "mission_status" to (copy?.get("mission_status") ?: "unconfigured"),
            "alarm_ringing" to false,
            "emergency_taps" to 0,
            "alarm_dismiss_method" to copy?.get("alarm_dismiss_method"),
            "exact_alarm_granted" to SleepAlarmScheduler.canScheduleExact(this),
            "full_screen_intent_granted" to SleepAlarmScheduler.canUseFullScreenIntent(this),
            "alarm_dismissed" to false,
            "latest_segment" to latestSegment,
            "current_noise_score" to noiseScore,
            "end_reason" to copy?.get("end_reason"),
            "error_code" to if (copy?.get("status") == "failed") {
                copy["end_reason"]
            } else {
                null
            },
        )
    }

    @Synchronized
    private fun updateAlarmInternal(alarmAtMillis: Long) {
        val current = session ?: return
        if (finished || finishing) return
        synchronized(sessionLock) {
            current["alarm_at"] = Instant.ofEpochMilli(alarmAtMillis).toString()
            spool.updateSession(current)
        }
        publish()
    }

    private fun publish() {
        val map = stateMap()
        lastState = map
        eventSink?.invoke(map)
    }

    private fun markAlarmFired(trigger: String, firedAt: String) {
        val current = session ?: return
        synchronized(sessionLock) {
            if (current["alarm_fired_at"] != null) return
            current["alarm_fired_at"] = firedAt
            current["alarm_trigger"] = trigger
            spool.updateSession(current)
        }
    }

    private fun markAlarmDismissed(method: String) {
        val current = session ?: return
        synchronized(sessionLock) {
            current["alarm_dismiss_method"] = method
            current["alarm_dismissed_at"] = Instant.now().toString()
            current["mission_status"] = "completed"
            spool.updateSession(current)
        }
    }

    override fun onDestroy() {
        if (!finished && session != null) finish("service_destroyed", "interrupted")
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
