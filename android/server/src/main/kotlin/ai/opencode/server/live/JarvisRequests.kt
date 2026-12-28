package ai.opencode.server.live

import ai.opencode.server.OpenCodeServer
import ai.opencode.server.OpenCodeServerEvent
import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.Serializable
import kotlin.time.Duration.Companion.seconds

// Server plugin RPC (`/api/rpc/jarvis/<method>`) used by the mobile Jarvis voice call.
// The plugin runs on the paired computer; audio comes back inline (base64) for playback.

/** Public SSE stream for features outside `:server` (the Jarvis call listens for session text/execution). */
fun jarvisServerEvents(server: OpenCodeServer): Flow<OpenCodeServerEvent> = subscribeEvents(server)

@Serializable
data class JarvisPingResult(val reply: String = "", val version: String = "", val pid: Long = 0)

@Serializable
data class JarvisSpeakResult(val audioBase64: String = "", val mime: String = "", val ms: Long = 0)

@Serializable
data class JarvisTranscribeResult(val text: String = "", val ms: Long = 0, val provider: String = "")

@Serializable
data class JarvisGroqKeyStatusResult(val configured: Boolean = false)

@Serializable
data class JarvisGroqKeyResult(val ok: Boolean = false, val configured: Boolean = false)

@Serializable
data class JarvisOkResult(val ok: Boolean = false)

@Serializable
private data class JarvisPingBody(val input: JarvisPingInput)

@Serializable
private data class JarvisPingInput(val message: String = "")

@Serializable
private data class JarvisPingPayload(val output: JarvisPingResult? = null)

@Serializable
private data class JarvisSpeakBody(val input: JarvisSpeakInput)

@Serializable
private data class JarvisSpeakInput(val text: String, val engine: String = "silero", val voice: String = "eugene", val dir: String = "")

@Serializable
private data class JarvisSpeakPayload(val output: JarvisSpeakResult? = null)

@Serializable
private data class JarvisTranscribeBody(val input: JarvisTranscribeInput)

@Serializable
private data class JarvisTranscribeInput(
    val audioBase64: String,
    val mime: String = "audio/wav",
    val language: String = "ru",
    val engine: String = "auto",
    val groqModel: String = "whisper-large-v3-turbo",
)

@Serializable
private data class JarvisTranscribePayload(val output: JarvisTranscribeResult? = null)

@Serializable
private class JarvisEmptyInput

@Serializable
private data class JarvisEmptyBody(val input: JarvisEmptyInput = JarvisEmptyInput())

@Serializable
private data class JarvisGroqKeyStatusPayload(val output: JarvisGroqKeyStatusResult? = null)

@Serializable
private data class JarvisGroqKeySetBody(val input: JarvisGroqKeySetInput)

@Serializable
private data class JarvisGroqKeySetInput(val key: String)

@Serializable
private data class JarvisGroqKeyPayload(val output: JarvisGroqKeyResult? = null)

@Serializable
private data class JarvisAskBody(val input: JarvisAskInput)

@Serializable
private data class JarvisAskInput(val sessionID: String, val text: String, val delivery: String = "steer", val voice: Boolean = true)

@Serializable
private data class JarvisAskPayload(val output: JarvisOkResult? = null)

@Serializable
private data class JarvisSessionBody(val input: JarvisSessionInput)

@Serializable
private data class JarvisSessionInput(val sessionID: String)

@Serializable
private data class JarvisOkPayload(val output: JarvisOkResult? = null)

@Serializable
private data class JarvisVoiceStateBody(val input: JarvisVoiceStateInput)

@Serializable
private data class JarvisVoiceStateInput(val active: Boolean, val sessionID: String = "", val client: String = "mobile")

@Serializable
private data class JarvisSessionEnsureBody(val input: JarvisSessionEnsureInput)

@Serializable
private data class JarvisSessionEnsureInput(val title: String = "Jarvis")

@Serializable
private data class JarvisSessionEnsureResult(val sessionID: String = "")

@Serializable
private data class JarvisSessionEnsurePayload(val output: JarvisSessionEnsureResult? = null)

@Serializable
data class JarvisQuestionReplyResult(val ok: Boolean = false, val resolved: Boolean = false)

@Serializable
private data class JarvisQuestionReplyBody(val input: JarvisQuestionReplyInput)

@Serializable
private data class JarvisQuestionReplyInput(
    val id: String,
    val answer: String = "",
    val selected: List<String> = emptyList(),
    val cancelled: Boolean = false,
    val reason: String = "",
)

@Serializable
private data class JarvisQuestionReplyPayload(val output: JarvisQuestionReplyResult? = null)

suspend fun jarvisSessionEnsure(server: OpenCodeServer, directory: String?, title: String = "Jarvis"): String {
    val payload = request<JarvisSessionEnsurePayload>(
        "/api/rpc/jarvis/sessionEnsure",
        query = locationQuery(directory),
        method = "POST",
        body = encodedBody(JarvisSessionEnsureBody(JarvisSessionEnsureInput(title))),
        timeout = 20.seconds,
        server = server,
    )
    return payload.output?.sessionID.orEmpty()
}

