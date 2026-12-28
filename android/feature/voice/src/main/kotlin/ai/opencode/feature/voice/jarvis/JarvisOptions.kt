package ai.opencode.feature.voice.jarvis

import ai.opencode.core.sharing.shared
import ai.opencode.feature.voice.VoiceSharedKeys
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Phone-side speech-recognition mode; the actual STT runs on the paired computer. */
@Serializable
enum class JarvisSttEngine(val rawValue: String) {
    @SerialName("auto") auto("auto"),
    @SerialName("groq") groq("groq"),
    @SerialName("whisper") whisper("whisper"),
    ;

    companion object {
        val default: JarvisSttEngine = auto
    }
}

/** Groq Whisper model used when the cloud engine is selected (or auto has a key). */
@Serializable
enum class JarvisGroqModel(val rawValue: String) {
    @SerialName("whisper-large-v3-turbo") turbo("whisper-large-v3-turbo"),
    @SerialName("whisper-large-v3") largeV3("whisper-large-v3"),
    ;

    companion object {
        val default: JarvisGroqModel = turbo
    }
}

/** Masculine Silero voice used for Russian replies on the phone call. */
@Serializable
enum class JarvisSileroVoice(val rawValue: String) {
    @SerialName("eugene") eugene("eugene"),
    @SerialName("aidar") aidar("aidar"),
    ;

    companion object {
        val default: JarvisSileroVoice = eugene
    }
}

/** How long the phone waits after speech before sending the utterance. */
@Serializable
enum class JarvisVadSilence(val ms: Int) {
    @SerialName("fast") fast(400),
    @SerialName("normal") normal(650),
    @SerialName("relaxed") relaxed(900),
    @SerialName("patient") patient(1400),
    ;

    companion object {
        val default: JarvisVadSilence = normal
    }
}

/** Snapshot of Phone-adapted Jarvis settings taken when a call starts. */
data class JarvisCallOptions(
    val sttEngine: JarvisSttEngine = JarvisSttEngine.default,
    val groqModel: JarvisGroqModel = JarvisGroqModel.default,
    val sileroVoice: JarvisSileroVoice = JarvisSileroVoice.default,
    val vadSilence: JarvisVadSilence = JarvisVadSilence.default,
) {
    companion object {
        fun current(): JarvisCallOptions = JarvisCallOptions(
            sttEngine = shared(VoiceSharedKeys.jarvisSttEngine).value,
            groqModel = shared(VoiceSharedKeys.jarvisGroqModel).value,
            sileroVoice = shared(VoiceSharedKeys.jarvisSileroVoice).value,
            vadSilence = shared(VoiceSharedKeys.jarvisVadSilence).value,
        )
    }
}
