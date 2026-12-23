package aaravgupta.cisum.ui.screens.player

import aaravgupta.cisum.ui.components.IOSFling
import aaravgupta.cisum.ui.theme.sf
import aaravgupta.cisum.service.PlaybackMode
import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.service.QueueState
import aaravgupta.cisum.ui.components.ArtworkImage
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import aaravgupta.cisum.ui.theme.CisumIcons
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.media3.common.Player
import kotlin.math.roundToInt

/**
 * Stage/NowPlayingQueueView.swift (the `artworkTheme` sizes, which both player themes use), after Apple Music's Playing Next: History
 * above, then what is coming, with shuffle and repeat as pill toggles. Opens scrolled to Playing
 * Next; scroll up for the past. What Autoplay (the shared StationMixer) added gets its own section.
 */
@Composable
fun QueueView(
    queue: QueueState,
    onPlay: (Int) -> Unit,
    onMove: (from: Int, to: Int) -> Unit,
    onRemove: (Int) -> Unit,
    onShuffle: () -> Unit,
    onRepeat: () -> Unit,
    onAutoplay: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val history = queue.tracks.take(queue.currentIndex.coerceAtLeast(0))
    val firstNext = queue.currentIndex + 1
    val upcoming = queue.tracks.withIndex().drop(firstNext)
    val (auto, next) = upcoming.partition { queue.autoplay && it.value.id in queue.autoplayIds }
    // History header + rows come first; Playing Next's header sits at this list index.
    val playingNextItem = if (history.isEmpty()) 0 else history.size + 1
    val list = rememberLazyListState(initialFirstVisibleItemIndex = playingNextItem)

    LazyColumn(flingBehavior = IOSFling, modifier = modifier.fillMaxSize(), state = list, contentPadding = PaddingValues(bottom = 32.dp)) {
        if (history.isNotEmpty()) {
            item(key = "history") { SectionHeader("History:") }
            itemsIndexed(history, key = { i, t -> "h$i-${t.id}" }) { i, track ->
                QueueRow(track, isPlayed = true, modifier = Modifier.clickable { onPlay(i) })
            }
        }
        item(key = "playing-next") {
            Row(Modifier.fillMaxWidth().padding(start = 4.dp, end = 4.dp, top = 12.dp, bottom = 4.dp).padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("Playing Next:", style = queueHeading, color = Color.White.copy(alpha = 0.5f))
                    if (next.isEmpty() && queue.autoplay) Text("Autoplay continues below", style = IOSFont.caption, color = Color.White.copy(alpha = 0.6f))
                }
                QueueToggle(CisumIcons.Shuffle, queue.mode == PlaybackMode.Shuffle, "Shuffle", onShuffle)
                QueueToggle(
                    if (queue.mode == PlaybackMode.RepeatOne) CisumIcons.RepeatOne else CisumIcons.Repeat,
                    queue.mode.isRepeat, "Repeat", onRepeat,
                )
                QueueToggle(CisumIcons.Infinity, queue.autoplay, "Autoplay", onAutoplay)
            }
        }
        upcomingRows(next, onPlay, onMove, onRemove)
        if (auto.isNotEmpty()) {
            item(key = "autoplay") {
                Column(Modifier.fillMaxWidth().padding(start = 4.dp, end = 4.dp, top = 12.dp, bottom = 4.dp).padding(vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("Autoplay:", style = queueHeading, color = Color.White.copy(alpha = 0.5f))
                    Text("Mixed from this station and your music", style = IOSFont.caption, color = Color.White.copy(alpha = 0.6f))
                }
            }
            upcomingRows(auto, onPlay, onMove, onRemove)
        }
    }
}

/** One section's upcoming rows; moves stay within the section, as iOS's `List.onMove`. */
private fun androidx.compose.foundation.lazy.LazyListScope.upcomingRows(
    rows: List<IndexedValue<Track>>,
    onPlay: (Int) -> Unit,
    onMove: (Int, Int) -> Unit,
    onRemove: (Int) -> Unit,
) = itemsIndexed(rows, key = { _, r -> "n${r.index}-${r.value.id}" }) { i, row ->
    ReorderableRow(
        track = row.value,
        index = row.index,
        rowsBelow = rows.size - 1 - i,
        rowsAbove = i,
        onPlay = onPlay, onMove = onMove, onRemove = onRemove,
    )
}

private val queueHeading = sf(14f, FontWeight.SemiBold)

