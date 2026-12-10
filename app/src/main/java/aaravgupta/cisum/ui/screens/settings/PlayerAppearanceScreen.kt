package aaravgupta.cisum.ui.screens.settings

import aaravgupta.cisum.R
import aaravgupta.cisum.data.settings.Appearance
import aaravgupta.cisum.data.settings.PlayerThemeId
import aaravgupta.cisum.ui.components.CisumSlider
import aaravgupta.cisum.ui.components.FormPicker
import aaravgupta.cisum.ui.components.FormRow
import aaravgupta.cisum.ui.components.FormScreen
import aaravgupta.cisum.ui.components.FormSection
import aaravgupta.cisum.ui.components.FormLabeled
import aaravgupta.cisum.ui.components.FormToggle
import aaravgupta.cisum.ui.components.ToolbarButton
import aaravgupta.cisum.ui.screens.player.CoverHero
import aaravgupta.cisum.ui.screens.player.VinylDisk
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlin.math.roundToInt

/**
 * Player/UI/PlayerAppearanceView.swift: the theme and the artwork's look, tried on a live preview
 * before anything is saved. Back with changes asks first, as Cancel does.
 */
@Composable
fun PlayerAppearanceScreen(onDone: () -> Unit, vm: SettingsViewModel = hiltViewModel()) {
    val saved = vm.settings.collectAsStateWithLifecycle().value.appearance
    var draft by remember { mutableStateOf(saved) }
    var confirmsDiscard by rememberSaveable { mutableStateOf(false) }
    val hasChanges = draft != saved
    val coverUrl = vm.music.nowPlaying.collectAsStateWithLifecycle().value?.artworkUrl
    val cancel = { if (hasChanges) confirmsDiscard = true else onDone() }
    BackHandler(onBack = cancel)

    FormScreen(
        "Player Appearance", onBack = null,
        leading = { ToolbarButton("Cancel", onClick = cancel) },
        trailing = { ToolbarButton("Save", enabled = hasChanges, bold = true) { vm.update { it.copy(appearance = draft) }; onDone() } },
        header = {
            // The preview stays put above the list, so every change can be watched while it is made.
            Column(Modifier.fillMaxWidth().padding(bottom = 4.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                AppearancePreview(draft, coverUrl)
                if (coverUrl == null) Text("Play a song to preview with its cover.", style = IOSFont.caption, color = Cisum.colors.textSecondary)
            }
        },
    ) {
        FormSection {
            FormPicker("Theme", draft.theme, PlayerThemeId.entries, { it.displayName }, separator = false) { draft = draft.copy(theme = it) }
            FormRow { Text(draft.theme.summary, style = IOSFont.caption, color = Cisum.colors.textSecondary) }
        }

        // ASCII and the breathing are AGSL shaders: Android 13 and later. Older devices show the still cover.
        val shaders = android.os.Build.VERSION.SDK_INT >= 33
        if (draft.theme == PlayerThemeId.AnimatedArtwork && shaders) {
            FormSection(
                "ASCII",
                footer = if (draft.asciiArtwork) "Finer detail draws more characters, which can use more battery and cost smoothness on older devices. Coarser is lighter but rougher." else null,
            ) {
                FormToggle("ASCII Artwork", draft.asciiArtwork, separator = false) { draft = draft.copy(asciiArtwork = it) }
                if (draft.asciiArtwork) {
                    // Coarse on the left, fine on the right: the slider runs opposite to the cell height.
                    val r = Appearance.asciiCellHeightRange
                    val lo = r.start.toFloat(); val hi = r.endInclusive.toFloat()
                    FormRow {
                        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text("Detail", style = IOSFont.body, color = Cisum.colors.textPrimary)
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                Text("Coarse", style = IOSFont.caption, color = Cisum.colors.textPrimary)
                                CisumSlider(hi + lo - draft.asciiCellHeight.toFloat(), lo..hi, { v ->
                                    draft = draft.copy(asciiCellHeight = (hi + lo - v.roundToInt()).toDouble())
                                }, Modifier.weight(1f), step = 1f)
                                Text("Fine", style = IOSFont.caption, color = Cisum.colors.textPrimary)
                            }
                        }
                    }
                }
            }

            FormSection(
                "Covers Without Animated Artwork",
                footer = "Albums with no video breathe slowly instead, with warm and cool light and film grain. Reduce Motion turns this off.",
            ) {
                val grainMax = Appearance.coverGrainRange.endInclusive
                FormLabeled("Grain", "${(draft.coverGrain / grainMax * 100).roundToInt()}%", separator = false)
                Box(Modifier.padding(horizontal = 16.dp)) {
                    CisumSlider(draft.coverGrain.toFloat(), 0f..grainMax.toFloat(), { draft = draft.copy(coverGrain = it.toDouble()) })
                }
                FormLabeled("Breathing Speed", "${"%.2g".format(draft.breatheSpeed)}×")
                Box(Modifier.padding(horizontal = 16.dp)) {
                    CisumSlider(draft.breatheSpeed.toFloat(), 0.25f..3f, { draft = draft.copy(breatheSpeed = it.toDouble()) }, step = 0.25f)
                }
            }
        }

        FormSection {
            FormRow(separator = false, onClick = if (draft != Appearance.standard) ({ draft = Appearance.standard }) else null) {
                Text("Reset to Defaults", style = IOSFont.body, color = if (draft != Appearance.standard) Cisum.colors.textLink else Cisum.colors.textTertiary)
            }
        }
    }

    if (confirmsDiscard) AlertDialog(
        onDismissRequest = { confirmsDiscard = false },
        title = { Text("Discard your changes?") },
        confirmButton = { TextButton({ confirmsDiscard = false; onDone() }) { Text("Discard Changes", color = Cisum.colors.textDestructive) } },
        dismissButton = { TextButton({ confirmsDiscard = false }) { Text("Keep Editing") } },
        containerColor = Cisum.colors.surfaceElevated,
    )
}

/**
 * The player's artwork with `appearance`, drawn by the player's own views at a 393×560 screen and
 * scaled to 0.4, so the characters keep their real proportions. Corner radius 24.
 */
@Composable
private fun AppearancePreview(appearance: Appearance, url: String?) {
    val scale = 0.4f
    Box(
        Modifier.padding(vertical = 8.dp).size((393 * scale).dp, (560 * scale).dp).clip(RoundedCornerShape(24.dp)).background(Color.Black),
        contentAlignment = Alignment.Center,
    ) {
        when (appearance.theme) {
            PlayerThemeId.AnimatedArtwork -> CoverHero(
                url = url, showsCover = true, ascii = appearance.asciiArtwork, asciiCellHeight = appearance.asciiCellHeight,
                grain = appearance.coverGrain, speed = appearance.breatheSpeed, animates = true,
                modifier = Modifier.requiredSize(393.dp, 560.dp).graphicsLayer { scaleX = scale; scaleY = scale },
            )
            PlayerThemeId.Vinyl -> VinylDisk(size = 170.dp, rotationDegrees = { 0f }, artworkUrl = url)
        }
    }
}
