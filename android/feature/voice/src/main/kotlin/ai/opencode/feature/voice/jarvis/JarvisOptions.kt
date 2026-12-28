package ai.opencode.feature.voice.jarvis

import ai.opencode.core.sharing.shared
import ai.opencode.feature.voice.VoiceSharedKeys
import java.util.Locale
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Language passed to Android's built-in SpeechRecognizer for a Jarvis call. */
@Serializable
enum class JarvisSttLanguage(val tag: String) {
    @SerialName("ru-RU") russian("ru-RU"),
    @SerialName("en-US") english("en-US"),
    @SerialName("system") system(""),
    ;

    fun resolvedTag(): String = tag.ifEmpty { Locale.getDefault().toLanguageTag() }

    companion object {
        val default: JarvisSttLanguage = russian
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
    @SerialName("slow") slow(2000),
    @SerialName("very_slow") verySlow(3000),
    ;

    companion object {
        val default: JarvisVadSilence = normal
    }
}

/** How long a Jarvis call caption line stays visible after it appears; off keeps the whole transcript. */
@Serializable
enum class JarvisCaptionHide(val seconds: Int) {
    @SerialName("off") off(0),
    @SerialName("5s") five(5),
    @SerialName("8s") eight(8),
    @SerialName("15s") fifteen(15),
    @SerialName("30s") thirty(30),
    ;

    companion object {
        val default: JarvisCaptionHide = eight
    }
}

/** Playback volume for Jarvis replies on the phone speaker/headset. */
@Serializable
enum class JarvisVolume(val level: Float) {
    @SerialName("low") low(0.4f),
    @SerialName("medium") medium(0.7f),
    @SerialName("high") high(1.0f),
    ;

    companion object {
        val default: JarvisVolume = high
    }
}

/** Snapshot of phone-adapted Jarvis settings taken when a call starts. */
data class JarvisCallOptions(
    val sttLanguage: JarvisSttLanguage = JarvisSttLanguage.default,
    val sileroVoice: JarvisSileroVoice = JarvisSileroVoice.default,
    val vadSilence: JarvisVadSilence = JarvisVadSilence.default,
    val captionHide: JarvisCaptionHide = JarvisCaptionHide.default,
    val volume: JarvisVolume = JarvisVolume.default,
) {
    companion object {
        fun current(): JarvisCallOptions = JarvisCallOptions(
            sttLanguage = shared(VoiceSharedKeys.jarvisSttLanguage).value,
            sileroVoice = shared(VoiceSharedKeys.jarvisSileroVoice).value,
            vadSilence = shared(VoiceSharedKeys.jarvisVadSilence).value,
            captionHide = shared(VoiceSharedKeys.jarvisCaptionHide).value,
            volume = shared(VoiceSharedKeys.jarvisVolume).value,
        )
    }
}
