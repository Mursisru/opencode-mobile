package ai.opencode.feature.voice.jarvis

import ai.opencode.core.log.AppLog
import ai.opencode.feature.voice.VoiceAudioLevels
import ai.opencode.server.OpenCodeLiveContentEvent
import ai.opencode.server.OpenCodeServer
import ai.opencode.server.OpenCodeServerEvent
import ai.opencode.server.live.jarvisAsk
import ai.opencode.server.live.jarvisInterrupt
import ai.opencode.server.live.jarvisPing
import ai.opencode.server.live.jarvisQuestionReply
import ai.opencode.server.live.jarvisServerEvents
import ai.opencode.server.live.jarvisSpeak
import ai.opencode.server.live.jarvisTranscribe
import ai.opencode.server.live.jarvisVoiceState
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.AudioEffect
import android.media.audiofx.NoiseSuppressor
import android.util.Base64
import java.io.File
import kotlin.coroutines.resume
import kotlin.math.max
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** Semantic events from the Jarvis backend, mapped by VoiceFeature onto its call state. */
sealed interface JarvisCallEvent {
    data object Connected : JarvisCallEvent
    data class UserTranscript(val text: String) : JarvisCallEvent
    data class AssistantPhrase(val text: String) : JarvisCallEvent
    data object PlaybackFinished : JarvisCallEvent
    data class Failed(val message: String) : JarvisCallEvent
    data class Closed(val reason: String) : JarvisCallEvent
}

/**
 * Runs one Jarvis voice call on the phone against the paired computer's `jarvis` plugin:
 * AudioRecord + VAD -> `transcribe` -> `ask`, SSE `session.text.*`/`execution.*` -> phrase
 * captions -> inline `speak` audio. Ordinary speech never barges in: while the assistant
 * speaks/works, only stop commands ("стоп", "остановись", ...) interrupt and completion
 * commands ("заверши разговор", "заверши чат", "завершись", ...) end the call.
 */
