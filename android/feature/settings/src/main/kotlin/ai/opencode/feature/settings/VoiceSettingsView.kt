package ai.opencode.feature.settings

import ai.opencode.core.R as CoreR
import ai.opencode.core.experiments.ExperimentalFeature
import ai.opencode.core.experiments.key
import ai.opencode.core.motion.rememberReduceMotion
import ai.opencode.core.sharing.SharedKeys
import ai.opencode.core.sharing.shared
import ai.opencode.core.store.StoreOf
import ai.opencode.core.store.observe
import ai.opencode.core.store.scope
import ai.opencode.core.strings.localized
import ai.opencode.core.ui.OpenCodeAlertDialog
import ai.opencode.core.ui.OpenCodeErrorText
import ai.opencode.core.ui.OpenCodeIcon
import ai.opencode.core.ui.OpenCodeRadius
import ai.opencode.core.ui.OpenCodeTextStyles
import ai.opencode.core.ui.OpenCodeTextField
import ai.opencode.core.ui.OpenCodeTheme
import ai.opencode.core.ui.SFSymbol
import ai.opencode.core.ui.openCodeTapTarget
import ai.opencode.feature.voice.CallVoice
import ai.opencode.feature.voice.ServerVoiceProvider
import ai.opencode.feature.voice.VoiceCallLog
import ai.opencode.feature.voice.VoiceCallLogList
import ai.opencode.feature.voice.VoiceCallReplayView
import ai.opencode.feature.voice.VoiceEngine
import ai.opencode.feature.voice.VoiceProvider
import ai.opencode.feature.voice.VoiceRoute
import ai.opencode.feature.voice.VoiceServerChoice
import ai.opencode.feature.voice.VoiceCallSoundPack
import ai.opencode.feature.voice.VoiceSharedKeys
import ai.opencode.feature.voice.jarvis.JarvisGroqModel
import ai.opencode.feature.voice.jarvis.JarvisSileroVoice
import ai.opencode.feature.voice.jarvis.JarvisSttEngine
import ai.opencode.feature.voice.jarvis.JarvisVadSilence
import ai.opencode.server.ServerSharedKeys
import ai.opencode.core.motion.MotionPresence
import ai.opencode.core.motion.MotionRole
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp

internal typealias VoiceStore = StoreOf<VoiceSettingsFeature.State, VoiceSettingsFeature.Action>

@Composable
internal fun rememberVoiceStore(store: SettingsStore): VoiceStore = remember(store) {
    store.scope<SettingsFeature.State, SettingsFeature.Action, VoiceSettingsFeature.State, VoiceSettingsFeature.Action>(
        state = { it.voice },
        action = { SettingsFeature.Action.Voice(it) },
    )
}

/**
 * Collects every shared value the Voice page reads so it recomposes when one changes (the
 * reducer's state reads them live; `State` equality doesn't include them).
 */
@Composable
internal fun rememberVoiceSharedRevision(): Any {
    val values = listOf(
        remember { shared(SharedKeys.voiceModeEnabled).flow }.collectAsState().value,
        remember { shared(VoiceSharedKeys.voiceEngine).flow }.collectAsState().value,
        remember { shared(VoiceSharedKeys.jarvisVoiceSelected).flow }.collectAsState().value,
        remember { shared(VoiceSharedKeys.jarvisSttEngine).flow }.collectAsState().value,
        remember { shared(VoiceSharedKeys.jarvisGroqModel).flow }.collectAsState().value,
        remember { shared(VoiceSharedKeys.jarvisSileroVoice).flow }.collectAsState().value,
        remember { shared(VoiceSharedKeys.jarvisVadSilence).flow }.collectAsState().value,
        remember { shared(VoiceSharedKeys.jarvisWakeEnabled).flow }.collectAsState().value,
        remember { shared(VoiceSharedKeys.callVoice).flow }.collectAsState().value,
        remember { shared(SharedKeys.raiseToTalk).flow }.collectAsState().value,
        remember { shared(SharedKeys.openAIAPIKey).flow }.collectAsState().value,
        remember { shared(SharedKeys.xaiAPIKey).flow }.collectAsState().value,
        remember { shared(SharedKeys.verifiedVoiceKeyFingerprint).flow }.collectAsState().value,
        remember { shared(VoiceSharedKeys.serverVoiceProvider).flow }.collectAsState().value,
        remember { shared(VoiceSharedKeys.serverVoiceSupportByServer).flow }.collectAsState().value,
        remember { shared(VoiceSharedKeys.voiceServerChoice).flow }.collectAsState().value,
        remember { shared(ExperimentalFeature.voiceSessionDelegator.key).flow }.collectAsState().value,
        remember { shared(VoiceSharedKeys.voiceDelegatorChoice).flow }.collectAsState().value,
        remember { shared(VoiceSharedKeys.voiceModelsByServer).flow }.collectAsState().value,
        remember { shared(VoiceSharedKeys.callSoundPack).flow }.collectAsState().value,
        remember { shared(ServerSharedKeys.cachedHomeSnapshots).flow }.collectAsState().value,
    )
    return values
}

