package ai.opencode.feature.voice.jarvis

/** Pure wake-word matching for Vosk results ("Джарвис" / "Jarvis" at the start of a phrase). */
object JarvisWakeDetector {
    private val wakeWords = setOf("джарвис", "джарвиз", "джарвисс", "jarvis")
    private val wakeLead = setOf("эй", "ей", "окей", "okay", "hey", "алло", "привет", "слушай")
    private val notWord = Regex("[^\\p{L}\\p{N}\\s]+")
    private val spaces = Regex("\\s+")
    private val jsonField = Regex("\"(?:partial|text)\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\"")

    /** Text of a Vosk JSON result (`text` for a final phrase, `partial` while streaming). */
    fun extractText(json: String): String {
        val raw = jsonField.find(json)?.groupValues?.getOrNull(1) ?: return ""
        return raw.replace("\\\"", "\"").replace("\\\\", "\\")
    }

    /** The wake word counts first, or second after a short call ("эй Джарвис"); mentions don't. */
    fun hearsWake(text: String): Boolean {
        val lowered = text.lowercase().replace('ё', 'е')
        val normalized = spaces.replace(notWord.replace(lowered, " "), " ").trim()
        if (normalized.isEmpty()) return false
        val words = normalized.split(' ')
        if (words[0] in wakeWords) return true
        return words.size >= 2 && words[0] in wakeLead && words[1] in wakeWords
    }
}