class JarvisCallCoordinator(
    private val server: OpenCodeServer,
    private val directory: String?,
    private val sessionID: String,
    private val cacheDir: File,
    private val context: Context,
    private val scope: CoroutineScope,
    private val levels: VoiceAudioLevels,
    private val options: JarvisCallOptions = JarvisCallOptions(),
) {
    private var savedAudioMode: Int? = null
    private var savedSpeakerphone: Boolean? = null
    enum class Phase { connecting, greeting, listening, transcribing, thinking, speaking, answering, error, ended }

    data class UiState(
        val phase: Phase = Phase.connecting,
        val caption: String = "",
        val previousCaption: String = "",
        val userText: String = "",
        val question: String? = null,
        val error: String? = null,
    )

    private val _ui = MutableStateFlow(UiState())
    val ui: StateFlow<UiState> = _ui.asStateFlow()

    private val _events = MutableSharedFlow<JarvisCallEvent>(extraBufferCapacity = 64)
    val events: SharedFlow<JarvisCallEvent> = _events.asSharedFlow()

    @Volatile private var ended = false
    @Volatile private var muted = false

    private fun emitEvent(event: JarvisCallEvent) {
        _events.tryEmit(event)
    }

    fun setMuted(value: Boolean) {
        if (muted == value) return
        muted = value
        levels.isMuted = value
        if (value) levels.setLevels(0f, levels.snapshot().assistant)
        AppLog.voice.notice { if (value) "Jarvis microphone muted (capture off)" else "Jarvis microphone unmuted" }
    }
    private var started = false
    private var eventsJob: Job? = null
    private var captureJob: Job? = null
    private var speakJob: Job? = null
    private val synthJobs = ArrayList<Job>()
    private var speakLoopSeq = 0
    private var turnJob: Job? = null
    @Volatile private var captureMode = JarvisVad.Mode.off
    @Volatile private var currentRecord: AudioRecord? = null
    private var currentPlayer: MediaPlayer? = null
    private var playerSeq = 0

    private val speechQueue = ArrayDeque<SpeechWork>()
    private val pendingSynth = ArrayDeque<SynthTask>()
    private val synthCache = object : LinkedHashMap<String, ByteArray>(SYNTH_CACHE_LIMIT, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, ByteArray>?): Boolean = size > SYNTH_CACHE_LIMIT
    }
    private val parts = HashMap<String, PartState>()
    private val vad = JarvisVad(silenceMs = options.vadSilence.ms)

    private class PartState {
        val buffer = JarvisSpeech.PhraseBuffer()
        var text: String = ""
    }

    private inner class SpeechWork(val phrase: JarvisPhrase) {
        val segments: List<JarvisSpeechSegment> = JarvisSpeech.speechParts(phrase.raw, options.sileroVoice.rawValue)
        val audio: List<CompletableDeferred<ByteArray?>> = List(segments.size) { CompletableDeferred() }
    }

    private class SynthTask(val work: SpeechWork, val index: Int, val key: String, val segment: JarvisSpeechSegment)

    private class PendingQuestion(val id: String, val labels: List<String>)

    private var replyPending = false
    private var awaitingAnswer = false
    private var pendingQuestion: PendingQuestion? = null
    private var executionEnded = false

    fun start() {
        if (started || ended) return
        started = true
        scope.launch { startInternal() }
    }

    private suspend fun startInternal() {
        try {
            enterCallAudio()
            levels.reset()
            levels.isMuted = false
            _ui.update { it.copy(phase = Phase.connecting) }
            val ping = jarvisPing(server, directory)
            AppLog.voice.notice { "Jarvis call ping ok version=${ping.version}" }
            jarvisVoiceState(server, directory, true, sessionID)
            emitEvent(JarvisCallEvent.Connected)
            eventsJob = scope.launch { eventsLoop() }
            _ui.update { it.copy(phase = Phase.greeting, caption = GREETING) }
            emitEvent(JarvisCallEvent.AssistantPhrase(GREETING))
            try {
                try {
                    val said = jarvisSpeak(server, directory, GREETING, "silero", options.sileroVoice.rawValue)
                    AppLog.voice.notice { "Jarvis call greeting ok chars=${GREETING.length} audio=${said.audioBase64.length} ms=${said.ms}" }
                    if (!ended && said.audioBase64.isNotEmpty()) {
                        playWav(Base64.decode(said.audioBase64, Base64.DEFAULT))
                    }
                } catch (cancel: CancellationException) {
                    throw cancel
                } catch (error: Exception) {
                    AppLog.voice.error { "Jarvis greeting failed: ${error.javaClass.simpleName}" }
                }
            } finally {
                levels.clearAssistant()
                emitEvent(JarvisCallEvent.PlaybackFinished)
            }
            if (ended) return
            startCapture()
            resumeListening()
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            AppLog.voice.error { "Jarvis call failed: ${error.javaClass.simpleName}" }
            val message = error.message?.take(160) ?: error.javaClass.simpleName
            _ui.update { it.copy(phase = Phase.error, error = message) }
            emitEvent(JarvisCallEvent.Failed(message))
        }
    }

    fun interrupt() {
        if (ended) return
        when (_ui.value.phase) {
            Phase.speaking, Phase.thinking, Phase.transcribing -> {
                AppLog.voice.notice { "Jarvis interrupt from screen" }
                stopAssistant(interrupt = true)
            }
            else -> {}
        }
    }

    /** Debug-only entry (debuggable builds): feeds PCM16 as if the VAD had finished an utterance. */
    internal fun feedTestUtterance(pcm: ByteArray) {
        if (!ended) onUtterance(pcm)
    }

    fun end(reason: String = "user") {
        if (ended) return
        ended = true
        exitCallAudio()
        captureMode = JarvisVad.Mode.off
        clearSpeechPipeline()
        eventsJob?.cancel(); eventsJob = null
        turnJob?.cancel(); turnJob = null
        captureJob?.cancel(); captureJob = null
        currentRecord?.let { runCatching { it.stop() } }
        stopPlayer()
        levels.reset()
        val question = pendingQuestion
        pendingQuestion = null
        awaitingAnswer = false
        replyPending = false
        executionEnded = false
        _ui.update { it.copy(phase = Phase.ended) }
        cleanupScope.launch {
            if (question != null) {
                runCatching { jarvisQuestionReply(server, directory, question.id, cancelled = true, reason = reason) }
            }
            runCatching { jarvisVoiceState(server, directory, false, sessionID) }
        }
        AppLog.voice.notice { "Jarvis call ended reason=$reason" }
    }

    // Same audio route as the native voice call: voice-communication mode on the loudspeaker
    // (unless a headset is connected), so the platform echo canceller can cancel our own TTS
    // from the microphone and ordinary speech is never mistaken for a voice command.
    private fun enterCallAudio() {
        val manager = context.getSystemService(AudioManager::class.java) ?: return
        runCatching {
            if (savedAudioMode == null) savedAudioMode = manager.mode
            manager.mode = AudioManager.MODE_IN_COMMUNICATION
            val external = manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS).any { device ->
                device.type in EXTERNAL_OUTPUT_TYPES
            }
            if (!external) {
                @Suppress("DEPRECATION")
                savedSpeakerphone = manager.isSpeakerphoneOn
                @Suppress("DEPRECATION")
                manager.isSpeakerphoneOn = true
            }
        }
    }

    private fun exitCallAudio() {
        val manager = context.getSystemService(AudioManager::class.java) ?: return
        runCatching {
            savedSpeakerphone?.let {
                @Suppress("DEPRECATION")
                manager.isSpeakerphoneOn = it
            }
            savedAudioMode?.let { manager.mode = it }
        }
        savedAudioMode = null
        savedSpeakerphone = null
    }

    // --- Server events ---

    private suspend fun eventsLoop() {
        while (!ended) {
            try {
                jarvisServerEvents(server).collect { event -> handleEvent(event) }
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (error: Exception) {
                AppLog.voice.error { "Jarvis SSE error: ${error.javaClass.simpleName}" }
            }
            if (!ended) delay(1500)
        }
    }

    private suspend fun handleEvent(event: OpenCodeServerEvent) {
        if (ended) return
        when (event) {
            is OpenCodeServerEvent.ContentBatch ->
                if (event.sessionID == sessionID) event.events.forEach { handleContent(it) }
            is OpenCodeServerEvent.ExecutionStarted -> if (event.sessionID == sessionID) {
                AppLog.voice.notice { "Jarvis execution started" }
            }
            is OpenCodeServerEvent.ExecutionEnded -> if (event.sessionID == sessionID) onExecutionEnded()
            is OpenCodeServerEvent.PluginRpc -> handlePluginEvent(event)
            else -> {}
        }
    }

    private fun handlePluginEvent(event: OpenCodeServerEvent.PluginRpc) {
        when (event.type) {
            "rpc.jarvis.stop" -> {
      val sid = event.data.str("sessionID")
      if (sid.isNullOrEmpty() || sid == sessionID) {
        AppLog.voice.notice { "Jarvis stop tool" }
        if (!ended) handleLocalStop()
      }
    }
    "rpc.jarvis.turnOff" -> {
                val sid = event.data.str("sessionID")
                if (sid.isNullOrEmpty() || sid == sessionID) remoteClose("turnOff")
            }
            "rpc.jarvis.newSession" -> {
                val sid = event.data.str("sessionID")
                if (sid.isNullOrEmpty() || sid == sessionID) remoteClose("newSession")
            }
            "rpc.jarvis.question" -> handleQuestion(event.data)
        }
    }

    private fun remoteClose(reason: String) {
        if (ended) return
        AppLog.voice.notice { "Jarvis call closed by server reason=$reason" }
        end(reason)
        emitEvent(JarvisCallEvent.Closed(reason))
    }

    private fun handleQuestion(data: JsonElement?) {
        val obj = data as? JsonObject ?: return
        val id = obj.str("id") ?: return
        val questionSession = obj.str("sessionID").orEmpty()
        if (questionSession.isNotEmpty() && questionSession != sessionID) return
        val question = obj.str("question")?.trim().orEmpty()
        if (question.isEmpty()) return
        val labels = (obj["options"] as? JsonArray)?.mapNotNull { option ->
            (option as? JsonObject)?.str("label")?.trim()?.takeIf { it.isNotEmpty() }
        } ?: emptyList()
        val spoken = if (labels.isEmpty()) question else "$question Варианты: ${labels.joinToString(", ")}."
        AppLog.voice.notice { "Jarvis question options=${labels.size}" }
        captureMode = JarvisVad.Mode.busy
        pendingQuestion = PendingQuestion(id, labels)
        awaitingAnswer = true
        _ui.update { it.copy(question = question, phase = if (it.phase == Phase.speaking) it.phase else Phase.thinking) }
        enqueuePhrase(JarvisPhrase(display = question, raw = spoken))
    }

    private fun handleContent(event: OpenCodeLiveContentEvent) {
        when (event) {
            is OpenCodeLiveContentEvent.TextStarted -> part(event.messageID, event.ordinal)
            is OpenCodeLiveContentEvent.TextDelta -> {
                val state = part(event.messageID, event.ordinal)
                val accumulated = event.accumulatedText
                val added = when {
                    accumulated != null && accumulated.startsWith(state.text) -> accumulated.substring(state.text.length)
                    accumulated != null && state.text.isEmpty() -> accumulated
                    accumulated != null -> event.delta
                    else -> event.delta
                }
                if (added.isNotEmpty()) {
                    state.text += added
                    emit(state.buffer.append(added))
                }
            }
            is OpenCodeLiveContentEvent.TextEnded -> {
                val state = part(event.messageID, event.ordinal)
                val full = event.text
                if (full.isNotEmpty()) {
                    when {
                        state.text.isEmpty() -> {
                            state.text = full
                            emit(state.buffer.append(full))
                        }
                        full.startsWith(state.text) -> {
                            val tail = full.substring(state.text.length)
                            state.text = full
                            if (tail.isNotEmpty()) emit(state.buffer.append(tail))
                        }
                        state.text.startsWith(full) -> {}
                        else -> {
                            // Diverged stream (reconnect / dropped delta): emit the missing tail after
                            // the shared prefix instead of silently dropping the rest of the reply.
                            var common = 0
                            val limit = minOf(state.text.length, full.length)
                            while (common < limit && state.text[common] == full[common]) common++
                            val tail = full.substring(common)
                            state.text = full
                            if (tail.isNotEmpty()) emit(state.buffer.append(tail))
                        }
                    }
                }
                emit(state.buffer.flush())
                parts.remove(key(event.messageID, event.ordinal))
            }
            else -> {}
        }
    }

    private fun key(messageID: String, ordinal: Int): String = "$messageID:$ordinal"

    private fun part(messageID: String, ordinal: Int): PartState =
        parts.getOrPut(key(messageID, ordinal)) { PartState() }

    private fun emit(phrases: List<JarvisPhrase>) {
        for (phrase in phrases) enqueuePhrase(phrase)
    }

    private fun onExecutionEnded() {
        if (!replyPending && !awaitingAnswer) return
        executionEnded = true
        if (awaitingAnswer) {
            // The question tool finished/timed out before we answered.
            pendingQuestion = null
            awaitingAnswer = false
        }
        if (speakJob?.isActive != true) finishTurn()
    }

    private fun finishTurn() {
        replyPending = false
        awaitingAnswer = false
        pendingQuestion = null
        executionEnded = false
        parts.clear()
        if (ended) return
        _ui.update { it.copy(phase = Phase.listening, question = null) }
        captureMode = JarvisVad.Mode.listening
    }

    // --- Phrases and TTS playback ---

    private fun enqueuePhrase(phrase: JarvisPhrase) {
        if (ended || phrase.display.isEmpty()) return
        val work = SpeechWork(phrase)
        for ((index, segment) in work.segments.withIndex()) {
            val key = synthKey(segment)
            val cached = synthCache[key]
            if (cached != null) {
                work.audio[index].complete(cached)
            } else {
                pendingSynth.addLast(SynthTask(work, index, key, segment))
            }
        }
        speechQueue.addLast(work)
        pumpSynthesis()
        if (speakJob?.isActive != true) launchSpeakLoop()
    }

    private fun launchSpeakLoop() {
        val id = ++speakLoopSeq
        speakJob = scope.launch { speakLoop(id) }
    }

    private fun synthKey(segment: JarvisSpeechSegment): String = "${segment.engine}|${segment.voice}|${segment.text}"

    // Synthesizes ahead of playback in arrival order: while one phrase is playing, the next
    // segments (including later English sentences after Piper startup) are already being made.
    // Without this, each Piper sentence left a multi-second silence that invited accidental
    // noise and dropped the rest of the reply.
    private fun pumpSynthesis() {
        if (ended) return
        synthJobs.removeAll { !it.isActive }
        while (synthJobs.size < SYNTH_CONCURRENCY && pendingSynth.isNotEmpty()) {
            synthJobs.add(
                scope.launch {
                    while (!ended) {
                        val task = pendingSynth.removeFirstOrNull() ?: break
                        val audio = try {
                            synthesize(task.segment)
                        } catch (cancel: CancellationException) {
                            throw cancel
                        } catch (_: Exception) {
                            null
                        }
                        if (audio != null && audio.isNotEmpty()) synthCache[task.key] = audio
                        task.work.audio[task.index].complete(audio)
                    }
                },
            )
        }
    }

    private fun cancelSynth() {
        for (job in synthJobs) job.cancel()
        synthJobs.clear()
    }

    private fun clearSpeechPipeline() {
        speakLoopSeq++
        pendingSynth.clear()
        speechQueue.clear()
        cancelSynth()
        speakJob?.cancel(); speakJob = null
    }

    private suspend fun speakLoop(id: Int) {
        var completed = false
        try {
            while (!ended) {
                val work = speechQueue.removeFirstOrNull() ?: break
                val phrase = work.phrase
                captureMode = JarvisVad.Mode.speaking
                emitEvent(JarvisCallEvent.AssistantPhrase(phrase.display))
                _ui.update { state ->
                    val previous = if (state.caption.isNotEmpty() && state.caption != phrase.display) state.caption else state.previousCaption
                    state.copy(phase = Phase.speaking, caption = phrase.display, previousCaption = previous)
                }
                for (index in work.segments.indices) {
                    if (ended) break
                    val audio = work.audio[index].await() ?: continue
                    if (ended) break
                    playWav(audio)
                }
            }
            completed = true
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            AppLog.voice.error { "Jarvis speak failed: ${error.javaClass.simpleName}" }
            pendingSynth.clear()
            speechQueue.clear()
            cancelSynth()
            completed = true
        } finally {
            if (id == speakLoopSeq) {
                if (!ended && completed && speechQueue.isNotEmpty()) {
                    launchSpeakLoop()
                } else {
                    speakJob = null
                    if (completed && !ended && speechQueue.isEmpty()) onSpeechDrained()
                }
            }
        }
    }

    private suspend fun synthesize(segment: JarvisSpeechSegment): ByteArray? {
        val result = try {
            jarvisSpeak(server, directory, segment.text, segment.engine, segment.voice)
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            AppLog.voice.error { "Jarvis TTS failed engine=${segment.engine}: ${error.javaClass.simpleName}" }
            if (segment.engine == "piper") {
                try {
                    val fallback = JarvisSpeech.transliterateLatinRu(segment.text)
                    jarvisSpeak(server, directory, fallback, "silero", options.sileroVoice.rawValue)
                } catch (cancel: CancellationException) {
                    throw cancel
                } catch (fallbackError: Exception) {
                    AppLog.voice.error { "Jarvis TTS fallback failed: ${fallbackError.javaClass.simpleName}" }
                    return null
                }
            } else {
                return null
            }
        }
        if (result.audioBase64.isEmpty()) return null
        return try {
            Base64.decode(result.audioBase64, Base64.DEFAULT)
        } catch (_: Exception) {
            null
        }
    }

    private fun onSpeechDrained() {
        if (ended) return
        levels.clearAssistant()
        emitEvent(JarvisCallEvent.PlaybackFinished)
        if (awaitingAnswer && pendingQuestion != null) {
            _ui.update { it.copy(phase = Phase.answering) }
            captureMode = JarvisVad.Mode.listening
            return
        }
        if (replyPending) {
            if (executionEnded) {
                finishTurn()
            } else {
                captureMode = JarvisVad.Mode.listening
                _ui.update { state -> if (state.phase == Phase.speaking) state.copy(phase = Phase.thinking) else state }
            }
            return
        }
        resumeListening()
    }

    private fun resumeListening() {
        if (ended) return
        _ui.update { it.copy(phase = Phase.listening) }
        captureMode = JarvisVad.Mode.listening
    }

    private fun resumeAfterFailure() {
        if (ended) return
        replyPending = false
        executionEnded = false
        if (awaitingAnswer && pendingQuestion != null) {
            _ui.update { it.copy(phase = Phase.answering) }
        } else {
            _ui.update { it.copy(phase = Phase.listening) }
        }
        captureMode = JarvisVad.Mode.listening
    }

    private fun stopAssistant(interrupt: Boolean) {
        clearSpeechPipeline()
        turnJob?.cancel(); turnJob = null
        stopPlayer()
        levels.clearAssistant()
        emitEvent(JarvisCallEvent.PlaybackFinished)
        parts.clear()
        val question = pendingQuestion
        pendingQuestion = null
        awaitingAnswer = false
        replyPending = false
        executionEnded = false
        _ui.update { it.copy(phase = Phase.listening, question = null) }
        captureMode = JarvisVad.Mode.listening
        if (question != null) {
            scope.launch { runCatching { jarvisQuestionReply(server, directory, question.id, cancelled = true, reason = "interrupted") } }
        }
        if (interrupt) {
            scope.launch { runCatching { jarvisInterrupt(server, directory, sessionID) } }
        }
    }

    private suspend fun playWav(bytes: ByteArray) {
        val seq = ++playerSeq
        val file = File(cacheDir, "jarvis-tts-$seq.wav")
        val player = MediaPlayer()
        val prepared = withContext(Dispatchers.IO) {
            runCatching {
                file.writeBytes(bytes)
                player.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build(),
                )
                player.setDataSource(file.absolutePath)
                player.prepare()
                true
            }.getOrDefault(false)
        }
        if (!prepared) {
            runCatching { player.release() }
            file.delete()
            return
        }
        currentPlayer = player
        val wav = parseWav(bytes)
        val levelJob = if (wav != null) {
            scope.launch {
                while (currentPlayer === player) {
                    val position = runCatching { player.currentPosition }.getOrNull() ?: break
                    val frame = (position.coerceAtLeast(0).toLong() * wav.sampleRate / 1000L).toInt()
                    if (frame >= wav.samples.size) break
                    val count = (wav.sampleRate / 20).coerceAtLeast(1).coerceAtMost(wav.samples.size - frame)
                    levels.updateAssistant(wav.samples, frame, count)
                    delay(40)
                }
            }
        } else null
        try {
            suspendCancellableCoroutine<Unit> { cont ->
                fun finish() {
                    if (cont.isActive) cont.resume(Unit)
                }
                player.setOnCompletionListener { finish() }
                player.setOnErrorListener { _, _, _ ->
                    finish()
                    true
                }
                cont.invokeOnCancellation {
                    runCatching { player.release() }
                    file.delete()
                }
                player.start()
            }
        } finally {
            levelJob?.cancel()
            levels.clearAssistant()
            if (currentPlayer === player) currentPlayer = null
            runCatching { player.release() }
            file.delete()
        }
    }

    private fun stopPlayer() {
        val player = currentPlayer
        currentPlayer = null
        if (player != null) {
            runCatching { player.stop() }
            runCatching { player.release() }
        }
    }

    // --- Microphone capture and utterances ---

    private fun startCapture() {
        if (captureJob?.isActive == true) return
        captureMode = JarvisVad.Mode.busy
        captureJob = scope.launch(Dispatchers.IO) {
            // One recording cycle: while muted the AudioRecord is released entirely and
            // reopened on unmute, so the system microphone indicator turns off.
            while (isActive && !ended) {
                if (muted) {
                    delay(120)
                    continue
                }
                var record: AudioRecord? = null
                var effects: List<AudioEffect> = emptyList()
                try {
                    val sampleRate = 16_000
                    val chunkFrames = 320 // 20 ms
                    val minBuf = AudioRecord.getMinBufferSize(sampleRate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
                    val bufBytes = max(max(minBuf, 0), chunkFrames * 2 * 8)
                    record = AudioRecord.Builder()
                        .setAudioSource(MediaRecorder.AudioSource.VOICE_COMMUNICATION)
                        .setAudioFormat(
                            AudioFormat.Builder()
                                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                                .setSampleRate(sampleRate)
                                .setChannelMask(AudioFormat.CHANNEL_IN_MONO)
                                .build(),
                        )
                        .setBufferSizeInBytes(bufBytes)
                        .build()
                    currentRecord = record
                    if (record.state != AudioRecord.STATE_INITIALIZED) error("not initialized")
                    val createdEffects = ArrayList<AudioEffect>()
                    val audioSession = record.audioSessionId
                    if (AcousticEchoCanceler.isAvailable()) {
                        AcousticEchoCanceler.create(audioSession)?.let { it.enabled = true; createdEffects += it }
                    }
                    if (NoiseSuppressor.isAvailable()) {
                        NoiseSuppressor.create(audioSession)?.let { it.enabled = true; createdEffects += it }
                    }
                    effects = createdEffects
                    record.startRecording()
                    if (record.recordingState != AudioRecord.RECORDSTATE_RECORDING) error("not recording")
                    AppLog.voice.notice { "Jarvis capture started sr=$sampleRate aec=${effects.isNotEmpty()}" }
                    val samples = ShortArray(chunkFrames)
                    var appliedMode = JarvisVad.Mode.off
                    var levelChunks = 0
                    var levelPeak = 0.0
                    while (isActive && !ended && !muted) {
                        val read = record.read(samples, 0, chunkFrames, AudioRecord.READ_BLOCKING)
                        if (read <= 0) {
                            if (read < 0) {
                                AppLog.voice.error { "Jarvis capture read error $read" }
                                break
                            }
                            continue
                        }
                        val mode = captureMode
                        if (mode != appliedMode) {
                            vad.setMode(mode)
                            appliedMode = mode
                        }
                        val chunkBytes = ByteArray(read * 2)
                        for (i in 0 until read) {
                            val sample = samples[i].toInt()
                            chunkBytes[i * 2] = (sample and 0xff).toByte()
                            chunkBytes[i * 2 + 1] = ((sample shr 8) and 0xff).toByte()
                        }
                        levels.updateUser(chunkBytes)
                        // One diagnostic line per call: whether the microphone delivers any energy at all.
                        if (levelChunks < 100) {
                            levelPeak = max(levelPeak, JarvisVad.rms(samples.copyOf(read)))
                            levelChunks++
                            if (levelChunks == 100) AppLog.voice.notice { "Jarvis capture peak=${levelPeak.toInt()}" }
                        }
                        val assistant = levels.snapshot().assistant
                        for (event in vad.feed(samples, read, assistant)) {
                            when (event) {
                                is JarvisVad.Event.Utterance -> {
                                    val duringSpeech = mode == JarvisVad.Mode.speaking
                                    captureMode = JarvisVad.Mode.busy
                                    val pcm = event.pcm
                                    scope.launch(Dispatchers.Main) { onUtterance(pcm, duringSpeech) }
                                }
                            }
                        }
                    }
                } catch (cancel: CancellationException) {
                    throw cancel
                } catch (error: Exception) {
                    AppLog.voice.error { "Jarvis capture failed: ${error.javaClass.simpleName}" }
                    delay(1200)
                } finally {
                    vad.setMode(JarvisVad.Mode.off)
                    for (effect in effects) runCatching { effect.release() }
                    runCatching { record?.stop() }
                    runCatching { record?.release() }
                    if (currentRecord === record) currentRecord = null
                    levels.setLevels(0f, levels.snapshot().assistant)
                    val mutedNow = muted && !ended
                    AppLog.voice.notice {
                        if (mutedNow) "Jarvis capture stopped (microphone off)" else "Jarvis capture stopped"
                    }
                }
            }
        }
    }

    private fun onUtterance(pcm: ByteArray, duringSpeech: Boolean = false) {
        if (ended) return
        captureMode = JarvisVad.Mode.busy
        val busy = duringSpeech || replyPending || awaitingAnswer ||
            _ui.value.phase == Phase.speaking || _ui.value.phase == Phase.thinking ||
            _ui.value.phase == Phase.transcribing
        if (!busy) {
            _ui.update { it.copy(phase = Phase.transcribing, error = null) }
        }
        AppLog.voice.notice {
            if (duringSpeech) "Jarvis speech candidate ms=${pcm.size / 32}"
            else "Jarvis utterance ms=${pcm.size / 32}"
        }
        turnJob?.cancel()
        turnJob = scope.launch {
            val text = try {
                val wav = JarvisVad.pcm16ToWav(pcm)
                val encoded = Base64.encodeToString(wav, Base64.NO_WRAP)
                val result = jarvisTranscribe(
                    server,
                    directory,
                    encoded,
                    "audio/wav",
                    "ru",
                    options.sttEngine.rawValue,
                    options.groqModel.rawValue,
                )
                result.text.trim()
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (error: Exception) {
                AppLog.voice.error { "Jarvis transcribe failed: ${error.javaClass.simpleName}" }
                if (busy) {
                    restoreCaptureAfterBusyUtterance()
                } else {
                    _ui.update { it.copy(error = error.message?.take(120)) }
                    resumeAfterFailure()
                }
                return@launch
            }
            if (ended) return@launch
            AppLog.voice.notice { "Jarvis heard chars=${text.length}" }
            if (text.isEmpty()) {
                if (busy) restoreCaptureAfterBusyUtterance() else resumeAfterFailure()
                return@launch
            }
            if (JarvisSpeech.isHangupPhrase(text)) {
                AppLog.voice.notice { "Jarvis hangup phrase" }
                emitEvent(JarvisCallEvent.UserTranscript(text))
                hangupByVoice()
                return@launch
            }
            if (JarvisSpeech.isStopPhrase(text)) {
                AppLog.voice.notice { "Jarvis stop phrase" }
                emitEvent(JarvisCallEvent.UserTranscript(text))
                handleLocalStop()
                return@launch
            }
            if (duringSpeech) {
                // No voice barge-in: only stop/end commands act while the assistant speaks.
                AppLog.voice.notice { "Jarvis utterance ignored while busy (no barge-in)" }
                restoreCaptureAfterBusyUtterance()
                return@launch
            }
            val question = pendingQuestion
            if (awaitingAnswer && question != null) {
                emitEvent(JarvisCallEvent.UserTranscript(text))
                val option = JarvisSpeech.matchOption(text, question.labels)
                _ui.update { it.copy(userText = text, phase = Phase.thinking, error = null) }
                pendingQuestion = null
                awaitingAnswer = false
                captureMode = JarvisVad.Mode.busy
                AppLog.voice.notice { "Jarvis question answer chars=${text.length} matched=${option != null}" }
                try {
                    jarvisQuestionReply(
                        server,
                        directory,
                        question.id,
                        answer = option ?: text,
                        selected = if (option != null) listOf(option) else emptyList(),
                    )
                } catch (cancel: CancellationException) {
                    throw cancel
                } catch (error: Exception) {
                    AppLog.voice.error { "Jarvis question reply failed: ${error.javaClass.simpleName}" }
                    _ui.update { it.copy(error = error.message?.take(120)) }
                    resumeAfterFailure()
                    return@launch
                }
                replyPending = true
                executionEnded = false
                captureMode = JarvisVad.Mode.listening
                return@launch
            }
            if (replyPending || _ui.value.phase == Phase.speaking) {
                // No voice barge-in: only stop/end commands act while the assistant is busy.
                AppLog.voice.notice { "Jarvis utterance ignored while busy (no barge-in)" }
                restoreCaptureAfterBusyUtterance()
                return@launch
            }
            emitEvent(JarvisCallEvent.UserTranscript(text))
            _ui.update {
                it.copy(userText = text, phase = Phase.thinking, caption = "", previousCaption = "", question = null, error = null)
            }
            replyPending = true
            executionEnded = false
            parts.clear()
            try {
                val ok = jarvisAsk(server, directory, sessionID, text, delivery = "steer")
                if (!ok) {
                    AppLog.voice.error { "Jarvis ask returned false" }
                    resumeAfterFailure()
                } else {
                    // Keep listening while the assistant works so "стоп" and completion commands work.
                    captureMode = JarvisVad.Mode.listening
                }
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (error: Exception) {
                AppLog.voice.error { "Jarvis ask failed: ${error.javaClass.simpleName}" }
                _ui.update { it.copy(error = error.message?.take(120)) }
                resumeAfterFailure()
            }
        }
    }

    /** Restores the VAD mode after a busy-time utterance that was not a stop/end command. */
    private fun restoreCaptureAfterBusyUtterance() {
        if (ended) return
        captureMode = if (_ui.value.phase == Phase.speaking) {
            JarvisVad.Mode.speaking
        } else {
            JarvisVad.Mode.listening
        }
    }

    private fun stopSpeakingLocally() {
        clearSpeechPipeline()
        stopPlayer()
        parts.clear()
        executionEnded = false
        levels.clearAssistant()
    }

    private fun handleLocalStop() {
        val question = pendingQuestion
        pendingQuestion = null
        awaitingAnswer = false
        replyPending = false
        stopSpeakingLocally()
        _ui.update { it.copy(phase = Phase.thinking, question = null, error = null) }
        captureMode = JarvisVad.Mode.busy
        scope.launch { runCatching { jarvisInterrupt(server, directory, sessionID) } }
        if (question != null) {
            scope.launch { runCatching { jarvisQuestionReply(server, directory, question.id, cancelled = true, reason = "stopped") } }
        }
        enqueuePhrase(JarvisPhrase(display = STOP_REPLY, raw = STOP_REPLY))
    }

    private fun hangupByVoice() {
        stopSpeakingLocally()
        val question = pendingQuestion
        pendingQuestion = null
        awaitingAnswer = false
        replyPending = false
        end("voice-command")
        if (question != null) {
            scope.launch { runCatching { jarvisQuestionReply(server, directory, question.id, cancelled = true, reason = "hangup") } }
        }
        emitEvent(JarvisCallEvent.Closed("voice-command"))
    }

    companion object {
        const val GREETING = "Джарвис на связи. Слушаю."
        const val STOP_REPLY = "Остановил."
        private const val SYNTH_CACHE_LIMIT = 32
        private const val SYNTH_CONCURRENCY = 3
        private val EXTERNAL_OUTPUT_TYPES = setOf(
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            AudioDeviceInfo.TYPE_BLE_HEADSET,
            AudioDeviceInfo.TYPE_BLE_SPEAKER,
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_USB_DEVICE,
        )
        private val cleanupScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    }
}

private fun JsonElement?.str(name: String): String? =
    ((this as? JsonObject)?.get(name) as? JsonPrimitive)?.contentOrNull

private class WavAudio(val samples: FloatArray, val sampleRate: Int)

/** Mono/16-bit PCM of a synthesized WAV, for driving the call orb's assistant voice signal. */
private fun parseWav(bytes: ByteArray): WavAudio? {
    if (bytes.size < 44 || String(bytes, 0, 4, Charsets.US_ASCII) != "RIFF") return null
    var offset = 12
    var channels = 0
    var sampleRate = 0
    while (offset + 8 <= bytes.size) {
        val id = String(bytes, offset, 4, Charsets.US_ASCII)
        val size = leInt(bytes, offset + 4)
        if (size < 0) return null
        val body = offset + 8
        if (id == "fmt " && body + 16 <= bytes.size) {
            val format = leShort(bytes, body)
            channels = leShort(bytes, body + 2)
            sampleRate = leInt(bytes, body + 4)
            val bits = leShort(bytes, body + 14)
            if (format != 1 || channels !in 1..2 || bits != 16 || sampleRate <= 0) return null
        } else if (id == "data") {
            if (channels == 0 || sampleRate <= 0) return null
            val available = minOf(size, bytes.size - body)
            val frames = available / (2 * channels)
            if (frames <= 0) return null
            val samples = FloatArray(frames)
            var p = body
            for (i in 0 until frames) {
                val raw = leShort(bytes, p).toShort().toInt()
                samples[i] = raw / 32768f
                p += 2 * channels
            }
            return WavAudio(samples, sampleRate)
        }
        offset = body + size + (size and 1)
    }
    return null
}

private fun leShort(b: ByteArray, o: Int): Int =
    (b[o].toInt() and 0xff) or ((b[o + 1].toInt() and 0xff) shl 8)

private fun leInt(b: ByteArray, o: Int): Int =
    (b[o].toInt() and 0xff) or
        ((b[o + 1].toInt() and 0xff) shl 8) or
        ((b[o + 2].toInt() and 0xff) shl 16) or
        ((b[o + 3].toInt() and 0xff) shl 24)
