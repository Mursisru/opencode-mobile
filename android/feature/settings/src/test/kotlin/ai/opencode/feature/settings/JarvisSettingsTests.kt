package ai.opencode.feature.settings

import ai.opencode.core.sharing.SharedStore
import ai.opencode.core.store.TestStore
import ai.opencode.core.testing.TestIsolationRule
import ai.opencode.feature.voice.VoiceSharedKeys
import ai.opencode.feature.voice.jarvis.JarvisGroqModel
import ai.opencode.feature.voice.jarvis.JarvisSileroVoice
import ai.opencode.feature.voice.jarvis.JarvisSttEngine
import ai.opencode.feature.voice.jarvis.JarvisVadSilence
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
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
        store.send(VoiceSettingsFeature.Action.JarvisSttEngineChanged(JarvisSttEngine.groq))
        store.send(VoiceSettingsFeature.Action.JarvisGroqModelChanged(JarvisGroqModel.largeV3))
        store.send(VoiceSettingsFeature.Action.JarvisSileroVoiceChanged(JarvisSileroVoice.aidar))
        store.send(VoiceSettingsFeature.Action.JarvisVadSilenceChanged(JarvisVadSilence.relaxed))
        store.send(VoiceSettingsFeature.Action.JarvisWakeEnabledChanged(false))
        assertEquals(JarvisSttEngine.groq, shared.get(VoiceSharedKeys.jarvisSttEngine))
        assertEquals(JarvisGroqModel.largeV3, shared.get(VoiceSharedKeys.jarvisGroqModel))
        assertEquals(JarvisSileroVoice.aidar, shared.get(VoiceSharedKeys.jarvisSileroVoice))
        assertEquals(JarvisVadSilence.relaxed, shared.get(VoiceSharedKeys.jarvisVadSilence))
        assertEquals(false, shared.get(VoiceSharedKeys.jarvisWakeEnabled))
        store.withDependencies {
            assertEquals(JarvisSttEngine.groq, store.state.jarvisSttEngine)
            assertEquals(JarvisGroqModel.largeV3, store.state.jarvisGroqModel)
            assertEquals(JarvisSileroVoice.aidar, store.state.jarvisSileroVoice)
            assertEquals(JarvisVadSilence.relaxed, store.state.jarvisVadSilence)
            assertEquals(false, store.state.jarvisWakeEnabled)
        }
    }

    @Test
    fun emptyGroqKeyIsRejectedBeforeAnyServerCall() = runTest {
        val shared = SettingsTestShared()
        val store = TestStore(VoiceSettingsFeature.State(), VoiceSettingsFeature(), this) {
            this[SharedStore] = shared.store
        }
        store.send(VoiceSettingsFeature.Action.JarvisKeySaveRequested("   ")) {
            it.copy(jarvisGroqKeyError = "Enter a Groq key")
        }
        assertNotNull(store.state.jarvisGroqKeyError)
        assertEquals(false, store.state.jarvisGroqKeyBusy)
        assertTrue(store.state.jarvisGroqKeyError?.isNotEmpty() == true)
    }
}