/**
 * The Voice store's state for a Voice page, as a new instance whenever the state or a shared value
 * it reads changes. The pages' list rows capture `state` and read shared values through its
 * getters, which Compose can't observe, so an unchanged instance would leave a row stale: Enable
 * Voice wouldn't move until the page was opened again.
 */
@Composable
internal fun rememberVoiceState(voice: VoiceStore): VoiceSettingsFeature.State {
    val local by voice.observe { it }
    val revision = rememberVoiceSharedRevision()
    return remember(local, revision) { local.copy() }
}

/**
 * Settings › Voice. 1. Enable Voice; 2. the Voice Provider row and Model; for Grok, Model (provider
 * plus model) and its xAI Key row. Then Voice; 3. Raise to Talk and Call History.
 */
/** Settings › Voice › Model choices: the cloud voice engines plus Jarvis on the paired computer. */
private sealed interface VoiceModelChoice {
    data class Engine(val engine: VoiceEngine) : VoiceModelChoice
    data object Jarvis : VoiceModelChoice
}

@Composable
fun VoiceSettingsView(store: SettingsStore) {
    val voice = rememberVoiceStore(store)
    val state = rememberVoiceState(voice)
    val reduceMotion = rememberReduceMotion()
    val settings = { action: HomeSettingsFeature.Action -> store.send(SettingsFeature.Action.Settings(action)) }
    LaunchedEffect(voice) { voice.send(VoiceSettingsFeature.Action.Task) }
    // The server that brokers calls, asked again when it changes.
    val brokerID = state.broker.server?.persistenceID
    LaunchedEffect(brokerID) {
        if (brokerID != null) settings(HomeSettingsFeature.Action.CheckServerVoiceSupport)
    }
    val keySource = state.keySource
    LaunchedEffect(keySource) { voice.send(VoiceSettingsFeature.Action.RouteChanged) }
    val jarvisServerID = state.connectedServer?.persistenceID
    LaunchedEffect(state.voiceModeEnabled, state.jarvisVoiceSelected, jarvisServerID) {
        if (state.voiceModeEnabled && state.jarvisVoiceSelected) {
            voice.send(VoiceSettingsFeature.Action.JarvisKeyStatusRefresh)
        }
    }
    var jarvisKeyDialog by remember { mutableStateOf(false) }
    var jarvisKeyDraft by remember { mutableStateOf("") }
    var jarvisRemoveDialog by remember { mutableStateOf(false) }
    val showsRaiseToTalk = remember { ai.opencode.core.dependencies.dependency(ai.opencode.feature.voice.RaiseToEarClient).isSupported() }
    val callSetupHeader = stringResource(R.string.settings_voice_call_setup_header)
    val callsHeader = stringResource(R.string.settings_voice_calls_header)
    val raiseToTalkHint = stringResource(R.string.settings_voice_raise_to_talk_hint)
    val jarvisSetupDescription = stringResource(R.string.settings_voice_jarvis_setup_description)
    val jarvisHeader = stringResource(R.string.settings_voice_jarvis_header)
    val jarvisDescription = stringResource(R.string.settings_voice_jarvis_section_description)
    val jarvisSttOptions = listOf(
        SettingsMenuOption(JarvisSttEngine.auto, jarvisSttLabel(JarvisSttEngine.auto)),
        SettingsMenuOption(JarvisSttEngine.groq, jarvisSttLabel(JarvisSttEngine.groq)),
        SettingsMenuOption(JarvisSttEngine.whisper, jarvisSttLabel(JarvisSttEngine.whisper)),
    )
    val jarvisGroqOptions = listOf(
        SettingsMenuOption(JarvisGroqModel.turbo, jarvisGroqModelLabel(JarvisGroqModel.turbo)),
        SettingsMenuOption(JarvisGroqModel.largeV3, jarvisGroqModelLabel(JarvisGroqModel.largeV3)),
    )
    val jarvisVoiceOptions = listOf(
        SettingsMenuOption(JarvisSileroVoice.eugene, jarvisVoiceLabel(JarvisSileroVoice.eugene)),
        SettingsMenuOption(JarvisSileroVoice.aidar, jarvisVoiceLabel(JarvisSileroVoice.aidar)),
    )
    val jarvisSilenceOptions = listOf(
        SettingsMenuOption(JarvisVadSilence.fast, stringResource(R.string.settings_voice_jarvis_ms, JarvisVadSilence.fast.ms)),
        SettingsMenuOption(JarvisVadSilence.normal, stringResource(R.string.settings_voice_jarvis_ms, JarvisVadSilence.normal.ms)),
        SettingsMenuOption(JarvisVadSilence.relaxed, stringResource(R.string.settings_voice_jarvis_ms, JarvisVadSilence.relaxed.ms)),
        SettingsMenuOption(JarvisVadSilence.patient, stringResource(R.string.settings_voice_jarvis_ms, JarvisVadSilence.patient.ms)),
    )

    SettingsPageScaffold(title = stringResource(R.string.settings_voice_title), store = store) {
        item(key = "scope") {
            ai.opencode.feature.voice.DotScopeView(
                mode = ai.opencode.feature.voice.DotScopeMode.Preview(active = state.voiceModeEnabled),
                modifier = Modifier
                    .padding(horizontal = 16.dp, vertical = 8.dp)
                    .fillMaxWidth()
                    .height(96.dp)
                    .clip(RoundedCornerShape(OpenCodeRadius.tile))
                    .clearAndSetSemantics {},
            )
        }
        settingsSection(
            key = "enable",
            footer = if (!state.voiceModeEnabled) footerText(keySource.footer) else null,
        ) {
            SettingsToggleRow(
                stringResource(R.string.settings_voice_enable),
                checked = state.voiceModeEnabled,
                onCheckedChange = {
                    voice.send(VoiceSettingsFeature.Action.VoiceModeEnabledChanged(it))
                    settings(HomeSettingsFeature.Action.VoiceModeEnabledChanged(it))
                },
            )
        }
        if (state.voiceModeEnabled) {
            settingsSection(
                key = "configuration",
                header = callSetupHeader,
                description = if (state.jarvisVoiceSelected) jarvisSetupDescription else keySource.footer.removeSuffix("."),
            ) {
                var first = true
                fun divider() = if (first) { first = false; false } else true
                if (state.showsProviderRow && !state.jarvisVoiceSelected) {
                    divider()
                    VoiceProviderSettingsRow(state) { store.send(SettingsFeature.Action.PagePushed(SettingsPage.VoiceProvider())) }
                }
                val route = state.route
                if (state.jarvisVoiceSelected || route != VoiceRoute.Server(VoiceRoute.ServerRoute.GeminiLive)) {
                    if (divider()) SettingsDivider()
                    val modelSelection: VoiceModelChoice =
                        if (state.jarvisVoiceSelected) VoiceModelChoice.Jarvis else VoiceModelChoice.Engine(state.voiceEngine)
                    SettingsMenuRow(
                        title = stringResource(R.string.settings_voice_model),
                        value = state.modelRowValue,
                        selection = modelSelection,
                        sections = VoiceProvider.allCases.map { provider ->
                            provider.displayName to provider.engines.map { engine ->
                                SettingsMenuOption<VoiceModelChoice>(VoiceModelChoice.Engine(engine), engine.title)
                            }
                        } + listOf<Pair<String?, List<SettingsMenuOption<VoiceModelChoice>>>>(
                            null to listOf(SettingsMenuOption<VoiceModelChoice>(VoiceModelChoice.Jarvis, "Jarvis")),
                        ),
                        onSelect = { choice ->
                            when (choice) {
                                is VoiceModelChoice.Engine -> {
                                    voice.send(VoiceSettingsFeature.Action.JarvisVoiceSelectedChanged(false))
                                    voice.send(VoiceSettingsFeature.Action.VoiceEngineChanged(choice.engine))
                                    settings(HomeSettingsFeature.Action.VoiceEngineChanged(choice.engine))
                                }
                                VoiceModelChoice.Jarvis -> {
                                    voice.send(VoiceSettingsFeature.Action.JarvisVoiceSelectedChanged(true))
                                }
                            }
                        },
                        accessibilityLabel = stringResource(R.string.settings_voice_model_description),
                    )
                }
                if (!state.showsProviderRow && !state.jarvisVoiceSelected) {
                    if (divider()) SettingsDivider()
                    KeyRow(state, reduceMotion) { voice.send(VoiceSettingsFeature.Action.KeyRowTapped) }
                    // Under Reduce Motion it fades in place.
                    AnimatedVisibility(
                        visible = state.isEditingKey && keySource.isPhoneKey,
                        enter = keyEditorEnter(reduceMotion),
                        exit = keyEditorExit(reduceMotion),
                    ) {
                        Column {
                            SettingsDivider()
                            VoiceKeyEditor(state, voice, settings)
                        }
                    }
                }
                if (!state.jarvisVoiceSelected) {
                    if (divider()) SettingsDivider()
                    SettingsChoiceRow(
                        stringResource(R.string.settings_voice_call_voice),
                        value = CallVoicePicker.rowValue(state.callVoice, state.voiceEngine),
                    ) { store.send(SettingsFeature.Action.PagePushed(SettingsPage.CallVoicePicker)) }
                }
                if (state.showsDelegatorRow && !state.jarvisVoiceSelected) {
                    SettingsDivider()
                    VoiceDelegatorSettingsRow(state) { store.send(SettingsFeature.Action.PagePushed(SettingsPage.VoiceDelegator)) }
                }
            }
        }
        if (state.voiceModeEnabled && state.jarvisVoiceSelected) {
            val keyError = state.jarvisGroqKeyError
            settingsSection(
                key = "jarvis",
                header = jarvisHeader,
                description = jarvisDescription,
                footer = {
                    if (keyError != null) SettingsFooterText(keyError)
                    SettingsFooterText(stringResource(R.string.settings_voice_jarvis_footer))
                },
            ) {
                SettingsMenuRow(
                    title = stringResource(R.string.settings_voice_jarvis_stt),
                    value = jarvisSttLabel(state.jarvisSttEngine),
                    selection = state.jarvisSttEngine,
                    sections = listOf(null to jarvisSttOptions),
                    onSelect = { voice.send(VoiceSettingsFeature.Action.JarvisSttEngineChanged(it)) },
                )
                if (state.jarvisSttEngine != JarvisSttEngine.whisper) {
                    SettingsDivider()
                    SettingsMenuRow(
                        title = stringResource(R.string.settings_voice_jarvis_groq_model),
                        value = jarvisGroqModelLabel(state.jarvisGroqModel),
                        selection = state.jarvisGroqModel,
                        sections = listOf(null to jarvisGroqOptions),
                        onSelect = { voice.send(VoiceSettingsFeature.Action.JarvisGroqModelChanged(it)) },
                    )
                }
                SettingsDivider()
                SettingsValueRow(
                    title = stringResource(R.string.settings_voice_jarvis_key),
                    value = when {
                        state.jarvisGroqKeyBusy -> stringResource(R.string.settings_voice_jarvis_key_busy)
                        state.jarvisGroqKeyConfigured == true -> stringResource(R.string.settings_voice_jarvis_key_configured)
                        state.jarvisGroqKeyConfigured == false -> stringResource(R.string.settings_voice_jarvis_key_missing)
                        else -> stringResource(R.string.settings_voice_jarvis_key_checking)
                    },
                )
                SettingsDivider()
                SettingsButtonRow(
                    title = stringResource(
                        if (state.jarvisGroqKeyConfigured == true) R.string.settings_voice_jarvis_key_change
                        else R.string.settings_voice_jarvis_key_set,
                    ),
                    onClick = {
                        jarvisKeyDraft = ""
                        jarvisKeyDialog = true
                    },
                    enabled = !state.jarvisGroqKeyBusy && state.connectedServer != null,
                )
                if (state.jarvisGroqKeyConfigured == true) {
                    SettingsDivider()
                    SettingsButtonRow(
                        title = stringResource(R.string.settings_voice_jarvis_key_remove),
                        onClick = { jarvisRemoveDialog = true },
                        destructive = true,
                        enabled = !state.jarvisGroqKeyBusy,
                    )
                }
                SettingsDivider()
                SettingsMenuRow(
                    title = stringResource(R.string.settings_voice_jarvis_voice),
                    value = jarvisVoiceLabel(state.jarvisSileroVoice),
                    selection = state.jarvisSileroVoice,
                    sections = listOf(null to jarvisVoiceOptions),
                    onSelect = { voice.send(VoiceSettingsFeature.Action.JarvisSileroVoiceChanged(it)) },
                )
                SettingsDivider()
                SettingsMenuRow(
                    title = stringResource(R.string.settings_voice_jarvis_silence),
                    value = stringResource(R.string.settings_voice_jarvis_ms, state.jarvisVadSilence.ms),
                    selection = state.jarvisVadSilence,
                    sections = listOf(null to jarvisSilenceOptions),
                    onSelect = { voice.send(VoiceSettingsFeature.Action.JarvisVadSilenceChanged(it)) },
                )
                SettingsDivider()
                SettingsToggleRow(
                    title = stringResource(R.string.settings_voice_jarvis_wake),
                    checked = state.jarvisWakeEnabled,
                    onCheckedChange = { voice.send(VoiceSettingsFeature.Action.JarvisWakeEnabledChanged(it)) },
                )
            }
        }
        settingsSection(key = "options", header = callsHeader) {
            if (state.voiceModeEnabled && showsRaiseToTalk) {
                SettingsToggleRow(
                    stringResource(R.string.settings_voice_raise_to_talk),
                    checked = state.raiseToTalk,
                    onCheckedChange = {
                        voice.send(VoiceSettingsFeature.Action.RaiseToTalkChanged(it))
                        settings(HomeSettingsFeature.Action.RaiseToTalkChanged(it))
                    },
                    // TalkBack's click label (“Double tap to …”).
                    modifier = Modifier.semantics {
                        onClick(label = raiseToTalkHint) {
                            val on = !state.raiseToTalk
                            voice.send(VoiceSettingsFeature.Action.RaiseToTalkChanged(on))
                            settings(HomeSettingsFeature.Action.RaiseToTalkChanged(on))
                            true
                        }
                    },
                )
                SettingsDivider()
            }
            if (state.voiceModeEnabled) {
                SettingsMenuRow(
                    title = stringResource(R.string.settings_voice_call_sounds),
                    value = state.callSoundPack.title,
                    selection = state.callSoundPack,
                    sections = listOf(null to VoiceCallSoundPack.entries.map { SettingsMenuOption(it, it.title) }),
                    onSelect = { voice.send(VoiceSettingsFeature.Action.CallSoundPackSelected(it)) },
                )
                SettingsDivider()
            }
            SettingsRow(stringResource(R.string.settings_voice_call_history), symbol = null) { store.send(SettingsFeature.Action.PagePushed(SettingsPage.CallHistory)) }
        }
    }
    if (jarvisKeyDialog) {
        OpenCodeAlertDialog(
            onDismissRequest = { if (!state.jarvisGroqKeyBusy) jarvisKeyDialog = false },
            title = { Text(stringResource(R.string.settings_voice_jarvis_key_dialog_title)) },
            text = {
                Column {
                    Text(stringResource(R.string.settings_voice_jarvis_key_dialog_body))
                    OpenCodeTextField(
                        value = jarvisKeyDraft,
                        onValueChange = { jarvisKeyDraft = it },
                        placeholder = "gsk_…",
                        visualTransformation = PasswordVisualTransformation(),
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth().padding(top = 12.dp),
                    )
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        val key = jarvisKeyDraft.trim()
                        jarvisKeyDraft = ""
                        jarvisKeyDialog = false
                        voice.send(VoiceSettingsFeature.Action.JarvisKeySaveRequested(key))
                    },
                    enabled = jarvisKeyDraft.isNotBlank() && !state.jarvisGroqKeyBusy,
                ) { Text(stringResource(CoreR.string.common_save)) }
            },
            dismissButton = {
                TextButton(onClick = {
                    jarvisKeyDraft = ""
                    jarvisKeyDialog = false
                }) { Text(stringResource(CoreR.string.common_cancel)) }
            },
        )
    }
    if (jarvisRemoveDialog) {
        OpenCodeAlertDialog(
            onDismissRequest = { if (!state.jarvisGroqKeyBusy) jarvisRemoveDialog = false },
            title = { Text(stringResource(R.string.settings_voice_jarvis_key_remove_title)) },
            text = { Text(stringResource(R.string.settings_voice_jarvis_key_remove_body)) },
            confirmButton = {
                TextButton(
                    onClick = {
                        jarvisRemoveDialog = false
                        voice.send(VoiceSettingsFeature.Action.JarvisKeyClearRequested)
                    },
                    enabled = !state.jarvisGroqKeyBusy,
                ) { Text(stringResource(R.string.settings_voice_jarvis_key_remove), color = OpenCodeTheme.colors.destructive) }
            },
            dismissButton = {
                TextButton(onClick = { jarvisRemoveDialog = false }) { Text(stringResource(CoreR.string.common_cancel)) }
            },
        )
    }
}

