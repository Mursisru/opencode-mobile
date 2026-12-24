package ai.opencode.feature.voice.jarvis

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class JarvisVadTests {
    private fun chunks(samples: List<Short>): List<ShortArray> = samples.chunked(320).map { it.toShortArray() }

    private fun feedAll(vad: JarvisVad, samples: List<Short>): List<JarvisVad.Event> {
        val events = ArrayList<JarvisVad.Event>()
        for (chunk in chunks(samples)) {
            val array = ShortArray(320)
            chunk.forEachIndexed { i, s -> array[i] = s }
            events += vad.feed(array, chunk.size)
        }
        return events
    }

    private fun silence(chunks: Int): List<Short> = List(chunks * 320) { 0 }

    private fun tone(chunks: Int, amplitude: Short): List<Short> = List(chunks * 320) { i ->
        if ((i / 8) % 2 == 0) amplitude else (-amplitude).toShort()
    }

    @Test
    fun speechBurstBecomesUtteranceWithPreRoll() {
        val vad = JarvisVad()
        vad.setMode(JarvisVad.Mode.listening)
        val events = feedAll(vad, silence(10) + tone(10, 3000) + silence(45))
        assertEquals(1, events.size)
        val utterance = events[0] as JarvisVad.Event.Utterance
        // Pre-roll + speech + the 650 ms silence window that closes the utterance.
        assertTrue(utterance.pcm.size >= 350 / 20 * 640)
        assertTrue(utterance.pcm.size <= (1300 / 20 + 2) * 640)
        // WAV header wraps the same PCM.
        val wav = JarvisVad.pcm16ToWav(utterance.pcm)
        assertEquals("RIFF", String(wav, 0, 4, Charsets.US_ASCII))
        assertEquals(44 + utterance.pcm.size, wav.size)
    }

    @Test
    fun quietNoiseDoesNotTriggerUtterance() {
        val vad = JarvisVad()
        vad.setMode(JarvisVad.Mode.listening)
        val events = feedAll(vad, List(100 * 320) { i -> if (i % 2 == 0) 150 else -150 })
        assertTrue(events.isEmpty())
    }

    @Test
    fun bargeInRequiresSustainedLoudVoiceInSpeakingMode() {
        val vad = JarvisVad()
        vad.setMode(JarvisVad.Mode.listening)
        assertTrue(feedAll(vad, tone(10, 3000) + silence(40)).none { it is JarvisVad.Event.BargeIn })
        vad.setMode(JarvisVad.Mode.speaking)
        assertTrue(feedAll(vad, silence(5) + tone(5, 6000) + silence(5)).isEmpty())
        val events = feedAll(vad, tone(12, 6000))
        assertEquals(1, events.size)
        assertTrue(events[0] is JarvisVad.Event.BargeIn)
        // Latched until mode changes.
        assertTrue(feedAll(vad, tone(12, 6000)).isEmpty())
        vad.setMode(JarvisVad.Mode.listening)
        vad.setMode(JarvisVad.Mode.speaking)
        assertEquals(1, feedAll(vad, tone(12, 6000)).size)
    }

    @Test
    fun modeSwitchDropsHalfRecordedUtterance() {
        val vad = JarvisVad()
        vad.setMode(JarvisVad.Mode.listening)
        feedAll(vad, silence(5) + tone(8, 3000))
        vad.setMode(JarvisVad.Mode.busy)
        val events = feedAll(vad, silence(50))
        assertTrue(events.isEmpty())
    }
}
