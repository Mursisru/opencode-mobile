package ai.opencode.feature.voice.jarvis

import ai.opencode.core.dependencies.DependencyKey

/** Lets the VoiceFeature reducer reach the running Jarvis backend for mute and hang-up. */
class JarvisCallController {
    @Volatile private var active: JarvisCallCoordinator? = null

    fun attach(coordinator: JarvisCallCoordinator) {
        active = coordinator
    }

    fun detach(coordinator: JarvisCallCoordinator) {
        if (active === coordinator) active = null
    }

    fun setMuted(muted: Boolean) {
        active?.setMuted(muted)
    }

    fun stop(reason: String = "ended") {
        active?.end(reason)
    }

    companion object Key : DependencyKey<JarvisCallController> {
        override val liveValue: JarvisCallController by lazy { JarvisCallController() }
        override val testValue: JarvisCallController get() = JarvisCallController()
    }
}
