package ai.opencode.feature.voice

import ai.opencode.core.dependencies.AppContext
import ai.opencode.core.dependencies.UuidClient
import ai.opencode.core.dependencies.dependency
import ai.opencode.core.log.AppLog
import ai.opencode.core.strings.localized
import ai.opencode.core.store.Effect
import ai.opencode.core.store.Reduced
import ai.opencode.core.store.cancellable
import ai.opencode.feature.voice.jarvis.JarvisCallController
import ai.opencode.feature.voice.jarvis.JarvisCallCoordinator
import ai.opencode.feature.voice.jarvis.JarvisCallEvent
import ai.opencode.feature.voice.jarvis.JarvisCallOptions
import ai.opencode.feature.voice.jarvis.JarvisWakeControl
import android.content.Context
import android.content.pm.ApplicationInfo
import java.io.File
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Starts a call whose voice backend is the paired computer's Jarvis plugin. It uses the same
 * [VoiceFeature.State], call events, foreground presence and floating call UI as the cloud
 * engines; only the audio/STT/TTS/session pipeline is [JarvisCallCoordinator].
 */
internal fun VoiceFeature.startJarvisCall(state: VoiceFeature.State): Reduced<VoiceFeature.State, VoiceFeature.Action> {
    var next = state
    val target = next.target
    val sounds = dependency(VoiceCallSounds)
    sounds.voice(VoiceCallHaptic.callStarted)
    val uuid = dependency(UuidClient)
    val voiceCallLog = dependency(VoiceCallLogClient)
    next = next.copy(
        jarvis = true,
        isMuted = false,
        isAudioInterrupted = false,
        isReconnecting = false,
        isAssistantSpeaking = false,
        connectedAt = null,
        callNote = null,
    ).clearLiveReply().copy(
        adoptedDraftSessionID = null,
        handoffs = emptyMap(),
        sessionDelegator = next.sessionDelegator.resetForCallStart(),
        previousCallTail = next.tail.lines,
        visitedSessionIDs = emptyList(),
        lastMove = null,
        userLooking = false,
        startedTarget = target,
        startedViewing = next.viewing,
        callLogID = if (voiceCallLog.recorder == null) null else uuid.next(),
        callPresenceID = uuid.next(),
    ).withPhase(VoiceFeature.State.Phase.Connecting)
    AppLog.voice.notice("Call starting (jarvis)")
    val app = dependency(AppContext)
    val permission = dependency(VoiceMicrophonePermission)
    val controller = dependency(JarvisCallController)
    val levels = dependency(VoiceAudioLevels)
    val server = target.server
    val directory = target.directory
    val sessionID = target.sessionID ?: next.draftSessionID ?: ""
    val effect = Effect.run<VoiceFeature.Action> { send ->
        if (sessionID.isEmpty()) {
            send(VoiceFeature.Action.CallEnded(errorMessage = localized(R.string.voice_jarvis_call_error)))
            return@run
        }
        if (!permission.request()) {
            send(VoiceFeature.Action.CallEnded(errorMessage = localized(R.string.voice_jarvis_call_mic_denied)))
            return@run
        }
        val debugFiles = debugJarvisPcmFiles(app)
        var coordinator: JarvisCallCoordinator? = null
        JarvisWakeControl.setCallActive(true)
        try {
            coroutineScope {
                val call = JarvisCallCoordinator(server, directory, sessionID, app.cacheDir, app, this, levels, JarvisCallOptions.current())
                coordinator = call
                controller.attach(call)
                val closing = CompletableDeferred<Unit>()
                val itemBase = uuid.next().toString()
                var userSeq = 0
                var assistantSeq = 0
                val collector = launch(start = CoroutineStart.UNDISPATCHED) {
                    call.events.collect { event ->
                        when (event) {
                            JarvisCallEvent.Connected ->
                                send(VoiceFeature.Action.CallEvent(VoiceCallEvent.Connected))
                            is JarvisCallEvent.UserTranscript -> {
                                userSeq++
                                send(
                                    VoiceFeature.Action.CallEvent(
                                        VoiceCallEvent.UserTranscript(
                                            itemID = "jarvis-user-$itemBase-$userSeq",
                                            text = event.text,
                                            final = true,
                                        ),
                                    ),
                                )
                            }
                            is JarvisCallEvent.AssistantPhrase -> {
                                assistantSeq++
                                val id = "jarvis-assistant-$itemBase-$assistantSeq"
                                send(VoiceFeature.Action.CallEvent(VoiceCallEvent.AssistantDelta(id, event.text)))
                                send(VoiceFeature.Action.CallEvent(VoiceCallEvent.AssistantDone(id, event.text)))
                            }
                            JarvisCallEvent.PlaybackFinished ->
                                send(VoiceFeature.Action.CallEvent(VoiceCallEvent.AssistantPlaybackFinished))
                            is JarvisCallEvent.Failed -> {
                                send(VoiceFeature.Action.CallEnded(errorMessage = event.message))
                                closing.complete(Unit)
                            }
                            is JarvisCallEvent.Closed -> {
                                send(VoiceFeature.Action.CallEnded(errorMessage = null))
                                closing.complete(Unit)
                            }
                        }
                    }
                }
                // Debug-only on emulators/CI: feed PCM files into the utterance pipeline when
                // the microphone input is silent. Ignored by non-debuggable (release) builds.
                val debugFeeder = if (debugFiles.isNotEmpty()) {
                    launch {
                        val queue = ArrayDeque(debugFiles)
                        var lastPhase: JarvisCallCoordinator.Phase? = null
                        call.ui.collect { snapshot ->
                            if (snapshot.phase != lastPhase) {
                                lastPhase = snapshot.phase
                                val feed = (snapshot.phase == JarvisCallCoordinator.Phase.listening ||
                                    snapshot.phase == JarvisCallCoordinator.Phase.answering) && queue.isNotEmpty()
                                if (feed) {
                                    val name = queue.removeFirst()
                                    launch {
                                        delay(450)
                                        val pcm = runCatching {
                                            withContext(Dispatchers.IO) { File(app.filesDir, name).readBytes() }
                                        }.getOrNull()
                                        if (pcm != null && pcm.isNotEmpty()) {
                                            AppLog.voice.notice { "Jarvis test pcm feed bytes=${pcm.size}" }
                                            call.feedTestUtterance(pcm)
                                        }
                                    }
                                }
                            }
                        }
                    }
                } else null
                call.start()
                closing.await()
                debugFeeder?.cancel()
                collector.cancel()
                call.end("closed")
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } finally {
            JarvisWakeControl.setCallActive(false)
            withContext(NonCancellable) {
                coordinator?.let {
                    controller.detach(it)
                    it.end("ended")
                }
            }
        }
    }.cancellable(VoiceFeature.CancelID.Call, cancelInFlight = true)
    return Reduced(next, effect)
}

private fun debugJarvisPcmFiles(app: Context): List<String> {
    if ((app.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) == 0) return emptyList()
    return runCatching {
        val list = File(app.filesDir, "jarvis-test-pcm.txt")
        if (list.isFile) list.readLines().map { it.trim() }.filter { it.isNotEmpty() } else emptyList()
    }.getOrDefault(emptyList())
}
