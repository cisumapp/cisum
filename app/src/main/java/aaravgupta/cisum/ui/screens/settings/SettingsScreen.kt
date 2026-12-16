package aaravgupta.cisum.ui.screens.settings

import aaravgupta.cisum.data.settings.PrefetchMode
import aaravgupta.cisum.data.settings.TransitionMode
import aaravgupta.cisum.ui.components.FormLabeled
import aaravgupta.cisum.ui.components.FormPicker
import aaravgupta.cisum.ui.components.FormRow
import aaravgupta.cisum.ui.components.FormScreen
import aaravgupta.cisum.ui.components.FormSection
import aaravgupta.cisum.ui.components.FormSlider
import aaravgupta.cisum.ui.components.FormToggle
import aaravgupta.cisum.ui.components.IconTile
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.CellTower
import androidx.compose.material.icons.filled.GraphicEq
import androidx.compose.material.icons.filled.Headphones
import androidx.compose.material.icons.filled.MonitorHeart
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlin.math.roundToInt

/** A Settings page: CisumSettings.swift's `SettingsPage`s. Volume Buttons and Head Gestures have no Android API (docs/PARITY.md). */
enum class SettingsPage(val title: String, val icon: ImageVector, val tint: Color, val summary: String) {
    Playback("Playback", Icons.Filled.GraphicEq, Color(0xFFFF8D28), "How one song hands over to the next, and how it sounds."),
    AirPods("AirPods", Icons.Filled.Headphones, Color(0xFF0088FF), "Spatial audio, and nodding or shaking your head to control playback."),
    Network("Prefetch & Network", Icons.Filled.CellTower, Color(0xFF34C759), "Load the next songs ahead of time, as much as your connection allows."),
    Diagnostics("Diagnostics", Icons.Filled.MonitorHeart, Color(0xFF8E8E93), "What playback is using right now."),
}

private val AppearanceTint = Color(0xFFFF2D55)

/** SettingsPresentation.swift's `SettingsStackLayout`: one icon row per page, the version at the foot. */
@Composable
fun SettingsScreen(
    onBack: () -> Unit,
    onAppearance: () -> Unit,
    onPage: (SettingsPage) -> Unit,
    vm: SettingsViewModel = hiltViewModel(),
) {
    val s by vm.settings.collectAsStateWithLifecycle()
    // ponytail: no "Search Settings" field; seven rows don't need an index.
    FormScreen("Settings", onBack, topInset = 0.dp) {
        FormSection {
            PageRow(Icons.Filled.Palette, AppearanceTint, "Player Appearance", s.appearance.theme.displayName, separator = false, onClick = onAppearance)
            PageRow(SettingsPage.Playback, s.transitionMode.title, onPage)
            PageRow(SettingsPage.AirPods, if (s.spatializeStereo) "Spatial" else null, onPage)
        }
        FormSection { PageRow(SettingsPage.Network, null, onPage, separator = false) }
        FormSection { PageRow(SettingsPage.Diagnostics, null, onPage, separator = false) }
        VersionStamp()
    }
}

@Composable
private fun PageRow(page: SettingsPage, detail: String?, onPage: (SettingsPage) -> Unit, separator: Boolean = true) =
    PageRow(page.icon, page.tint, page.title, detail, separator) { onPage(page) }

/** `SettingsRow` in a `NavigationLink`: tile, title, detail, chevron. */
@Composable
private fun PageRow(icon: ImageVector, tint: Color, title: String, detail: String?, separator: Boolean = true, onClick: () -> Unit) {
    val c = Cisum.colors
    FormRow(separator = separator, onClick = onClick, separatorInset = 57.dp, minHeight = 59.dp) {
        IconTile(icon, tint)
        Text(title, style = IOSFont.body, color = c.textPrimary, modifier = Modifier.padding(start = 4.dp).weight(1f))
        if (detail != null) Text(detail, style = IOSFont.body, color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 112.dp))
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = c.textTertiary, modifier = Modifier.size(20.dp))
    }
}

/** "cisum v2.1 (10)", quiet at the foot of Settings. */
@Composable
private fun VersionStamp() {
    val context = LocalContext.current
    val info = remember { context.packageManager.getPackageInfo(context.packageName, 0) }
    Text(
        "cisum v${info.versionName} (${info.longVersionCode})",
        style = IOSFont.footnote, color = Cisum.colors.textTertiary, textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth().padding(top = 24.dp),
    )
}

/** A page's header: its tile, name and a line on what is inside. */
@Composable
private fun PageIntro(page: SettingsPage) = Column(
    Modifier.fillMaxWidth().padding(top = 21.dp, bottom = 7.dp),
    horizontalAlignment = Alignment.CenterHorizontally,
    verticalArrangement = Arrangement.spacedBy(8.dp),
) {
    IconTile(page.icon, page.tint, size = 56.dp)
    Text(page.title, style = IOSFont.title2, fontWeight = FontWeight.Bold, color = Cisum.colors.textPrimary)
    Text(page.summary, style = IOSFont.subheadline, color = Cisum.colors.textSecondary, textAlign = TextAlign.Center, modifier = Modifier.padding(horizontal = 16.dp))
}

@Composable
fun SettingsPageScreen(
    page: SettingsPage,
    onBack: () -> Unit,
    onEqualizer: () -> Unit,
    vm: SettingsViewModel = hiltViewModel(),
) {
    val s by vm.settings.collectAsStateWithLifecycle()
    FormScreen(page.title, onBack) {
        PageIntro(page)
        when (page) {
            SettingsPage.Playback -> {
                FormSection(footer = "AutoMix lines up the beats of two songs when it can tell their tempos, and otherwise crossfades. Songs from the same album never crossfade.") {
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
                }
                FormSection {
                    // `Label("Equalizer", systemImage: "slider.vertical.3")`.
                    FormRow(separator = false, onClick = onEqualizer) {
                        Box(Modifier.width(32.dp)) {
                            Icon(Icons.Outlined.Tune, null, tint = Cisum.colors.textPrimary, modifier = Modifier.size(22.dp).rotate(90f))
                        }
                        Text("Equalizer", style = IOSFont.body, color = Cisum.colors.textPrimary, modifier = Modifier.weight(1f))
                        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = Cisum.colors.textTertiary, modifier = Modifier.size(20.dp))
                    }
                }
            }
            SettingsPage.AirPods -> FormSection(footer = "Plays stereo music as spatial audio. Head tracking follows the setting in Control Center.") {
                FormToggle("Spatialize Stereo", s.spatializeStereo, separator = false) { v -> vm.update { it.copy(spatializeStereo = v) } }
            }
            SettingsPage.Network -> {
                val network = remember { vm.network() }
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
                FormSection("Connection") {
                    FormLabeled("Profile", network.profileName, separator = false)
                    FormLabeled("Interface", network.interfaceName)
                    FormLabeled("Expensive", if (network.isExpensive) "Yes" else "No")
                    FormLabeled("Constrained", if (network.isConstrained) "Yes" else "No")
                }
            }
            SettingsPage.Diagnostics -> {
                val state by vm.playback.playbackState.collectAsStateWithLifecycle()
                val nowPlaying by vm.music.nowPlaying.collectAsStateWithLifecycle()
                // ActiveStreamDiagnostic.rows: what resolution handed the player. Unknowns say so.
                FormSection("Active Stream", footer = "The stream playback was handed, including a fallback that replaced the ranked first choice.") {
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
    }
}
