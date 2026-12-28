package ai.opencode.feature.voice.jarvis

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.pow
import kotlin.math.sqrt

/**
 * Energy VAD for the Jarvis call. In [Mode.listening] it keeps a short pre-roll, starts an
 * utterance after sustained speech over an adaptive noise floor and ends it on silence. In
 * [Mode.speaking] it records a nearby voice above the assistant echo level as an utterance
 * candidate without interrupting playback; the coordinator only acts on stop/end phrases.
 */
class JarvisVad(
    private val chunkMs: Int = 20,
    private val preRollMs: Int = 350,
    private val startMs: Int = 120,
    private val silenceMs: Int = 650,
    private val maxUtteranceMs: Int = 20_000,
    private val minUtteranceMs: Int = 350,
    private val voiceStartMs: Int = 180,
    private val speakingSilenceMs: Int = 450,
) {
    enum class Mode { off, listening, speaking, busy }

    sealed interface Event {
        data class Utterance(val pcm: ByteArray) : Event
    }

    private var mode = Mode.off
    private val preRoll = ArrayDeque<ShortArray>()
    private var preRollSpanMs = 0
    private var utterance = ByteArrayOutputStream()
    private var active = false
    private var voicedMs = 0
    private var speechMs = 0
    private var silenceRunMs = 0
    private var utteranceMs = 0
    private var noiseFloor = 0.0
    private var speakingActive = false
    private var speakingLoudMs = 0
    private var speakingUtteranceMs = 0
    private var speakingSpeechMs = 0
    private var speakingSilenceRunMs = 0
    private var speakingUtterance = ByteArrayOutputStream()

    val currentMode: Mode get() = mode

    fun setMode(next: Mode) {
        if (next == mode) return
        mode = next
        active = false
        voicedMs = 0
        speechMs = 0
        silenceRunMs = 0
        utteranceMs = 0
        utterance = ByteArrayOutputStream()
        preRoll.clear()
        preRollSpanMs = 0
        speakingActive = false
        speakingLoudMs = 0
        speakingUtteranceMs = 0
        speakingSpeechMs = 0
        speakingSilenceRunMs = 0
        speakingUtterance = ByteArrayOutputStream()
    }

    /** Feeds one chunk of mono PCM16 samples (only the first [count] are read). */
    fun feed(samples: ShortArray, count: Int, assistantLevel: Float = 0f): List<Event> {
        if (count <= 0 || mode == Mode.off) return emptyList()
        val chunk = samples.copyOf(count)
        val level = rms(chunk)
        val events = ArrayList<Event>(1)
        when (mode) {
            Mode.listening -> feedListening(chunk, level, events)
            Mode.speaking -> feedSpeaking(chunk, level, events, assistantLevel)
            else -> {}
        }
        return events
    }

    private fun listeningThreshold(): Double = maxOf(550.0, noiseFloor * 3.2 + 220.0).coerceAtMost(6500.0)

    private fun feedListening(chunk: ShortArray, level: Double, events: MutableList<Event>) {
        if (!active) {
            preRoll.addLast(chunk)
            preRollSpanMs += chunkMs
            while (preRollSpanMs > preRollMs && preRoll.isNotEmpty()) {
                preRoll.removeFirst()
                preRollSpanMs -= chunkMs
            }
            if (level < 1200.0) {
                noiseFloor = if (noiseFloor <= 0.0) level else noiseFloor * 0.95 + level * 0.05
            }
            val threshold = listeningThreshold()
            if (level > threshold) voicedMs += chunkMs else voicedMs = 0
            if (voicedMs >= startMs) {
                active = true
                utterance = ByteArrayOutputStream()
                utteranceMs = 0
                for (buffered in preRoll) {
                    writePcm(utterance, buffered)
                    utteranceMs += chunkMs
                }
                speechMs = startMs
                silenceRunMs = 0
                preRoll.clear()
                preRollSpanMs = 0
            }
            return
        }
        writePcm(utterance, chunk)
        utteranceMs += chunkMs
        val threshold = maxOf(500.0, noiseFloor * 3.0 + 200.0).coerceAtMost(6500.0)
        if (level > threshold * 0.9) {
            silenceRunMs = 0
            speechMs += chunkMs
        } else {
            silenceRunMs += chunkMs
        }
        val longEnough = utteranceMs >= minUtteranceMs && speechMs >= 200
        if ((longEnough && silenceRunMs >= silenceMs) || utteranceMs >= maxUtteranceMs) {
            val pcm = utterance.toByteArray()
            active = false
            utterance = ByteArrayOutputStream()
            utteranceMs = 0
            silenceRunMs = 0
            voicedMs = 0
            speechMs = 0
            if (longEnough && pcm.isNotEmpty()) events += Event.Utterance(pcm)
        }
    }

    private fun speakingThreshold(assistantLevel: Float): Double {
        // Self-echo guard: while the assistant speaks, the phone's speaker leaks into the mic.
        // Keep the candidate threshold above the expected echo of the current playback level
        // (reverse of VoiceAudioLevels' normalized level scale).
        val echoRms = if (assistantLevel > 0.02f) {
            32767.0 * 10.0.pow((assistantLevel.toDouble() * 36.0 - 48.0) / 20.0)
        } else 0.0
        return maxOf(1400.0, noiseFloor * 4.0 + 400.0, echoRms * 0.95 + 350.0).coerceAtMost(24000.0)
    }

    private fun feedSpeaking(chunk: ShortArray, level: Double, events: MutableList<Event>, assistantLevel: Float) {
        val threshold = speakingThreshold(assistantLevel)
        if (!speakingActive) {
            preRoll.addLast(chunk)
            preRollSpanMs += chunkMs
            while (preRollSpanMs > preRollMs && preRoll.isNotEmpty()) {
                preRoll.removeFirst()
                preRollSpanMs -= chunkMs
            }
            if (level > threshold) speakingLoudMs += chunkMs else speakingLoudMs = maxOf(0, speakingLoudMs - chunkMs)
            if (speakingLoudMs < voiceStartMs) return
            speakingActive = true
            speakingUtterance = ByteArrayOutputStream()
            speakingUtteranceMs = 0
            for (buffered in preRoll) {
                writePcm(speakingUtterance, buffered)
                speakingUtteranceMs += chunkMs
            }
            speakingSpeechMs = maxOf(speakingLoudMs, chunkMs)
            speakingSilenceRunMs = 0
            preRoll.clear()
            preRollSpanMs = 0
            return
        }
        writePcm(speakingUtterance, chunk)
        speakingUtteranceMs += chunkMs
        if (level > threshold * 0.85) {
            speakingSilenceRunMs = 0
            speakingSpeechMs += chunkMs
        } else {
            speakingSilenceRunMs += chunkMs
        }
        val longEnough = speakingUtteranceMs >= minUtteranceMs && speakingSpeechMs >= 200
        if ((longEnough && speakingSilenceRunMs >= speakingSilenceMs) || speakingUtteranceMs >= maxUtteranceMs) {
            val pcm = speakingUtterance.toByteArray()
            speakingActive = false
            speakingLoudMs = 0
            speakingUtterance = ByteArrayOutputStream()
            speakingUtteranceMs = 0
            speakingSpeechMs = 0
            speakingSilenceRunMs = 0
            if (longEnough && pcm.isNotEmpty()) events += Event.Utterance(pcm)
        }
    }

    companion object {
        fun rms(samples: ShortArray): Double {
            if (samples.isEmpty()) return 0.0
            var sum = 0.0
            for (sample in samples) {
                val v = sample.toDouble()
                sum += v * v
            }
            return sqrt(sum / samples.size)
        }

        private fun writePcm(out: ByteArrayOutputStream, samples: ShortArray) {
            for (sample in samples) {
                out.write(sample.toInt() and 0xff)
                out.write((sample.toInt() shr 8) and 0xff)
            }
        }

        /** Wraps mono PCM16 in a canonical 44-byte RIFF/WAVE header for whisper upload. */
        fun pcm16ToWav(pcm: ByteArray, sampleRate: Int = 16_000): ByteArray {
            val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
            header.put("RIFF".toByteArray(Charsets.US_ASCII))
            header.putInt(36 + pcm.size)
            header.put("WAVE".toByteArray(Charsets.US_ASCII))
            header.put("fmt ".toByteArray(Charsets.US_ASCII))
            header.putInt(16)
            header.putShort(1)
            header.putShort(1)
            header.putInt(sampleRate)
            header.putInt(sampleRate * 2)
            header.putShort(2)
            header.putShort(16)
            header.put("data".toByteArray(Charsets.US_ASCII))
            header.putInt(pcm.size)
            return header.array() + pcm
        }
    }
}
