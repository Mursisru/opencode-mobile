package ai.opencode.feature.voice.jarvis

import ai.opencode.feature.voice.CaptionTarget
import ai.opencode.feature.voice.visibleCaptionTargets
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class JarvisCaptionTimingTests {
    @Test
    fun timedCaptionsHideAfterDeadlineWhileLiveAndNotesStay() {
        val targets = listOf(
            CaptionTarget(id = "note", isUser = false, text = "note", shownAtMs = 0),
            CaptionTarget(id = "old", isUser = false, text = "old", shownAtMs = 1_000),
            CaptionTarget(id = "fresh", isUser = true, text = "fresh", shownAtMs = 9_000),
            CaptionTarget(id = "live", isUser = false, text = "live", isLive = true, shownAtMs = 0),
        )
        val visible = visibleCaptionTargets(targets, hideMs = 8_000, nowMs = 9_500)
        assertEquals(listOf("note", "fresh", "live"), visible.map { it.id })
        assertEquals(targets, visibleCaptionTargets(targets, hideMs = 0, nowMs = 99_000))
    }

    @Test
    fun systemRecognitionLanguageResolvesToNonEmptyTag() {
        assertTrue(JarvisSttLanguage.system.resolvedTag().isNotEmpty())
    }
}
