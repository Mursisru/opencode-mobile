package ai.opencode.feature.settings

import ai.opencode.core.sharing.SharedStore
import ai.opencode.core.store.TestStore
import ai.opencode.core.testing.TestIsolationRule
import ai.opencode.feature.voice.VoiceSharedKeys
import ai.opencode.feature.voice.jarvis.JarvisCaptionHide
import ai.opencode.feature.voice.jarvis.JarvisSileroVoice
import ai.opencode.feature.voice.jarvis.JarvisSttLanguage
import ai.opencode.feature.voice.jarvis.JarvisVadSilence
import ai.opencode.feature.voice.jarvis.JarvisVolume
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

class JarvisSettingsTests {
    @get:Rule val isolation = TestIsolationRule()

    @Test
    fun phoneJarvisSettingsPersistInSharedKeys() = runTest {
        val shared = SettingsTestShared()
        val store = TestStore(VoiceSettingsFeature.State(), VoiceSettingsFeature(), this) {
            this[SharedStore] = shared.store
        }
        store.send(VoiceSettingsFeature.Action.JarvisSttLanguageChanged(JarvisSttLanguage.english))
        store.send(VoiceSettingsFeature.Action.JarvisSileroVoiceChanged(JarvisSileroVoice.aidar))
        store.send(VoiceSettingsFeature.Action.JarvisVadSilenceChanged(JarvisVadSilence.slow))
        store.send(VoiceSettingsFeature.Action.JarvisCaptionHideChanged(JarvisCaptionHide.fifteen))
        store.send(VoiceSettingsFeature.Action.JarvisVolumeChanged(JarvisVolume.medium))
        store.send(VoiceSettingsFeature.Action.JarvisWakeEnabledChanged(false))
        assertEquals(JarvisSttLanguage.english, shared.get(VoiceSharedKeys.jarvisSttLanguage))
        assertEquals(JarvisSileroVoice.aidar, shared.get(VoiceSharedKeys.jarvisSileroVoice))
        assertEquals(JarvisVadSilence.slow, shared.get(VoiceSharedKeys.jarvisVadSilence))
        assertEquals(JarvisCaptionHide.fifteen, shared.get(VoiceSharedKeys.jarvisCaptionHide))
        assertEquals(JarvisVolume.medium, shared.get(VoiceSharedKeys.jarvisVolume))
        assertEquals(false, shared.get(VoiceSharedKeys.jarvisWakeEnabled))
        store.withDependencies {
            assertEquals(JarvisSttLanguage.english, store.state.jarvisSttLanguage)
            assertEquals(JarvisSileroVoice.aidar, store.state.jarvisSileroVoice)
            assertEquals(JarvisVadSilence.slow, store.state.jarvisVadSilence)
            assertEquals(JarvisCaptionHide.fifteen, store.state.jarvisCaptionHide)
            assertEquals(JarvisVolume.medium, store.state.jarvisVolume)
            assertEquals(false, store.state.jarvisWakeEnabled)
        }
    }
}