@Composable
private fun jarvisSttLabel(engine: JarvisSttEngine): String = stringResource(
    when (engine) {
        JarvisSttEngine.auto -> R.string.settings_voice_jarvis_stt_auto
        JarvisSttEngine.groq -> R.string.settings_voice_jarvis_stt_groq
        JarvisSttEngine.whisper -> R.string.settings_voice_jarvis_stt_whisper
    },
)

@Composable
private fun jarvisGroqModelLabel(model: JarvisGroqModel): String = stringResource(
    when (model) {
        JarvisGroqModel.turbo -> R.string.settings_voice_jarvis_groq_model_turbo
        JarvisGroqModel.largeV3 -> R.string.settings_voice_jarvis_groq_model_large
    },
)

@Composable
private fun jarvisVoiceLabel(voice: JarvisSileroVoice): String = stringResource(
    when (voice) {
        JarvisSileroVoice.eugene -> R.string.settings_voice_jarvis_voice_eugene
        JarvisSileroVoice.aidar -> R.string.settings_voice_jarvis_voice_aidar
    },
)

@Composable
private fun KeyRow(state: VoiceSettingsFeature.State, reduceMotion: Boolean, onTap: () -> Unit) {
    if (!state.keySource.isPhoneKey) {
        SettingsValueRow(state.keyRowTitle, state.keyBadgeTitle)
        return
    }
    val chevronSign = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1f else 1f
    val rotation by animateFloatAsState(
        if (state.isEditingKey) 90f * chevronSign else 0f,
        if (reduceMotion) snap() else MotionRole.Layout.animation(),
        label = "key-chevron",
    )
    val stacked = isAccessibilitySize()
    val editKeyLabel = stringResource(R.string.settings_voice_edit_key_label, state.activeProvider.displayName)
    SettingsRowFrame(
        Modifier.semantics(mergeDescendants = true) {
            contentDescription = state.keyRowTitle
            stateDescription = state.keyBadgeTitle
            onClick(label = editKeyLabel) { onTap(); true }
        },
        onClick = onTap,
    ) {
        val title = @Composable { Text(state.keyRowTitle, style = SettingsText.title, color = OpenCodeTheme.colors.text) }
        if (stacked) {
            // The status goes under the title.
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                title()
                KeyStatusAccessory(state, rotation)
            }
        } else {
            Box(Modifier.weight(1f)) { title() }
            KeyStatusAccessory(state, rotation)
        }
    }
}

