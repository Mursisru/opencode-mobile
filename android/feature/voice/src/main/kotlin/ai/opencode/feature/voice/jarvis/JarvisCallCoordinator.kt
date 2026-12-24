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
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.util.Base64
import java.io.File
import kotlin.coroutines.resume
import kotlin.math.max
import kotlinx.coroutines.CancellationException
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
 * captions -> inline `speak` audio, with barge-in, stop words, voice questions and auto-listen.
 */
class JarvisCallCoordinator(
    private val server: OpenCodeServer,
    private val directory: String?,
    private val sessionID: String,
    private val cacheDir: File,
    private val scope: CoroutineScope,
    private val levels: VoiceAudioLevels,
) {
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
    private var turnJob: Job? = null
    @Volatile private var captureMode = JarvisVad.Mode.off
    @Volatile private var currentRecord: AudioRecord? = null
    private var currentPlayer: MediaPlayer? = null
    private var playerSeq = 0

    private val phraseQueue = ArrayDeque<JarvisPhrase>()
    private val parts = HashMap<String, PartState>()
    private val vad = JarvisVad()

    private class PartState {
        val buffer = JarvisSpeech.PhraseBuffer()
        var text: String = ""
    }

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
                    val said = jarvisSpeak(server, directory, GREETING, "silero", "eugene")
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
        captureMode = JarvisVad.Mode.off
        phraseQueue.clear()
        eventsJob?.cancel(); eventsJob = null
        speakJob?.cancel(); speakJob = null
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
                        else -> {}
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
        phraseQueue.addLast(phrase)
        if (speakJob?.isActive != true) {
            speakJob = scope.launch { speakLoop() }
        }
    }

    private suspend fun speakLoop() {
        var completed = false
        try {
            while (!ended) {
                val phrase = phraseQueue.removeFirstOrNull() ?: break
                captureMode = JarvisVad.Mode.speaking
                emitEvent(JarvisCallEvent.AssistantPhrase(phrase.display))
                _ui.update { state ->
                    val previous = if (state.caption.isNotEmpty() && state.caption != phrase.display) state.caption else state.previousCaption
                    state.copy(phase = Phase.speaking, caption = phrase.display, previousCaption = previous)
                }
                for (segment in JarvisSpeech.speechParts(phrase.raw)) {
                    if (ended) break
                    val audio = synthesize(segment) ?: continue
                    if (ended) break
                    playWav(audio)
                }
            }
            completed = true
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Exception) {
            AppLog.voice.error { "Jarvis speak failed: ${error.javaClass.simpleName}" }
            completed = true
        } finally {
            if (completed && !ended && phraseQueue.isEmpty()) onSpeechDrained()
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
                    jarvisSpeak(server, directory, fallback, "silero", "eugene")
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
        phraseQueue.clear()
        speakJob?.cancel(); speakJob = null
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
                        .setUsage(AudioAttributes.USAGE_MEDIA)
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
                try {
                    val sampleRate = 16_000
                    val chunkFrames = 320 // 20 ms
                    val minBuf = AudioRecord.getMinBufferSize(sampleRate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
                    val bufBytes = max(max(minBuf, 0), chunkFrames * 2 * 8)
                    record = AudioRecord.Builder()
                        .setAudioSource(MediaRecorder.AudioSource.VOICE_RECOGNITION)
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
                    record.startRecording()
                    if (record.recordingState != AudioRecord.RECORDSTATE_RECORDING) error("not recording")
                    AppLog.voice.notice { "Jarvis capture started sr=$sampleRate" }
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
                        for (event in vad.feed(samples, read)) {
                            when (event) {
                                is JarvisVad.Event.Utterance -> {
                                    captureMode = JarvisVad.Mode.busy
                                    val pcm = event.pcm
                                    scope.launch(Dispatchers.Main) { onUtterance(pcm) }
                                }
                                JarvisVad.Event.BargeIn -> scope.launch(Dispatchers.Main) { onBargeIn() }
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

    private fun onBargeIn() {
        if (ended) return
        if (_ui.value.phase != Phase.speaking) return
        AppLog.voice.notice { "Jarvis barge-in" }
        stopAssistant(interrupt = true)
    }

    private fun onUtterance(pcm: ByteArray) {
        if (ended) return
        captureMode = JarvisVad.Mode.busy
        _ui.update { it.copy(phase = Phase.transcribing, error = null) }
        AppLog.voice.notice { "Jarvis utterance ms=${pcm.size / 32}" }
        turnJob?.cancel()
        turnJob = scope.launch {
            val text = try {
                val wav = JarvisVad.pcm16ToWav(pcm)
                val encoded = Base64.encodeToString(wav, Base64.NO_WRAP)
                val result = jarvisTranscribe(server, directory, encoded, "audio/wav", "ru", "auto")
                result.text.trim()
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (error: Exception) {
                AppLog.voice.error { "Jarvis transcribe failed: ${error.javaClass.simpleName}" }
                _ui.update { it.copy(error = error.message?.take(120)) }
                resumeAfterFailure()
                return@launch
            }
            if (ended) return@launch
            AppLog.voice.notice { "Jarvis heard chars=${text.length}" }
            if (text.isEmpty()) {
                resumeAfterFailure()
                return@launch
            }
            emitEvent(JarvisCallEvent.UserTranscript(text))
            if (JarvisSpeech.isHangupPhrase(text)) {
                AppLog.voice.notice { "Jarvis hangup phrase" }
                hangupByVoice()
                return@launch
            }
            if (JarvisSpeech.isStopPhrase(text)) {
                AppLog.voice.notice { "Jarvis stop phrase" }
                handleLocalStop()
                return@launch
            }
            val question = pendingQuestion
            if (awaitingAnswer && question != null) {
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
            if (replyPending) {
                // The user spoke while the assistant was still working: interrupt the old turn
                // and send this as the new request (steer).
                AppLog.voice.notice { "Jarvis steer while working" }
                replyPending = false
                stopSpeakingLocally()
                pendingQuestion = null
                awaitingAnswer = false
                scope.launch { runCatching { jarvisInterrupt(server, directory, sessionID) } }
            }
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
                    // Keep listening while the assistant works so "стоп" and steering work.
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

    private fun stopSpeakingLocally() {
        phraseQueue.clear()
        speakJob?.cancel(); speakJob = null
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
