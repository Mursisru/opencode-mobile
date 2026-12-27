package ai.opencode.feature.voice.jarvis

import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class JarvisVadTests {
    private fun tone(rms: Double, chunks: Int, count: Int = 320): List<JarvisVad.Event> {
        val vad = JarvisVad()
        vad.setMode(JarvisVad.Mode.speaking)
        val amp = abs(rms).coerceAtMost(32000.0).toInt().toShort()
        val samples = ShortArray(count) { if (it % 2 == 0) amp else (-amp).toInt().toShort() }
        val out = ArrayList<JarvisVad.Event>()
        repeat(chunks) { out += vad.feed(samples, count, 0f) }
        return out
    }

    @Test
    fun loudVoiceWhileAssistantLevelUnknownBargeIn() {
        val events = tone(2000.0, 12)
        assertTrue(events.any { it == JarvisVad.Event.BargeIn })
    }

    @Test
    fun speakerEchoBelowExpectedLevelDoesNotBargeIn() {
        // Assistant normalized level 0.75 ≈ 2900 PCM RMS; threshold ≈ 0.95 * 2900 + 350 ≈ 3100.
        val vad = JarvisVad()
        vad.setMode(JarvisVad.Mode.speaking)
        val amp: Short = 2200
        val samples = ShortArray(320) { if (it % 2 == 0) amp else (-amp).toInt().toShort() }
        var barge = false
        repeat(30) {
            if (vad.feed(samples, 320, 0.75f).any { e -> e == JarvisVad.Event.BargeIn }) barge = true
        }
        assertFalse("echo of the assistant must not interrupt playback", barge)
    }

    @Test
    fun nearbyVoiceAboveEchoStillBargesIn() {
        val vad = JarvisVad()
        vad.setMode(JarvisVad.Mode.speaking)
        val amp: Short = 4500
        val samples = ShortArray(320) { if (it % 2 == 0) amp else (-amp).toInt().toShort() }
        var barge = false
        repeat(15) {
            if (vad.feed(samples, 320, 0.75f).any { e -> e == JarvisVad.Event.BargeIn }) barge = true
        }
        assertTrue("a clearly louder user voice must still interrupt", barge)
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
}