@Composable
private fun KeyStatusAccessory(state: VoiceSettingsFeature.State, rotation: Float) {
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        val secondary = OpenCodeTheme.colors.secondaryText
        when (val status = state.keyStatus) {
            VoiceKeyStatus.Verified -> {
                OpenCodeIcon(SFSymbol.CheckmarkCircleFill, contentDescription = null, size = 18.dp, tint = SettingsTint.Green.color())
                Text(stringResource(R.string.settings_voice_key_verified), style = SettingsText.title, color = secondary)
            }
            VoiceKeyStatus.Checking -> {
                CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp)
                Text(stringResource(R.string.settings_voice_key_checking), style = SettingsText.title, color = secondary)
            }
            VoiceKeyStatus.Saved -> Text(stringResource(R.string.settings_voice_key_saved), style = SettingsText.title, color = secondary)
            is VoiceKeyStatus.Invalid -> {
                OpenCodeIcon(SFSymbol.ExclamationmarkCircleFill, contentDescription = null, size = 18.dp, tint = OpenCodeTheme.colors.warning)
                Text(stringResource(R.string.settings_voice_key_saved), style = SettingsText.title, color = secondary)
            }
            VoiceKeyStatus.Missing -> Text(stringResource(R.string.settings_voice_key_missing), style = SettingsText.title, color = secondary)
            is VoiceKeyStatus.OnServer -> Text(status.providerName, style = SettingsText.title, color = secondary)
        }
        OpenCodeIcon(
            SFSymbol.ChevronRight,
            contentDescription = null,
            size = 18.dp,
            tint = OpenCodeTheme.colors.tertiaryText,
            modifier = Modifier.rotate(rotation),
        )
    }
}

