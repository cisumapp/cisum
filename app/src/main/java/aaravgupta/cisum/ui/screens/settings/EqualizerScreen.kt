package aaravgupta.cisum.ui.screens.settings

import aaravgupta.cisum.data.settings.EqualizerPreset
import aaravgupta.cisum.ui.components.CisumSlider
import aaravgupta.cisum.ui.components.FormPicker
import aaravgupta.cisum.ui.components.FormRow
import aaravgupta.cisum.ui.components.FormScreen
import aaravgupta.cisum.ui.components.FormSection
import aaravgupta.cisum.ui.components.FormToggle
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.size
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle

/** Player/UI/EqualizerView.swift: on/off, a preset (or Custom), ten vertical ±12 dB band sliders. */
@Composable
fun EqualizerScreen(onBack: () -> Unit) = FormScreen("Equalizer", onBack) { EqualizerControls() }

/** The form itself, also shown in a sheet from the player's more menu. */
@Composable
fun EqualizerControls(vm: SettingsViewModel = hiltViewModel()) {
    val s by vm.settings.collectAsStateWithLifecycle()
    val preset = EqualizerPreset.matching(s.equalizerGains)
        FormSection {
            FormToggle("Equalizer", s.equalizerEnabled, separator = false) { v -> vm.update { it.copy(equalizerEnabled = v) } }
            FormPicker<EqualizerPreset?>(
                "Preset", preset, EqualizerPreset.entries + if (preset == null) listOf(null) else emptyList(),
                { it?.title ?: "Custom" },
            ) { p -> if (p != null) vm.update { it.copy(equalizerGains = p.gains) } }
        }
        FormSection(footer = "Applies to every track. Android maps the ten bands onto your device's equalizer.") {
            FormRow(separator = false) {
                Row(
                    Modifier.fillMaxWidth().padding(vertical = 8.dp).graphicsLayer { alpha = if (s.equalizerEnabled) 1f else 0.4f },
                    verticalAlignment = Alignment.Bottom,
                ) {
                    EqualizerPreset.frequencies.forEachIndexed { band, freq ->
                        Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text("%+.0f".format(s.equalizerGains[band]), style = IOSFont.caption2, color = Cisum.colors.textSecondary)
                            // A 160-wide slider turned -90°, in a 28×160 frame.
                            Box(Modifier.size(28.dp, 160.dp), contentAlignment = Alignment.Center) {
                                CisumSlider(
                                    s.equalizerGains[band], EqualizerPreset.gainRange,
                                    { v -> vm.update { it.copy(equalizerGains = it.equalizerGains.toMutableList().also { g -> g[band] = v }) } },
                                    Modifier.requiredWidth(160.dp).graphicsLayer { rotationZ = -90f },
                                    step = 1f, enabled = s.equalizerEnabled,
                                )
                            }
                            Text(if (freq >= 1000) "${(freq / 1000).toInt()}k" else "${freq.toInt()}", style = IOSFont.caption2, color = Cisum.colors.textPrimary)
                        }
                    }
                }
            }
        }
}
