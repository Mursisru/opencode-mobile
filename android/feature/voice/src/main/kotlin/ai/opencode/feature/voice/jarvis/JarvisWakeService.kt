package ai.opencode.feature.voice.jarvis

import ai.opencode.core.log.AppLog
import ai.opencode.feature.voice.R
import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import java.io.File
import java.io.FileOutputStream
import java.util.zip.ZipInputStream
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import org.vosk.LibVosk
import org.vosk.LogLevel
import org.vosk.Model
import org.vosk.Recognizer

/**
 * Always-on (while the app runs) wake-word listener: a local Vosk model hears "Джарвис" and
 * brings the app forward with a Jarvis call request. Audio never leaves the phone before the
 * wake word. The microphone is released while a call is live ([JarvisWakeControl]).
 */
class JarvisWakeService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var job: Job? = null
    @Volatile private var stopRequested = false
    @Volatile private var micEnabled = true
    private var model: Model? = null
    private var record: AudioRecord? = null
    private var recognizer: Recognizer? = null
    private var lastTriggerAt = 0L

    private val debuggable: Boolean
        get() = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0

    override fun onCreate() {
        super.onCreate()
        micEnabled = isMicEnabled(this)
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            AppLog.voice.notice { "Jarvis wake skipped: microphone permission missing" }
            stopSelf()
            return
        }
        try {
            createChannel()
            val notification = buildNotification()
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            AppLog.voice.notice { "Jarvis wake service started" }
        } catch (error: Exception) {
            AppLog.voice.error { "Jarvis wake foreground failed: ${error.javaClass.simpleName}" }
            stopSelf()
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_MIC_OFF -> {
                micEnabled = false
                persistMicEnabled(false)
                AppLog.voice.notice { "Jarvis wake microphone turned off from notification" }
                updateNotification()
                return START_NOT_STICKY
            }
            ACTION_MIC_ON -> {
                micEnabled = true
                persistMicEnabled(true)
                AppLog.voice.notice { "Jarvis wake microphone turned on from notification" }
                updateNotification()
            }
        }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (job?.isActive != true) {
            stopRequested = false
            job = scope.launch { runWakeLoop() }
        }
        return START_NOT_STICKY
    }

    private fun persistMicEnabled(enabled: Boolean) {
        getSharedPreferences(PREFS, MODE_PRIVATE).edit().putBoolean(KEY_WAKE_MIC, enabled).apply()
    }

    override fun onDestroy() {
        stopRequested = true
        job?.cancel()
        scope.cancel()
        releaseInput()
        runCatching { model?.close() }
        model = null
        AppLog.voice.notice { "Jarvis wake service stopped" }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private suspend fun runWakeLoop() {
        var pausedLogged = false
        var micPausedLogged = false
        runCatching { LibVosk.setLogLevel(LogLevel.WARNINGS) }
        while (scope.isActive && !stopRequested) {
            try {
                if (!micEnabled) {
                    releaseInput()
                    if (!micPausedLogged) {
                        micPausedLogged = true
                        AppLog.voice.notice { "Jarvis wake listening paused (microphone off)" }
                    }
                    delay(200)
                    continue
                }
                if (micPausedLogged) {
                    micPausedLogged = false
                    AppLog.voice.notice { "Jarvis wake listening resumed (microphone on)" }
                }
                if (JarvisWakeControl.callActive) {
                    releaseInput()
                    if (!pausedLogged) {
                        pausedLogged = true
                        AppLog.voice.notice { "Jarvis wake paused for call" }
                    }
                    delay(200)
                    continue
                }
                if (pausedLogged) {
                    pausedLogged = false
                    AppLog.voice.notice { "Jarvis wake resumed" }
                }
                val loaded = model ?: Model(ensureModelDir().absolutePath).also {
                    model = it
                    AppLog.voice.notice { "Jarvis wake model ready" }
                }
                if (debuggable && feedDebugFileIfPresent(loaded)) continue
                val rec = openRecord()
                if (rec == null) {
                    AppLog.voice.error { "Jarvis wake microphone unavailable" }
                    delay(2000)
                    continue
                }
                val recog = Recognizer(loaded, SAMPLE_RATE.toFloat())
                recognizer = recog
                val buffer = ByteArray(CHUNK_BYTES)
                var ticks = 0
                try {
                    AppLog.voice.notice { "Jarvis wake listening" }
                    while (scope.isActive && !stopRequested && micEnabled && !JarvisWakeControl.callActive) {
                        // Debug-only: pick up a pushed test clip without restarting the service.
                        if (debuggable && ++ticks % 10 == 0 && File(filesDir, DEBUG_PCM).isFile) break
                        val read = rec.read(buffer, 0, buffer.size, AudioRecord.READ_BLOCKING)
                        if (read <= 0) {
                            if (read < 0) break
                            continue
                        }
                        val final = recog.acceptWaveForm(buffer, read)
                        val text = JarvisWakeDetector.extractText(if (final) recog.getResult() else recog.getPartialResult())
                        if (text.isNotEmpty() && JarvisWakeDetector.hearsWake(text) && allowTrigger()) {
                            AppLog.voice.notice { "Jarvis wake word detected" }
                            triggerWake()
                            runCatching { recog.reset() }
                        }
                    }
                } finally {
                    releaseRecognizer(recog)
                    releaseRecord(rec)
                }
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (error: Exception) {
                AppLog.voice.error { "Jarvis wake error: ${error.javaClass.simpleName}: ${error.message?.take(90)}" }
                releaseInput()
                delay(2500)
            }
        }
    }

    private fun allowTrigger(): Boolean {
        val now = SystemClock.elapsedRealtime()
        if (now - lastTriggerAt < TRIGGER_COOLDOWN_MS) return false
        lastTriggerAt = now
        return true
    }

    private fun triggerWake() {
        runCatching {
            val vibrator = if (Build.VERSION.SDK_INT >= 31) {
                getSystemService(VibratorManager::class.java)?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                getSystemService(Vibrator::class.java)
            }
            if (Build.VERSION.SDK_INT >= 26) {
                vibrator?.vibrate(VibrationEffect.createOneShot(35, VibrationEffect.DEFAULT_AMPLITUDE))
            } else {
                @Suppress("DEPRECATION")
                vibrator?.vibrate(35)
            }
        }
        val launch = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            action = ACTION_JARVIS_WAKE
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        if (launch == null) {
            AppLog.voice.error { "Jarvis wake launch intent unavailable" }
            return
        }
        runCatching { startActivity(launch) }.onFailure {
            AppLog.voice.error { "Jarvis wake launch failed: ${it.javaClass.simpleName}" }
        }
    }

    /** Debug-only: feed a pushed PCM16 file through Vosk when the emulator microphone is silent. */
    private suspend fun feedDebugFileIfPresent(loaded: Model): Boolean {
        val file = File(filesDir, DEBUG_PCM)
        if (!file.isFile) return false
        val bytes = runCatching { file.readBytes() }.getOrNull()
        if (bytes == null || bytes.isEmpty()) {
            runCatching { file.delete() }
            return false
        }
        AppLog.voice.notice { "Jarvis wake debug feed bytes=${bytes.size}" }
        val recog = Recognizer(loaded, SAMPLE_RATE.toFloat())
        recognizer = recog
        var detected = false
        var offset = 0
        try {
            while (offset < bytes.size && scope.isActive && !stopRequested && micEnabled) {
                val count = minOf(CHUNK_BYTES, bytes.size - offset)
                val chunk = bytes.copyOfRange(offset, offset + count)
                offset += count
                val final = recog.acceptWaveForm(chunk, count)
                val text = JarvisWakeDetector.extractText(if (final) recog.getResult() else recog.getPartialResult())
                if (text.isNotEmpty() && JarvisWakeDetector.hearsWake(text) && allowTrigger()) {
                    AppLog.voice.notice { "Jarvis wake debug detected" }
                    triggerWake()
                    detected = true
                    break
                }
                delay(100)
            }
        } finally {
            releaseRecognizer(recog)
        }
        if (detected || offset >= bytes.size) {
            runCatching { file.renameTo(File(filesDir, "$DEBUG_PCM.done")) }
        }
        return true
    }

    private fun ensureModelDir(): File {
        val root = File(filesDir, "jarvis-vosk")
        val modelDir = File(root, MODEL_DIR)
        if (File(modelDir, "conf/model.conf").isFile && File(modelDir, "am/final.mdl").isFile) return modelDir
        AppLog.voice.notice { "Jarvis wake unpacking model" }
        if (root.exists()) root.deleteRecursively()
        root.mkdirs()
        assets.open(MODEL_ASSET).use { input ->
            ZipInputStream(input.buffered()).use { zip ->
                val base = root.canonicalFile
                while (true) {
                    val entry = zip.nextEntry ?: break
                    val target = File(root, entry.name).canonicalFile
                    if (target != base && !target.path.startsWith(base.path + File.separator)) continue
                    if (entry.isDirectory) {
                        target.mkdirs()
                    } else {
                        target.parentFile?.mkdirs()
                        FileOutputStream(target).use { out -> zip.copyTo(out) }
                    }
                }
            }
        }
        AppLog.voice.notice { "Jarvis wake model unpacked" }
        return modelDir
    }

    private fun openRecord(): AudioRecord? {
        val minBuffer = AudioRecord.getMinBufferSize(SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val bufferBytes = maxOf(minBuffer, CHUNK_BYTES * 8)
        val rec = runCatching {
            AudioRecord.Builder()
                .setAudioSource(MediaRecorder.AudioSource.VOICE_RECOGNITION)
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(SAMPLE_RATE)
                        .setChannelMask(AudioFormat.CHANNEL_IN_MONO)
                        .build(),
                )
                .setBufferSizeInBytes(bufferBytes)
                .build()
        }.getOrNull() ?: return null
        if (rec.state != AudioRecord.STATE_INITIALIZED) {
            runCatching { rec.release() }
            return null
        }
        runCatching { rec.startRecording() }.onFailure {
            runCatching { rec.release() }
            return null
        }
        if (rec.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
            runCatching { rec.release() }
            return null
        }
        record = rec
        return rec
    }

    private fun releaseRecognizer(recog: Recognizer) {
        if (recognizer === recog) recognizer = null
        runCatching { recog.close() }
    }

    private fun releaseRecord(rec: AudioRecord) {
        if (record === rec) record = null
        runCatching { rec.stop() }
        runCatching { rec.release() }
    }

    private fun releaseInput() {
        val rec = record
        record = null
        if (rec != null) {
            runCatching { rec.stop() }
            runCatching { rec.release() }
        }
        val recog = recognizer
        recognizer = null
        runCatching { recog?.close() }
    }

    private fun createChannel() {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, getString(R.string.voice_jarvis_wake_channel), NotificationManager.IMPORTANCE_LOW).apply {
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
            },
        )
    }

    private fun updateNotification() {
        runCatching { getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, buildNotification()) }
    }

    private fun actionPending(action: String, requestCode: Int): PendingIntent =
        PendingIntent.getService(
            this,
            requestCode,
            Intent(this, JarvisWakeService::class.java).setAction(action),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    private fun buildNotification(): Notification {
        val open = packageManager.getLaunchIntentForPackage(packageName)?.let { intent ->
            PendingIntent.getActivity(
                this,
                0,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val micOff = !micEnabled
        val builder = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_voice_call_notification)
            .setContentTitle(getString(if (micOff) R.string.voice_jarvis_wake_mic_off_title else R.string.voice_jarvis_wake_title))
            .setContentText(getString(if (micOff) R.string.voice_jarvis_wake_mic_off_text else R.string.voice_jarvis_wake_text))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_SERVICE)
            .addAction(
                Notification.Action.Builder(
                    null,
                    getString(if (micOff) R.string.voice_jarvis_wake_mic_on else R.string.voice_jarvis_wake_mic_off),
                    actionPending(if (micOff) ACTION_MIC_ON else ACTION_MIC_OFF, if (micOff) 2 else 1),
                ).build(),
            )
        if (open != null) builder.setContentIntent(open)
        return builder.build()
    }

    companion object {
        const val ACTION_JARVIS_WAKE = "ai.opencode.feature.voice.jarvis.action.JARVIS_WAKE"
        private const val ACTION_STOP = "ai.opencode.feature.voice.jarvis.action.STOP"
        private const val ACTION_MIC_OFF = "ai.opencode.feature.voice.jarvis.action.MIC_OFF"
        private const val ACTION_MIC_ON = "ai.opencode.feature.voice.jarvis.action.MIC_ON"
        private const val PREFS = "jarvis_mobile"
        private const val KEY_WAKE_MIC = "wake_mic_enabled"
        private const val CHANNEL = "jarvis_wake"
        private const val NOTIFICATION_ID = 47833
        private const val SAMPLE_RATE = 16_000
        private const val CHUNK_BYTES = 3_200 // 100 ms of mono PCM16
        private const val TRIGGER_COOLDOWN_MS = 3_000L
        private const val MODEL_ASSET = "jarvis/vosk-model-small-ru-0.22.zip"
        private const val MODEL_DIR = "vosk-model-small-ru-0.22"
        private const val DEBUG_PCM = "jarvis-wake-test.pcm"

        /** Whether the wake-word microphone is allowed to listen (on by default). */
        fun isMicEnabled(context: Context): Boolean =
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY_WAKE_MIC, true)

        fun start(context: Context) {
            if (context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) return
            val intent = Intent(context, JarvisWakeService::class.java)
            runCatching {
                if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
            }.onFailure { AppLog.voice.error { "Jarvis wake start failed: ${it.javaClass.simpleName}" } }
        }

        fun stop(context: Context) {
            runCatching { context.stopService(Intent(context, JarvisWakeService::class.java)) }
        }
    }
}