/** The key editor opens on the layout role; under Reduce Motion, the reduced fade. */
private fun keyEditorEnter(reduceMotion: Boolean): EnterTransition {
    if (reduceMotion) return fadeIn(MotionRole.Layout.animation(reduceMotion = true))
    return expandVertically(MotionRole.Layout.animation()) + fadeIn(MotionRole.Layout.animation())
}

private fun keyEditorExit(reduceMotion: Boolean): ExitTransition {
    if (reduceMotion) return fadeOut(MotionRole.Layout.animation(reduceMotion = true))
    return shrinkVertically(MotionRole.Layout.animation()) + fadeOut(MotionRole.Layout.animation())
}

/** Settings → Voice → Voice: the voices the selected model offers, each with a cached TTS preview. */
object CallVoicePicker {
    /** The row's value: the voice calls will use, and the saved one when the model doesn't offer it. */
    fun rowValue(saved: CallVoice, engine: VoiceEngine): String {
        val voice = saved.resolved(engine)
        return if (isMissing(saved, engine)) localized(R.string.settings_voice_call_voice_unavailable, voice.title, saved.title) else voice.title
    }

    /** A saved voice from the engine's own provider that the engine lacks. */
    fun isMissing(saved: CallVoice, engine: VoiceEngine): Boolean =
        saved.provider == engine.provider && !saved.isSupported(engine)
}