@Composable
private fun SectionHeader(title: String) {
    Text(
        title, style = queueHeading, color = Color.White.copy(alpha = 0.5f),
        modifier = Modifier.fillMaxWidth().padding(start = 4.dp, end = 4.dp, top = 12.dp, bottom = 4.dp).padding(vertical = 6.dp),
    )
}

/** `.onMove` (drag the handle) and `.onDelete` (swipe left) on an upcoming row. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ReorderableRow(
    track: Track,
    index: Int,
    rowsBelow: Int,
    rowsAbove: Int,
    onPlay: (Int) -> Unit,
    onMove: (Int, Int) -> Unit,
    onRemove: (Int) -> Unit,
) {
    val haptics = LocalHapticFeedback.current
    val dismiss = rememberSwipeToDismissBoxState(confirmValueChange = {
        if (it == SwipeToDismissBoxValue.EndToStart) onRemove(index)
        it == SwipeToDismissBoxValue.EndToStart
    })
    var dragY by remember { mutableFloatStateOf(0f) }
    var rowHeight by remember { mutableIntStateOf(1) }

    SwipeToDismissBox(
        dismiss,
        enableDismissFromStartToEnd = false,
        backgroundContent = {
            // The rows are transparent over the player, so the red may only exist while swiping.
            if (dismiss.dismissDirection == SwipeToDismissBoxValue.EndToStart) Box(Modifier.fillMaxSize().background(Color(0xFFFF3B30)).padding(end = 20.dp), contentAlignment = Alignment.CenterEnd) {
                Text("Delete", color = Color.White, fontWeight = FontWeight.SemiBold)
            }
        },
        modifier = Modifier
            .zIndex(if (dragY != 0f) 1f else 0f)
            .graphicsLayer { translationY = dragY; shadowElevation = if (dragY != 0f) 8f else 0f },
    ) {
        QueueRow(
            track,
            modifier = Modifier.clickable { onPlay(index) },
            onSize = { rowHeight = it },
            handle = Modifier.pointerInput(index) {
                detectVerticalDragGestures(
                    onDragStart = { haptics.performHapticFeedback(HapticFeedbackType.LongPress) },
                    onDragEnd = {
                        val rows = (dragY / rowHeight).roundToInt().coerceIn(-rowsAbove, rowsBelow)
                        dragY = 0f
                        if (rows != 0) onMove(index, index + rows)
                    },
                    onDragCancel = { dragY = 0f },
                ) { _, dy -> dragY += dy }
            },
        )
    }
}

@Composable
private fun QueueRow(
    track: Track,
    modifier: Modifier = Modifier,
    isPlayed: Boolean = false,
    onSize: (Int) -> Unit = {},
    handle: Modifier? = null,
) {
    Row(
        modifier
            .fillMaxWidth()
            .graphicsLayer { alpha = if (isPlayed) 0.5f else 1f }
            .padding(horizontal = 4.dp, vertical = 8.dp)
            .onSizeChanged { onSize(it.height) },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        ArtworkImage(track.artworkUrl, Modifier.size(48.dp), RoundedCornerShape(6.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(track.title, style = sf(16f, FontWeight.Medium), color = Color.White.copy(alpha = 0.8f), maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(track.artist, style = sf(14f, FontWeight.Medium), color = Color.White.copy(alpha = 0.5f), maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (handle != null) {
            Icon(CisumIcons.Lines, "Reorder", tint = Color.White.copy(alpha = 0.45f), modifier = handle.size(24.dp).padding(2.5.dp))
        }
    }
}

/** A pill toggle, filled white when on; glass when off. */
@Composable
private fun QueueToggle(icon: androidx.compose.ui.graphics.vector.ImageVector, isOn: Boolean, label: String, onClick: () -> Unit) {
    val haptics = LocalHapticFeedback.current
    val content = @Composable {
        Box(
            Modifier.fillMaxSize().clip(CircleShape).clickable { haptics.performHapticFeedback(HapticFeedbackType.SegmentTick); onClick() },
            contentAlignment = Alignment.Center,
        ) { Icon(icon, label, tint = if (isOn) Color.Black else Color.White, modifier = Modifier.size(19.dp)) }
    }
    val size = Modifier.size(width = 44.dp, height = 30.dp)
    if (isOn) Box(size.background(Color.White, CircleShape)) { content() }
    else aaravgupta.cisum.ui.components.GlassSurface(size, CircleShape, tint = Color.White.copy(alpha = 0.14f)) { content() }
}
