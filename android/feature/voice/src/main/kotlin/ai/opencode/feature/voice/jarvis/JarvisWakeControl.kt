package ai.opencode.feature.voice.jarvis

/**
 * Process-local coordination between the Jarvis call and the wake-word listener: while a call
 * owns the microphone its AudioRecord is closed, and it reopens when the call ends.
 */
object JarvisWakeControl {
    @Volatile var callActive: Boolean = false
        private set

    fun setCallActive(active: Boolean) {
        callActive = active
    }
}
