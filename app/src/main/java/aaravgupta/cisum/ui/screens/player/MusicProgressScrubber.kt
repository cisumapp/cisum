package aaravgupta.cisum.ui.screens.player

import aaravgupta.cisum.ui.components.IOSMotion
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.horizontalDrag
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.requiredHeight
import androidx.compose.material3.LocalTextStyle
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.roundToLong

/** `.cisumTrackInactive`; iOS lays the fill and the times over it a second time. */
private val Track = Color.White.copy(alpha = 0.22f)
private val TrackTwice = Color.White.copy(alpha = 0.39f)

/**
 * Aesthetics `MusicProgressScrubber` with `SliderConfig.playbackProgress`, in the player's 30 pt frame:
 * a 7 pt track (17 under the finger) centred 7.85 from the top, the times centred at 25.35.
 * A drag moves the song from where it is; the finger's own position doesn't matter.
 */
@Composable
internal fun MusicProgressScrubber(currentTimeMs: () -> Long, durationMs: Long, onSeek: (Long) -> Unit, modifier: Modifier = Modifier) {
    val duration = durationMs.coerceAtLeast(0L)
    val seek by rememberUpdatedState(onSeek)
    val now by rememberUpdatedState(currentTimeMs)
    var dragging by remember { mutableStateOf(false) }
    var dragged by remember { mutableFloatStateOf(0f) }
    fun played() = if (duration > 0) (now().toFloat() / duration).coerceIn(0f, 1f) else 0f
    val progress = if (dragging) dragged else played() // read here: position changes recompose only the scrubber
    val smooth = IOSMotion.spring<androidx.compose.ui.unit.Dp>(0.25, 0.95)
    val height by animateDpAsState(if (dragging) 17.dp else 7.dp, smooth, label = "scrubHeight")
    val inset by animateDpAsState(if (dragging) 3.dp else 12.dp, smooth, label = "scrubInset")

    Box(
        modifier.fillMaxWidth().height(30.dp)
            .semantics {
                contentDescription = "Track position"
                progressBarRangeInfo = ProgressBarRangeInfo(progress, 0f..1f)
                setProgress { seek((it.coerceIn(0f, 1f) * duration).roundToLong()); true }
            }
            .pointerInput(duration) {
                if (duration <= 0) return@pointerInput
                awaitEachGesture {
                    val down = awaitFirstDown()
                    val start = played()
                    dragged = start
                    dragging = true
                    var moved = 0f
                    val ended = horizontalDrag(down.id) {
                        moved += it.positionChange().x
                        it.consume()
                        dragged = (start + moved / size.width).coerceIn(0f, 1f)
                    }
                    if (ended && moved != 0f) seek((dragged * duration).roundToLong())
                    dragging = false
                }
            },
    ) {
        Canvas(Modifier.fillMaxSize()) {
            val h = height.toPx()
            val top = 7.85.dp.toPx() - h / 2
            val radius = CornerRadius(minOf(h / 2, 15.dp.toPx()))
            clipPath(Path().apply { addRoundRect(RoundRect(Rect(Offset(0f, top), Size(size.width, h)), radius)) }) {
                drawRect(Track, Offset(0f, top), Size(size.width, h))
                drawRect(if (dragging) Color.White else Track, Offset(0f, top), Size(size.width * progress, h))
            }
        }
        val style = LocalTextStyle.current.copy(fontFeatureSettings = "tnum")
        val ink = if (dragging) Color.White else TrackTwice
        val shown = if (dragging) (dragged * duration).roundToLong() else currentTimeMs()
        Box(Modifier.fillMaxWidth().offset(y = 18.2.dp).requiredHeight(14.3.dp)) {
            Text(formatTime(shown), Modifier.align(Alignment.CenterStart).offset(x = inset), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = ink, style = style, softWrap = false)
            Text(formatTime(duration), Modifier.align(Alignment.CenterEnd).offset(x = -inset), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = ink, style = style, softWrap = false)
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

