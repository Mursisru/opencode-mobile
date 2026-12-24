package ai.opencode.feature.voice.jarvis

import ai.opencode.core.dependencies.dependency
import ai.opencode.core.log.AppLog
import ai.opencode.core.sharing.shared
import ai.opencode.core.ui.OpenCodeAppTheme
import ai.opencode.feature.voice.R
import ai.opencode.server.OpenCodeClient
import ai.opencode.server.OpenCodeServer
import ai.opencode.server.ServerSharedKeys
import ai.opencode.server.live.jarvisSessionEnsure
import android.Manifest
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch

/**
 * Jarvis call screen backed by the paired computer's `jarvis` server plugin: voice input,
 * streamed answer captions with Russian/English phrase TTS, barge-in and voice questions.
 */
class JarvisCallActivity : ComponentActivity() {
    private var ui by mutableStateOf(JarvisCallCoordinator.UiState())
    private var startError by mutableStateOf<String?>(null)
    private var starting by mutableStateOf(true)
    private var coordinator: JarvisCallCoordinator? = null
    private var server: OpenCodeServer? = null
    private var directory: String? = null
    private var sessionID: String? = null
    private var closed = false
    private var startJob: Job? = null
    private val debugPcmFiles = ArrayDeque<String>()

    private val debuggable: Boolean
        get() = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0

    private val microphonePermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) {
            startJarvisCall()
        } else {
            starting = false
            startError = getString(R.string.voice_jarvis_call_mic_denied)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setContent {
            OpenCodeAppTheme {
                JarvisCallScreen(
                    ui = ui,
                    starting = starting,
                    startError = startError,
                    onInterrupt = { coordinator?.interrupt() },
                    onEnd = ::finishCall,
                )
            }
        }
        if (debuggable) {
            runCatching {
                val list = File(filesDir, "jarvis-test-pcm.txt")
                if (list.isFile) list.readLines().map { it.trim() }.filter { it.isNotEmpty() }.forEach { debugPcmFiles.addLast(it) }
            }
        }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            startJarvisCall()
        } else {
            microphonePermission.launch(Manifest.permission.RECORD_AUDIO)
        }
    }

    private fun startJarvisCall() {
        if (coordinator != null || startJob?.isActive == true) return
        startJob = lifecycleScope.launch {
            try {
                val active = shared(ServerSharedKeys.savedServer).value
                    ?: shared(ServerSharedKeys.savedServers).value.firstOrNull()
                if (active == null) {
                    failing("No paired server")
                    return@launch
                }
                server = active
                val extraSession = intent.getStringExtra(EXTRA_SESSION_ID)?.takeIf { it.isNotBlank() }
                val extraDirectory = intent.getStringExtra(EXTRA_DIRECTORY)?.takeIf { it.isNotBlank() }
                var dir = extraDirectory
                val sid: String
                if (extraSession != null) {
                    sid = extraSession
                    if (dir == null) {
                        val snapshot = runCatching { dependency(OpenCodeClient).homeSnapshot(active) }.getOrNull()
                        dir = snapshot?.sessions?.firstOrNull { it.id == sid }?.directory ?: snapshot?.defaultDirectory
                    }
                } else {
                    val snapshot = runCatching { dependency(OpenCodeClient).homeSnapshot(active) }.getOrNull()
                    val session = snapshot?.sessions?.firstOrNull { it.parentID == null }
                    dir = dir ?: session?.directory ?: snapshot?.defaultDirectory
                    sid = session?.id?.takeIf { it.isNotEmpty() } ?: jarvisSessionEnsure(active, dir)
                }
                if (closed) return@launch
                if (sid.isEmpty()) {
                    failing("No session")
                    return@launch
                }
                directory = dir
                sessionID = sid
                JarvisCallService.start(this@JarvisCallActivity)
                val call = JarvisCallCoordinator(
                    server = active,
                    directory = dir,
                    sessionID = sid,
                    cacheDir = cacheDir,
                    scope = lifecycleScope,
                    onRemoteClosed = { reason ->
                        AppLog.voice.notice { "Jarvis call closing from server reason=$reason" }
                        runOnUiThread { closeFromServer() }
                    },
                )
                coordinator = call
                starting = false
                lifecycleScope.launch {
                    var lastPhase: JarvisCallCoordinator.Phase? = null
                    call.ui.collect { snapshot ->
                        ui = snapshot
                        if (snapshot.phase != lastPhase) {
                            lastPhase = snapshot.phase
                            val feed = debuggable &&
                                (snapshot.phase == JarvisCallCoordinator.Phase.listening ||
                                    snapshot.phase == JarvisCallCoordinator.Phase.answering) &&
                                debugPcmFiles.isNotEmpty()
                            if (feed) {
                                val name = debugPcmFiles.removeFirst()
                                lifecycleScope.launch {
                                    delay(450)
                                    val pcm = runCatching {
                                        withContext(Dispatchers.IO) { File(filesDir, name).readBytes() }
                                    }.getOrNull()
                                    if (pcm != null && pcm.isNotEmpty() && !closed) {
                                        AppLog.voice.notice { "Jarvis test pcm feed bytes=${pcm.size}" }
                                        call.feedTestUtterance(pcm)
                                    }
                                }
                            }
                        }
                    }
                }
                call.start()
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (error: Exception) {
                AppLog.voice.error { "Jarvis call setup failed: ${error.javaClass.simpleName}" }
                failing(error.message?.take(140) ?: error.javaClass.simpleName)
            }
        }
    }

    private fun failing(message: String) {
        starting = false
        startError = getString(R.string.voice_jarvis_call_error)
        ui = ui.copy(error = message)
    }

    private fun finishCall() {
        if (closed) return
        closed = true
        startJob?.cancel()
        coordinator?.end("user")
        JarvisCallService.stop(this)
        finish()
    }

    private fun closeFromServer() {
        if (closed) return
        closed = true
        startJob?.cancel()
        JarvisCallService.stop(this)
        finish()
    }

    override fun onDestroy() {
        if (!closed) {
            closed = true
            startJob?.cancel()
            coordinator?.end("destroy")
            JarvisCallService.stop(this)
        }
        super.onDestroy()
    }

    companion object {
        const val EXTRA_SESSION_ID = "ai.opencode.feature.voice.jarvis.SESSION_ID"
        const val EXTRA_DIRECTORY = "ai.opencode.feature.voice.jarvis.DIRECTORY"
    }
}

