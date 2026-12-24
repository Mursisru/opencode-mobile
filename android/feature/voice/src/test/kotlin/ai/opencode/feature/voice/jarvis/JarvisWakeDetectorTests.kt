package ai.opencode.feature.voice.jarvis

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class JarvisWakeDetectorTests {
    @Test
    fun wakeWordAtTheStartTriggers() {
        assertTrue(JarvisWakeDetector.hearsWake("джарвис"))
        assertTrue(JarvisWakeDetector.hearsWake("Джарвис, привет"))
        assertTrue(JarvisWakeDetector.hearsWake("эй джарвис"))
        assertTrue(JarvisWakeDetector.hearsWake("Jarvis"))
        assertTrue(JarvisWakeDetector.hearsWake("джарвиз"))
    }

    @Test
    fun wakeWordMidSentenceDoesNotTrigger() {
        assertFalse(JarvisWakeDetector.hearsWake("это проверка джарвиса"))
        assertFalse(JarvisWakeDetector.hearsWake("скажи джарвис"))
        assertFalse(JarvisWakeDetector.hearsWake(""))
    }

    @Test
    fun extractsPartialAndFinalVoskFields() {
        assertEquals("джар", JarvisWakeDetector.extractText("{\"partial\" : \"джар\"}"))
        assertEquals("джарвис", JarvisWakeDetector.extractText("{\"text\" : \"джарвис\"}"))
        assertEquals("", JarvisWakeDetector.extractText("{}"))
        assertEquals("\"джарвис\"", JarvisWakeDetector.extractText("{\"text\" : \"\\\"джарвис\\\"\"}"))
    }
}
