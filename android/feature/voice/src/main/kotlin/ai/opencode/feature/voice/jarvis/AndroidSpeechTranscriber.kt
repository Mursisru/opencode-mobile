package ai.opencode.feature.voice.jarvis

import ai.opencode.core.log.AppLog
import ai.opencode.feature.voice.R
import android.content.Context
import android.content.Intent
import android.media.AudioFormat
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import java.io.FileOutputStream
import java.util.Locale
import java.util.concurrent.Executor
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/** Phone-local speech recognition for one captured Jarvis utterance (PCM16 mono 16 kHz). */
interface JarvisTranscriber {
    suspend fun transcribe(pcm: ByteArray, languageTag: String): String
}

/**
 * Android's built-in `SpeechRecognizer`, fed the same PCM the call already records (like the
 * composer's dictation pipeline instead of opening a second microphone). Prefers the on-device
 * recognizer when the selected language is installed, falling back to the system service.
 */
class AndroidSpeechTranscriber(
    private val context: Context,
    private val timeoutSeconds: Long = 20,
) : JarvisTranscriber {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val mainExecutor = Executor { command -> mainHandler.post(command) }
    private var useOnDevice: Boolean? = null
    private var defaultAvailable: Boolean = false

    override suspend fun transcribe(pcm: ByteArray, languageTag: String): String {
        if (pcm.isEmpty()) return ""
        return withContext(Dispatchers.Main) {
            val language = languageTag.ifEmpty { Locale.getDefault().toLanguageTag() }
            val onDevice = chooseOnDevice(language)
            try {
                runRecognizer(pcm, language, onDevice)
            } catch (error: SpeechFailure) {
                val silent = error.code == SpeechRecognizer.ERROR_NO_MATCH ||
                    error.code == SpeechRecognizer.ERROR_SPEECH_TIMEOUT ||
                    error.code == SpeechRecognizer.ERROR_CLIENT
                if (silent) {
                    ""
                } else if (onDevice && defaultAvailable) {
                    AppLog.voice.notice("Jarvis on-device speech failed (${error.code}), using the default recognizer")
                    useOnDevice = false
                    try {
                        runRecognizer(pcm, language, onDevice = false)
                    } catch (fallback: SpeechFailure) {
                        throw IllegalStateException(speechErrorText(fallback), fallback)
                    }
                } else {
                    throw IllegalStateException(speechErrorText(error), error)
                }
            }
        }
    }

    private suspend fun chooseOnDevice(language: String): Boolean {
        useOnDevice?.let { return it }
        defaultAvailable = SpeechRecognizer.isRecognitionAvailable(context)
        val onDeviceAvailable = SpeechRecognizer.isOnDeviceRecognitionAvailable(context)
        if (!onDeviceAvailable && !defaultAvailable) {
            throw IllegalStateException(context.getString(R.string.voice_jarvis_speech_unavailable))
        }
        var onDevice = false
        if (onDeviceAvailable) {
            onDevice = onDeviceLanguageInstalled(language)
            if (!onDevice && !defaultAvailable) onDevice = true
        }
        useOnDevice = onDevice
        return onDevice
    }

    private suspend fun onDeviceLanguageInstalled(language: String): Boolean {
        val probe = runCatching { SpeechRecognizer.createOnDeviceSpeechRecognizer(context) }.getOrNull() ?: return false
        return try {
            val support = withTimeoutOrNull(1500) {
                suspendCancellableCoroutine<RecognitionSupport?> { continuation ->
                    try {
                        probe.checkRecognitionSupport(
                            Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).putExtra(RecognizerIntent.EXTRA_LANGUAGE, language),
                            mainExecutor,
                            object : RecognitionSupportCallback {
                                override fun onSupportResult(recognitionSupport: RecognitionSupport) {
                                    if (continuation.isActive) continuation.resume(recognitionSupport)
                                }

                                override fun onError(error: Int) {
                                    if (continuation.isActive) continuation.resume(null)
                                }
                            },
                        )
                    } catch (_: Exception) {
                        if (continuation.isActive) continuation.resume(null)
                    }
                }
            }
            support?.installedOnDeviceLanguages?.any { sameLanguage(it, language) } == true
        } catch (_: Exception) {
            false
        } finally {
            runCatching { probe.destroy() }
        }
    }

    private fun sameLanguage(left: String, right: String): Boolean {
        val a = Locale.forLanguageTag(left).language
        val b = Locale.forLanguageTag(right).language
        return a.isNotEmpty() && a == b
    }

    private suspend fun runRecognizer(pcm: ByteArray, language: String, onDevice: Boolean): String {
        val recognizer = try {
            if (onDevice) SpeechRecognizer.createOnDeviceSpeechRecognizer(context) else SpeechRecognizer.createSpeechRecognizer(context)
        } catch (error: Exception) {
            throw SpeechFailure(-1, context.getString(R.string.voice_jarvis_speech_unavailable))
        }
        val (read, write) = ParcelFileDescriptor.createPipe().let { it[0] to it[1] }
        try {
            Thread({
                try {
                    FileOutputStream(write.fileDescriptor).use { it.write(pcm) }
                } catch (_: Exception) {
                } finally {
                    runCatching { write.close() }
                }
            }, "jarvis-stt-audio").apply {
                isDaemon = true
                start()
            }
            return withTimeoutOrNull(timeoutSeconds.seconds) {
                suspendCancellableCoroutine<String> { continuation ->
                    val listener = object : RecognitionListener {
                        private var finished = false
                        private val segments = StringBuilder()

                        private fun text(bundle: Bundle?): String =
                            bundle?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull().orEmpty()

                        private fun finish(result: String) {
                            if (finished) return
                            finished = true
                            if (continuation.isActive) continuation.resume(result.trim())
                        }

                        private fun fail(code: Int) {
                            if (finished) return
                            finished = true
                            if (continuation.isActive) continuation.resumeWithException(SpeechFailure(code, "SpeechRecognizer error $code"))
                        }

                        override fun onSegmentResults(segmentResults: Bundle) {
                            val part = text(segmentResults).trim()
                            if (part.isNotEmpty()) {
                                if (segments.isNotEmpty()) segments.append(' ')
                                segments.append(part)
                            }
                        }

                        override fun onEndOfSegmentedSession() = finish(segments.toString())

                        override fun onResults(results: Bundle?) {
                            val direct = text(results).trim()
                            val segmented = segments.toString().trim()
                            val combined = when {
                                direct.isEmpty() -> segmented
                                segmented.isEmpty() || direct.startsWith(segmented) || direct.contains(segmented) -> direct
                                else -> "$segmented $direct"
                            }
                            finish(combined)
                        }

                        override fun onError(error: Int) {
                            if (error == SpeechRecognizer.ERROR_NO_MATCH || error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT) {
                                finish("")
                            } else {
                                fail(error)
                            }
                        }

                        override fun onReadyForSpeech(params: Bundle?) = Unit
                        override fun onBeginningOfSpeech() = Unit
                        override fun onRmsChanged(rmsdB: Float) = Unit
                        override fun onBufferReceived(buffer: ByteArray?) = Unit
                        override fun onEndOfSpeech() = Unit
                        override fun onPartialResults(partialResults: Bundle?) = Unit
                        override fun onEvent(eventType: Int, params: Bundle?) = Unit
                    }
                    recognizer.setRecognitionListener(listener)
                    val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                        .putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
                        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, language)
                        .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
                        // Do not force offline here: on-device is chosen explicitly above; the default
                        // system service may use its online model when no offline language pack is installed.
                        .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, read)
                        .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
                        .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
                        .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, 16_000)
                        .putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, RecognizerIntent.EXTRA_AUDIO_SOURCE)
                    try {
                        recognizer.startListening(intent)
                    } catch (error: Exception) {
                        if (continuation.isActive) {
                            continuation.resumeWithException(
                                SpeechFailure(-1, context.getString(R.string.voice_jarvis_speech_unavailable)),
                            )
                        }
                    }
                    continuation.invokeOnCancellation {
                        mainHandler.post { runCatching { recognizer.cancel() } }
                    }
                }
            } ?: ""
        } finally {
            runCatching { recognizer.destroy() }
            runCatching { read.close() }
            runCatching { write.close() }
        }
    }

    private fun speechErrorText(failure: SpeechFailure): String =
        if (failure.code >= 0) {
            when (failure.code) {
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS ->
                    context.getString(R.string.voice_jarvis_speech_mic_denied)
                SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED,
                SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE,
                -> context.getString(R.string.voice_jarvis_speech_language_unavailable)
                SpeechRecognizer.ERROR_NETWORK,
                SpeechRecognizer.ERROR_NETWORK_TIMEOUT,
                SpeechRecognizer.ERROR_SERVER,
                SpeechRecognizer.ERROR_SERVER_DISCONNECTED,
                SpeechRecognizer.ERROR_TOO_MANY_REQUESTS,
                -> context.getString(R.string.voice_jarvis_speech_network)
                SpeechRecognizer.ERROR_AUDIO -> context.getString(R.string.voice_jarvis_speech_audio)
                else -> context.getString(R.string.voice_jarvis_speech_failed, failure.code)
            }
        } else {
            failure.message ?: context.getString(R.string.voice_jarvis_speech_unavailable)
        }
}

private class SpeechFailure(val code: Int, message: String) : Exception(message)
