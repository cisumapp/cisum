package aaravgupta.cisum.ui.screens.settings

import aaravgupta.cisum.data.settings.PrefetchMode
import aaravgupta.cisum.data.settings.TransitionMode
import aaravgupta.cisum.ui.components.FormLabeled
import aaravgupta.cisum.ui.components.FormLink
import aaravgupta.cisum.ui.components.FormPicker
import aaravgupta.cisum.ui.components.FormScreen
import aaravgupta.cisum.ui.components.FormSection
import aaravgupta.cisum.ui.components.FormSlider
import aaravgupta.cisum.ui.components.FormToggle
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlin.math.roundToInt

/**
 * Profile/SettingsView.swift. Head Gestures (AirPods CoreMotion) and the volume-button hold-to-skip
 * section have no Android API, so they are left out; see docs/PARITY.md.
 */
@Composable
fun SettingsScreen(
    onBack: () -> Unit,
    onAppearance: () -> Unit,
    onEqualizer: () -> Unit,
    vm: SettingsViewModel = hiltViewModel(),
) {
    val s by vm.settings.collectAsStateWithLifecycle()
    val state by vm.playback.playbackState.collectAsStateWithLifecycle()
    val nowPlaying by vm.music.nowPlaying.collectAsStateWithLifecycle()
    val network = remember { vm.network() }

    FormScreen("Settings", onBack) {
        FormSection("Player") {
            FormLink("Player Appearance", s.appearance.theme.displayName, separator = false, onClick = onAppearance)
        }

        FormSection("Prefetch") {
            FormToggle("Adaptive Prefetch", s.adaptivePrefetch, separator = false) { v -> vm.update { it.copy(adaptivePrefetch = v) } }
            FormPicker("Mode", s.prefetchMode, PrefetchMode.entries, { it.title }) { v -> vm.update { it.copy(prefetchMode = v) } }
            FormSlider("Wi-Fi Prefetch Count", "${s.wifiPrefetchCount}", s.wifiPrefetchCount.toFloat(), 1f..10f, 1f) { v ->
                vm.update { it.copy(wifiPrefetchCount = v.roundToInt()) }
            }
            FormSlider("Cellular Prefetch Count", "${s.cellularPrefetchCount}", s.cellularPrefetchCount.toFloat(), 1f..5f, 1f) { v ->
                vm.update { it.copy(cellularPrefetchCount = v.roundToInt()) }
            }
            FormToggle("Suggestion Preload Pipeline", s.suggestionPipeline) { v -> vm.update { it.copy(suggestionPipeline = v) } }
        }

        FormSection(
            "Playback",
            footer = "AutoMix lines up the beats of two songs when it can tell their tempos, and otherwise crossfades. Songs from the same album never crossfade.",
        ) {
            FormPicker("Song Transitions", s.transitionMode, TransitionMode.entries, { it.title }, separator = false) { v ->
                vm.update { it.copy(transitionMode = v) }
            }
            if (s.transitionMode != TransitionMode.Off) {
                FormSlider(
                    if (s.transitionMode == TransitionMode.AutoMix) "Length (about)" else "Crossfade",
                    if (s.crossfadeSeconds == 0.0) "None" else "${s.crossfadeSeconds.toInt()} s",
                    s.crossfadeSeconds.toFloat(), 0f..12f, 1f,
                ) { v -> vm.update { it.copy(crossfadeSeconds = v.toDouble()) } }
            }
            FormLink("Equalizer", onClick = onEqualizer)
        }

        FormSection(
            "AirPods",
            footer = "Plays stereo music as spatial audio. Head tracking follows the setting in Control Center.",
        ) {
            FormToggle("Spatialize Stereo", s.spatializeStereo, separator = false) { v -> vm.update { it.copy(spatializeStereo = v) } }
        }

        FormSection("Network") {
            FormLabeled("Profile", network.profileName, separator = false)
            FormLabeled("Interface", network.interfaceName)
            FormLabeled("Expensive", if (network.isExpensive) "Yes" else "No")
            FormLabeled("Constrained", if (network.isConstrained) "Yes" else "No")
        }

        // ActiveStreamDiagnostic.rows: what resolution handed the player. Unknowns say so.
        FormSection("Diagnostics") {
            val track = nowPlaying?.takeIf { it.id == state.currentTrackId }
            FormLabeled(
                "Status",
                when {
                    track == null -> "Nothing playing"
                    state.errorMessage != null -> "Failed"
                    state.isBuffering -> "Resolving"
                    else -> "Active"
                },
                separator = false,
            )
            if (track != null) {
                FormLabeled("Source", track.sourceName ?: "YouTube Music")
                FormLabeled("Container", track.mimeType ?: "Unknown")
                FormLabeled("Codec", track.codec ?: "Unknown")
            }
        }
    }
}