@Composable
fun CallVoicePickerView(store: SettingsStore) {
    val voice = rememberVoiceStore(store)
    val state = rememberVoiceState(voice)
    val engine = state.voiceEngine
    val selected = state.callVoice.resolved(engine)
    DisposableEffect(voice) { onDispose { voice.send(VoiceSettingsFeature.Action.VoicePickerDisappeared) } }
    val settings = { action: HomeSettingsFeature.Action -> store.send(SettingsFeature.Action.Settings(action)) }
    val footer = when {
        !state.canPreviewVoices -> stringResource(R.string.settings_voice_picker_add_key_footer, state.activeProvider.displayName)
        CallVoicePicker.isMissing(state.callVoice, engine) ->
            stringResource(R.string.settings_voice_picker_unavailable_footer, state.callVoice.title, engine.title, selected.title)
        else -> null
    }

    SettingsPageScaffold(title = stringResource(R.string.settings_voice_call_voice), store = store) {
        state.previewError?.let { error ->
            settingsSection(key = "error") {
                SettingsRowFrame {
                    OpenCodeIcon(SFSymbol.ExclamationmarkCircleFill, contentDescription = null, size = 18.dp, tint = OpenCodeTheme.colors.danger)
                    OpenCodeErrorText(error, style = OpenCodeTextStyles.subheadline)
                }
            }
        }
        settingsSection(key = "voices", footer = footer?.let { footerText(it) }) {
            CallVoice.supported(engine).forEachIndexed { index, option ->
                if (index > 0) SettingsDivider()
                VoiceRow(
                    voice = option,
                    isSelected = option == selected,
                    isPlaying = state.previewingVoice == option,
                    canPreview = state.canPreviewVoices,
                    previewHint = state.previewDisabledHint,
                    onSelect = {
                        voice.send(VoiceSettingsFeature.Action.CallVoiceSelected(option))
                        settings(HomeSettingsFeature.Action.CallVoiceChanged(option))
                    },
                    onPreview = { voice.send(VoiceSettingsFeature.Action.PreviewVoiceTapped(option)) },
                )
            }
        }
    }
}