suspend fun jarvisPing(server: OpenCodeServer, directory: String?, message: String = "ping"): JarvisPingResult {
    val payload = request<JarvisPingPayload>(
        "/api/rpc/jarvis/ping",
        query = locationQuery(directory),
        method = "POST",
        body = encodedBody(JarvisPingBody(JarvisPingInput(message))),
        timeout = 15.seconds,
        server = server,
    )
    return payload.output ?: JarvisPingResult()
}

suspend fun jarvisSpeak(
    server: OpenCodeServer,
    directory: String?,
    text: String,
    engine: String = "silero",
    voice: String = "eugene",
): JarvisSpeakResult {
    val payload = request<JarvisSpeakPayload>(
        "/api/rpc/jarvis/speak",
        query = locationQuery(directory),
        method = "POST",
        body = encodedBody(JarvisSpeakBody(JarvisSpeakInput(text, engine, voice, directory ?: ""))),
        timeout = 120.seconds,
        server = server,
    )
    return payload.output ?: JarvisSpeakResult()
}

suspend fun jarvisTranscribe(
    server: OpenCodeServer,
    directory: String?,
    audioBase64: String,
    mime: String = "audio/wav",
    language: String = "ru",
    engine: String = "auto",
    groqModel: String = "whisper-large-v3-turbo",
): JarvisTranscribeResult {
    val payload = request<JarvisTranscribePayload>(
        "/api/rpc/jarvis/transcribe",
        query = locationQuery(directory),
        method = "POST",
        body = encodedBody(JarvisTranscribeBody(JarvisTranscribeInput(audioBase64, mime, language, engine, groqModel))),
        timeout = 120.seconds,
        server = server,
    )
    return payload.output ?: JarvisTranscribeResult()
}

/** Reads whether the paired computer has a Groq API key saved (Windows DPAPI, shared with the phone). */
suspend fun jarvisGroqKeyStatus(server: OpenCodeServer, directory: String?): JarvisGroqKeyStatusResult {
    val payload = request<JarvisGroqKeyStatusPayload>(
        "/api/rpc/jarvis/groqKeyStatus",
        query = locationQuery(directory),
        method = "POST",
        body = encodedBody(JarvisEmptyBody()),
        timeout = 15.seconds,
        server = server,
    )
    return payload.output ?: JarvisGroqKeyStatusResult()
}

suspend fun jarvisGroqKeySet(server: OpenCodeServer, directory: String?, key: String): JarvisGroqKeyResult {
    val payload = request<JarvisGroqKeyPayload>(
        "/api/rpc/jarvis/groqKeySet",
        query = locationQuery(directory),
        method = "POST",
        body = encodedBody(JarvisGroqKeySetBody(JarvisGroqKeySetInput(key))),
        timeout = 20.seconds,
        server = server,
    )
    return payload.output ?: JarvisGroqKeyResult()
}

suspend fun jarvisGroqKeyClear(server: OpenCodeServer, directory: String?): JarvisGroqKeyResult {
    val payload = request<JarvisGroqKeyPayload>(
        "/api/rpc/jarvis/groqKeyClear",
        query = locationQuery(directory),
        method = "POST",
        body = encodedBody(JarvisEmptyBody()),
        timeout = 15.seconds,
        server = server,
    )
    return payload.output ?: JarvisGroqKeyResult()
}

suspend fun jarvisAsk(
    server: OpenCodeServer,
    directory: String?,
    sessionID: String,
    text: String,
    delivery: String = "steer",
): Boolean {
    val payload = request<JarvisAskPayload>(
        "/api/rpc/jarvis/ask",
        query = locationQuery(directory),
        method = "POST",
        body = encodedBody(JarvisAskBody(JarvisAskInput(sessionID, text, delivery, voice = true))),
        timeout = 20.seconds,
        server = server,
    )
    return payload.output?.ok == true
}

suspend fun jarvisInterrupt(server: OpenCodeServer, directory: String?, sessionID: String): Boolean {
    val payload = request<JarvisOkPayload>(
        "/api/rpc/jarvis/interrupt",
        query = locationQuery(directory),
        method = "POST",
        body = encodedBody(JarvisSessionBody(JarvisSessionInput(sessionID))),
        timeout = 15.seconds,
        server = server,
    )
    return payload.output?.ok == true
}

suspend fun jarvisVoiceState(
    server: OpenCodeServer,
    directory: String?,
    active: Boolean,
    sessionID: String = "",
): Boolean {
    val payload = request<JarvisOkPayload>(
        "/api/rpc/jarvis/voiceState",
        query = locationQuery(directory),
        method = "POST",
        body = encodedBody(JarvisVoiceStateBody(JarvisVoiceStateInput(active, sessionID))),
        timeout = 15.seconds,
        server = server,
    )
    return payload.output?.ok == true
}

/** Answers a `rpc.jarvis.question` voice question (or cancels it on hang-up/timeout). */
suspend fun jarvisQuestionReply(
    server: OpenCodeServer,
    directory: String?,
    id: String,
    answer: String = "",
    selected: List<String> = emptyList(),
    cancelled: Boolean = false,
    reason: String = "",
): Boolean {
    val payload = request<JarvisQuestionReplyPayload>(
        "/api/rpc/jarvis/questionReply",
        query = locationQuery(directory),
        method = "POST",
        body = encodedBody(JarvisQuestionReplyBody(JarvisQuestionReplyInput(id, answer, selected, cancelled, reason))),
        timeout = 15.seconds,
        server = server,
    )
    return payload.output?.ok == true
}