@Composable
private fun JarvisCallScreen(
    ui: JarvisCallCoordinator.UiState,
    starting: Boolean,
    startError: String?,
    onInterrupt: () -> Unit,
    onEnd: () -> Unit,
) {
    val status = when {
        startError != null -> stringResource(R.string.voice_jarvis_call_error)
        starting || ui.phase == JarvisCallCoordinator.Phase.connecting -> stringResource(R.string.voice_jarvis_call_checking)
        else -> when (ui.phase) {
            JarvisCallCoordinator.Phase.connecting -> stringResource(R.string.voice_jarvis_call_checking)
            JarvisCallCoordinator.Phase.greeting -> stringResource(R.string.voice_jarvis_call_live)
            JarvisCallCoordinator.Phase.listening -> stringResource(R.string.voice_jarvis_call_listening)
            JarvisCallCoordinator.Phase.transcribing -> stringResource(R.string.voice_jarvis_call_recognizing)
            JarvisCallCoordinator.Phase.thinking -> stringResource(R.string.voice_jarvis_call_thinking)
            JarvisCallCoordinator.Phase.speaking -> stringResource(R.string.voice_jarvis_call_speaking)
            JarvisCallCoordinator.Phase.answering -> stringResource(R.string.voice_jarvis_call_answering)
            JarvisCallCoordinator.Phase.error -> stringResource(R.string.voice_jarvis_call_error)
            JarvisCallCoordinator.Phase.ended -> stringResource(R.string.voice_jarvis_call_live)
        }
    }
    val canInterrupt = startError == null && !starting &&
        (ui.phase == JarvisCallCoordinator.Phase.thinking ||
            ui.phase == JarvisCallCoordinator.Phase.speaking ||
            ui.phase == JarvisCallCoordinator.Phase.transcribing)
    Surface(modifier = Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
        Column(
            modifier = Modifier.fillMaxSize().systemBarsPadding().padding(horizontal = 24.dp, vertical = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Spacer(Modifier.height(12.dp))
            Text(stringResource(R.string.voice_jarvis_call_title), style = MaterialTheme.typography.headlineMedium)
            Spacer(Modifier.height(8.dp))
            Text(status, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary, textAlign = TextAlign.Center)
            Spacer(Modifier.weight(1f))
            if (startError != null) {
                Text(startError, style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.error, textAlign = TextAlign.Center)
                if (ui.error != null) {
                    Spacer(Modifier.height(8.dp))
                    Text(ui.error, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
                }
            } else {
                if (ui.caption.isNotEmpty()) {
                    Surface(
                        shape = RoundedCornerShape(24.dp),
                        color = MaterialTheme.colorScheme.surfaceContainerHigh,
                        tonalElevation = 2.dp,
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Column(modifier = Modifier.padding(20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                            if (ui.previousCaption.isNotEmpty()) {
                                Text(
                                    ui.previousCaption,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    textAlign = TextAlign.Center,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Spacer(Modifier.height(6.dp))
                            }
                            Text(ui.caption, style = MaterialTheme.typography.titleLarge, textAlign = TextAlign.Center)
                        }
                    }
                } else {
                    Text(
                        stringResource(R.string.voice_jarvis_call_hint),
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        textAlign = TextAlign.Center,
                    )
                }
                if (ui.userText.isNotEmpty()) {
                    Spacer(Modifier.height(18.dp))
                    Text(
                        stringResource(R.string.voice_jarvis_call_you_said, ui.userText),
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        textAlign = TextAlign.Center,
                    )
                }
                if (ui.error != null) {
                    Spacer(Modifier.height(12.dp))
                    Text(ui.error, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error, textAlign = TextAlign.Center)
                }
            }
            Spacer(Modifier.weight(1f))
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                if (canInterrupt) {
                    OutlinedButton(onClick = onInterrupt) { Text(stringResource(R.string.voice_jarvis_call_interrupt)) }
                }
                Button(onClick = onEnd) { Text(stringResource(R.string.voice_jarvis_call_end)) }
            }
        }
    }
}
