package ai.opencode.feature.voice.jarvis

import ai.opencode.core.dependencies.dependency
import ai.opencode.core.log.AppLog
import ai.opencode.core.sharing.shared
import ai.opencode.core.ui.OpenCodeAppTheme
import ai.opencode.feature.voice.R
import ai.opencode.server.OpenCodeClient
import ai.opencode.server.OpenCodeServer
import ai.opencode.server.ServerSharedKeys
import ai.opencode.server.live.jarvisPing
import ai.opencode.server.live.jarvisSessionEnsure
import ai.opencode.server.live.jarvisSpeak
import ai.opencode.server.live.jarvisVoiceState
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Bundle
import android.util.Base64
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.lifecycleScope
import java.io.File
import kotlin.coroutines.resume
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

/**
 * Jarvis call backed by the paired OpenCode server's `jarvis` plugin (local Whisper/Silero/Piper
 * and the session's agent on the computer). First slice: resolve the server and session, probe the
 * plugin and voice the greeting.
 */
class JarvisCallActivity : ComponentActivity() {
    private var status by mutableStateOf("")
    private var detail by mutableStateOf("")
    private var server: OpenCodeServer? = null
    private var directory: String? = null
    private var sessionID: String? = null
    private var ended = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        status = getString(R.string.voice_jarvis_call_connecting)
        setContent {
            OpenCodeAppTheme {
                JarvisCallScreen(status = status, detail = detail, onEnd = ::finishCall)
            }
        }
        startJarvisCall()
    }

    private fun startJarvisCall() {
        lifecycleScope.launch {
            try {
                val active = shared(ServerSharedKeys.savedServer).value
                    ?: shared(ServerSharedKeys.savedServers).value.firstOrNull()
                if (active == null) {
                    status = getString(R.string.voice_jarvis_call_error)
                    detail = "No paired server"
                    return@launch
                }
                server = active
                val snapshot = runCatching { dependency(OpenCodeClient).homeSnapshot(active) }.getOrNull()
                val session = snapshot?.sessions?.firstOrNull { it.parentID == null }
                var sid = session?.id
                val dir = session?.directory ?: snapshot?.defaultDirectory
                if (sid.isNullOrEmpty()) sid = jarvisSessionEnsure(active, dir)
                if (sid.isNullOrEmpty()) {
                    status = getString(R.string.voice_jarvis_call_error)
                    detail = "No session"
                    return@launch
                }
                sessionID = sid
                directory = dir
                status = getString(R.string.voice_jarvis_call_checking)
                val ping = jarvisPing(active, dir)
                AppLog.voice.notice { "Jarvis call ping ok version=${ping.version}" }
                jarvisVoiceState(active, dir, true, sid)
                status = getString(R.string.voice_jarvis_call_live)
                // Jarvis always speaks Russian, independent of the phone's UI locale.
                val phrase = "Джарвис на связи. Слушаю."
                val said = jarvisSpeak(active, dir, phrase)
                AppLog.voice.notice { "Jarvis call greeting ok chars=${phrase.length} audio=${said.audioBase64.length} ms=${said.ms}" }
                if (said.audioBase64.isNotEmpty()) {
                    detail = phrase
                    playWav(Base64.decode(said.audioBase64, Base64.DEFAULT))
                }
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (error: Exception) {
                AppLog.voice.error { "Jarvis call failed: ${error.javaClass.simpleName}" }
                status = getString(R.string.voice_jarvis_call_error)
                detail = error.message?.take(140).orEmpty()
            }
        }
    }

    private suspend fun playWav(bytes: ByteArray) {
        val file = File(cacheDir, "jarvis-call-greeting.wav")
        val player = MediaPlayer()
        try {
            withContext(Dispatchers.IO) {
                file.writeBytes(bytes)
                player.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build(),
                )
                player.setDataSource(file.absolutePath)
                player.prepare()
            }
        } catch (_: Exception) {
            runCatching { player.release() }
            runCatching { file.delete() }
            return
        }
        suspendCancellableCoroutine<Unit> { cont ->
            player.setOnCompletionListener {
                runCatching { player.release() }
                runCatching { file.delete() }
                if (cont.isActive) cont.resume(Unit)
            }
            player.setOnErrorListener { _, _, _ ->
                runCatching { player.release() }
                runCatching { file.delete() }
                if (cont.isActive) cont.resume(Unit)
                true
            }
            cont.invokeOnCancellation {
                runCatching { player.release() }
                runCatching { file.delete() }
            }
            player.start()
        }
    }

    private fun finishCall() {
        if (ended) return
        ended = true
        val active = server
        val sid = sessionID
        if (active != null && !sid.isNullOrEmpty()) {
            lifecycleScope.launch {
                runCatching { jarvisVoiceState(active, directory, false, sid) }
                finish()
            }
        } else {
            finish()
        }
    }

    override fun onDestroy() {
        if (!ended) {
            ended = true
            val active = server
            val sid = sessionID
            if (active != null && !sid.isNullOrEmpty()) {
                cleanupScope.launch { runCatching { jarvisVoiceState(active, directory, false, sid) } }
            }
        }
        super.onDestroy()
    }

    private companion object {
        val cleanupScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    }
}

@Composable
private fun JarvisCallScreen(status: String, detail: String, onEnd: () -> Unit) {
    Surface(modifier = Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
        Column(
            modifier = Modifier.fillMaxSize().systemBarsPadding().padding(24.dp),
            verticalArrangement = Arrangement.Center,
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(stringResource(R.string.voice_jarvis_call_title), style = MaterialTheme.typography.headlineMedium)
            Spacer(Modifier.height(16.dp))
            Text(status, style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
            if (detail.isNotEmpty()) {
                Spacer(Modifier.height(12.dp))
                Text(detail, style = MaterialTheme.typography.bodyLarge, textAlign = TextAlign.Center)
            }
            Spacer(Modifier.height(32.dp))
            Button(onClick = onEnd) { Text(stringResource(R.string.voice_jarvis_call_end)) }
        }
    }
}