@Composable
private fun VoiceRow(
    voice: CallVoice,
    isSelected: Boolean,
    isPlaying: Boolean,
    canPreview: Boolean,
    previewHint: String?,
    onSelect: () -> Unit,
    onPreview: () -> Unit,
) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        SettingsRowFrame(
            Modifier.weight(1f).semantics(mergeDescendants = true) { selected = isSelected },
            onClick = onSelect,
            role = Role.RadioButton,
        ) {
            Column(Modifier.weight(1f)) {
                Text(voice.title, style = SettingsText.title, color = OpenCodeTheme.colors.text)
                voice.accent?.let { Text(it, style = SettingsText.summary, color = OpenCodeTheme.colors.secondaryText) }
            }
            Box(Modifier.size(20.dp)) {
                MotionPresence(isOpen = isSelected) {
                    OpenCodeIcon(SFSymbol.Checkmark, contentDescription = null, size = 20.dp, tint = OpenCodeTheme.colors.selection)
                }
            }
        }
        val accent = MaterialTheme.colorScheme.primary
        val previewDescription = if (isPlaying) stringResource(R.string.settings_voice_stop_preview_description, voice.title) else stringResource(R.string.settings_voice_preview_description, voice.title)
        val previewState = if (isPlaying) stringResource(R.string.settings_voice_preview_playing) else (previewHint ?: "")
        Box(
            Modifier
                .padding(end = 8.dp)
                .clickable(enabled = canPreview, role = Role.Button, onClick = onPreview)
                .openCodeTapTarget()
                .semantics {
                    contentDescription = previewDescription
                    stateDescription = previewState
                },
            contentAlignment = Alignment.Center,
        ) {
            Box(
                Modifier
                    .size(28.dp)
                    .clip(CircleShape)
                    .background(if (isPlaying) accent.copy(alpha = 0.15f) else OpenCodeTheme.colors.text.copy(alpha = 0.06f)),
                contentAlignment = Alignment.Center,
            ) {
                OpenCodeIcon(
                    if (isPlaying) SFSymbol.StopFill else SFSymbol.PlayFill,
                    contentDescription = null,
                    size = 14.dp,
                    tint = when {
                        isPlaying -> accent
                        canPreview -> OpenCodeTheme.colors.secondaryText
                        else -> OpenCodeTheme.colors.secondaryText.copy(alpha = 0.38f)
                    },
                )
            }
        }
    }
}

/**
 * Settings › Voice › Call History: `:feature:voice`'s [VoiceCallLogList] (its own top bar), a saved
 * call pushing its replay. Developer Mode's Open on the Web / Share Link are hidden: Diagnostics'
 * `DeveloperMode.webURL` has no Android counterpart yet.
 */
@Composable
fun CallHistoryView(store: SettingsStore) {
    VoiceCallLogList(
        onBack = { store.send(SettingsFeature.Action.BackTapped) },
        onOpenCall = { store.send(SettingsFeature.Action.PagePushed(SettingsPage.CallReplay(it))) },
        modifier = Modifier.fillMaxSize(),
    )
}

/** Settings › Voice › Call History › one call (`VoiceCallReplayView`, `:feature:voice`). */
@Composable
fun CallReplayView(store: SettingsStore, log: VoiceCallLog) {
    VoiceCallReplayView(log, onBack = { store.send(SettingsFeature.Action.BackTapped) }, modifier = Modifier.fillMaxSize())
}
