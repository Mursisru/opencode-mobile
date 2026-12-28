package ai.opencode.feature.voice.jarvis

import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class JarvisVadTests {
    private fun samples(rms: Double, count: Int = 320): ShortArray {
        val amp = abs(rms).coerceAtMost(32000.0).toInt().toShort()
        return ShortArray(count) { if (it % 2 == 0) amp else (-amp).toInt().toShort() }
    }

    private fun candidateEvents(vad: JarvisVad, rms: Double, chunks: Int, assistantLevel: Float = 0f): List<JarvisVad.Event> {
        val samples = samples(rms)
        val out = ArrayList<JarvisVad.Event>()
        repeat(chunks) { out += vad.feed(samples, samples.size, assistantLevel) }
        return out
    }

    @Test
    fun speakingModeCollectsVoiceAndEmitsUtteranceOnlyAfterSilence() {
        val vad = JarvisVad()
        vad.setMode(JarvisVad.Mode.speaking)
        val loud = candidateEvents(vad, 2000.0, 20)
        assertTrue("a loud nearby voice is recorded, not acted on immediately", loud.isEmpty())
        val silence = ShortArray(320)
        val events = ArrayList<JarvisVad.Event>()
        repeat(30) { events += vad.feed(silence, silence.size, 0f) }
        assertEquals(1, events.count { it is JarvisVad.Event.Utterance })
    }

    @Test
    fun speakerEchoBelowExpectedLevelProducesNoCandidate() {
        // Assistant normalized level 0.75 ≈ 2900 PCM RMS; threshold ≈ 0.95 * 2900 + 350 ≈ 3100.
        val vad = JarvisVad()
        vad.setMode(JarvisVad.Mode.speaking)
        val echo = candidateEvents(vad, 2200.0, 30, assistantLevel = 0.75f)
        val silence = ShortArray(320)
        val after = ArrayList<JarvisVad.Event>()
        repeat(30) { after += vad.feed(silence, silence.size, 0f) }
        assertFalse("echo of the assistant must not become a voice command", (echo + after).any { it is JarvisVad.Event.Utterance })
    }

    @Test
    fun nearbyVoiceAboveEchoBecomesCandidateUtterance() {
        val vad = JarvisVad()
        vad.setMode(JarvisVad.Mode.speaking)
        val loud = candidateEvents(vad, 4500.0, 20, assistantLevel = 0.75f)
        assertTrue(loud.isEmpty())
        val silence = ShortArray(320)
        val events = ArrayList<JarvisVad.Event>()
        repeat(30) { events += vad.feed(silence, silence.size, 0f) }
        assertTrue(events.any { it is JarvisVad.Event.Utterance })
    }

    @Test
    fun listeningModeStillEmitsUtterance() {
        val vad = JarvisVad()
        vad.setMode(JarvisVad.Mode.listening)
        val speech: Short = 3000
        val samples = ShortArray(320) { if (it % 2 == 0) speech else (-speech).toInt().toShort() }
        val silent = ShortArray(320)
        val events = ArrayList<JarvisVad.Event>()
        repeat(30) { events += vad.feed(samples, 320) }
        repeat(40) { events += vad.feed(silent, 320) }
        assertEquals(1, events.count { it is JarvisVad.Event.Utterance })
    }

    @Test
    fun listeningHonorsConfiguredSilenceMs() {
        val vad = JarvisVad(silenceMs = 3000)
        vad.setMode(JarvisVad.Mode.listening)
        val speech: Short = 3000
        val samples = ShortArray(320) { if (it % 2 == 0) speech else (-speech).toInt().toShort() }
        val silent = ShortArray(320)
        val events = ArrayList<JarvisVad.Event>()
        repeat(30) { events += vad.feed(samples, 320) }
        repeat(149) { events += vad.feed(silent, 320) } // 2980 ms: still waiting
        assertEquals(0, events.count { it is JarvisVad.Event.Utterance })
        events += vad.feed(silent, 320) // 3000 ms: now emits
        assertEquals(1, events.count { it is JarvisVad.Event.Utterance })
    }
}
