package aaravgupta.cisum.ui.screens.player

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import kotlin.math.roundToLong

/** Aesthetics `MusicProgressScrubber` with `SliderConfig.playbackProgress`. */
@Composable
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
internal fun MusicProgressScrubber(
    currentTimeMs: () -> Long,
    durationMs: Long,
    onSeek: (Long) -> Unit,
    modifier: Modifier = Modifier
) {
    val currentTimeMs = currentTimeMs() // read here: position changes recompose only the scrubber
    val safeDuration = durationMs.coerceAtLeast(0L)
    val clampedProgress = if (safeDuration > 0L) {
        (currentTimeMs.toFloat() / safeDuration.toFloat()).coerceIn(0f, 1f)
    } else {
        0f
    }

    var isDragging by remember { mutableStateOf(false) }
    var sliderProgress by remember { mutableFloatStateOf(clampedProgress) }

    LaunchedEffect(clampedProgress, isDragging) {
        if (!isDragging) {
            sliderProgress = clampedProgress
        }
    }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.Center
    ) {
        // SliderConfig.playbackProgress: no thumb, a 7 pt track that grows to 17 pt while scrubbing,
        // and the fill turns solid white under the finger.
        val trackHeight by androidx.compose.animation.core.animateDpAsState(if (isDragging) 17.dp else 7.dp, aaravgupta.cisum.ui.components.IOSMotion.spring(0.3, 1.0), label = "scrubHeight")
        val colors = SliderDefaults.colors(
            activeTrackColor = Color.White.copy(alpha = if (isDragging) 1f else 0.6f),
            inactiveTrackColor = Color.White.copy(alpha = 0.25f),
            disabledActiveTrackColor = Color.White.copy(alpha = 0.6f),
            disabledInactiveTrackColor = Color.White.copy(alpha = 0.25f),
        )
        Slider(
            value = sliderProgress,
            onValueChange = { value ->
                isDragging = true
                sliderProgress = value
            },
            onValueChangeFinished = {
                val targetPosition = (sliderProgress * safeDuration.toFloat()).roundToLong()
                onSeek(targetPosition)
                isDragging = false
            },
            enabled = safeDuration > 0L,
            valueRange = 0f..1f,
            colors = colors,
            thumb = { Spacer(Modifier.size(0.dp)) },
            track = { state ->
                SliderDefaults.Track(
                    state, Modifier.height(trackHeight), enabled = safeDuration > 0L, colors = colors,
                    drawStopIndicator = null, thumbTrackGapSize = 0.dp,
                )
            },
            modifier = Modifier.fillMaxWidth()
        )

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Text(
                text = formatTime(currentTimeMs),
                style = MaterialTheme.typography.labelMedium,
                color = Color.White.copy(alpha = 0.82f)
            )
            Text(
                text = formatTime(safeDuration),
                style = MaterialTheme.typography.labelMedium,
                color = Color.White.copy(alpha = 0.82f)
            )
        }
    }
}

internal fun formatTime(milliseconds: Long): String {
    val safeMillis = milliseconds.coerceAtLeast(0L)
    val totalSeconds = safeMillis / 1_000L
    val minutes = totalSeconds / 60L
    val seconds = totalSeconds % 60L
    return String.format("%02d:%02d", minutes, seconds)
}

// YouTube Music hands out covers at 180 px (`=w180-h180`), which the hero record stretched to
// 1024 px and pixelated. The size suffix asks the image server for a larger copy of the same
// cover, as the iOS app does.
internal fun String.atArtworkSize(px: Int): String = replace(Regex("=w\\d+-h\\d+"), "=w$px-h$px")

