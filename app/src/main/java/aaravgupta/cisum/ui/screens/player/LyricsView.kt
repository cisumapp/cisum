package aaravgupta.cisum.ui.screens.player

import aaravgupta.cisum.ui.components.IOSFling
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.text.style.ResolvedTextDirection
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.interaction.DragInteraction
import aaravgupta.cisum.ui.components.GlassSurface
import aaravgupta.cisum.ui.components.glassPress
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import aaravgupta.cisum.data.lyrics.LyricLine
import aaravgupta.cisum.data.lyrics.LyricPick
import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.ui.theme.Cisum
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Row
import aaravgupta.cisum.data.lyrics.Lyrics
import aaravgupta.cisum.data.lyrics.LyricsState
import aaravgupta.cisum.ui.components.IOSMotion
import aaravgupta.cisum.ui.components.SkeletonBox
import aaravgupta.cisum.ui.components.shimmering
import android.os.Build
import android.os.SystemClock
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import aaravgupta.cisum.ui.theme.CisumIcons
import androidx.compose.material3.Icon
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.abs

/** Stage/LyricsView.swift: the lyrics stage for each LyricsState. Text is on media: white. */
@Composable
fun LyricsView(
    state: LyricsState,
    currentIndex: Int?,
    positionMs: () -> Long,
    isPlaying: Boolean,
    onSeek: (Long) -> Unit,
    track: Track?,
    modifier: Modifier = Modifier,
) {
    Box(modifier, contentAlignment = Alignment.Center) {
        when (state) {
            LyricsState.Idle -> Unit
            LyricsState.Loading -> LyricsSkeleton()
            is LyricsState.Synced -> SyncedLyricsView(state.lines, currentIndex, positionMs, isPlaying, onSeek, track)
            is LyricsState.Plain -> PlainLyricsView(state.text)
            is LyricsState.Unavailable -> Column(
                Modifier.padding(30.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Icon(CisumIcons.QuoteBubble, null, tint = Color.White.copy(alpha = 0.15f), modifier = Modifier.size(40.dp))
                Text(state.message, fontSize = 17.sp, fontWeight = FontWeight.Medium, color = Color.White.copy(alpha = 0.6f))
            }
        }
    }
}

/** A vertical fade at both ends, as the `.mask { LinearGradient(stops:) }` on iOS. */
private fun Modifier.edgeFade(top: Float, bottom: Float) = this
    .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
    .drawWithContent {
        drawContent()
        drawRect(
            Brush.verticalGradient(0f to Color.Transparent, top to Color.Black, bottom to Color.Black, 1f to Color.Transparent),
            blendMode = BlendMode.DstIn,
        )
    }

@Composable
private fun SyncedLyricsView(
    lines: List<LyricLine>,
    currentIndex: Int?,
    positionMs: () -> Long,
    isPlaying: Boolean,
    onSeek: (Long) -> Unit,
    track: Track?,
) {
    val scroll = rememberScrollState()
    // The listener scrolled away: every line stays sharp and the list stays where they put it, until they tap a line or ask to follow the song again.
    var isReading by remember(lines) { mutableStateOf(false) }
    val follow = { isReading = false }
    // The lines picked for a share card. Holding a line starts it.
    var picked by remember(lines) { mutableStateOf<IntRange?>(null) }
    var card by remember { mutableStateOf<LyricCardContent?>(null) }
    LaunchedEffect(scroll, lines) {
        scroll.interactionSource.interactions.collect { if (it is DragInteraction.Start) isReading = true }
    }
    // Each line's top and height in px, for scrollTo(anchor: .center).
    val frames = remember(lines) { mutableStateMapOf<Int, Pair<Int, Int>>() }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val viewport = with(LocalDensity.current) { maxHeight.roundToPx() }
        // Line tops are inside the 180 dp padding; the scroll offset counts it.
        val inset = with(LocalDensity.current) { 180.dp.roundToPx() }
        LaunchedEffect(currentIndex, frames[currentIndex ?: -1], isReading) {
            if (isReading) return@LaunchedEffect
            val (top, height) = frames[currentIndex ?: return@LaunchedEffect] ?: return@LaunchedEffect
            scroll.animateScrollTo(inset + top + height / 2 - viewport / 2, IOSMotion.spring(0.6, 0.8))
        }
        Column(
            Modifier
                .fillMaxSize()
                .edgeFade(0.15f, 0.85f)
                .verticalScroll(scroll, flingBehavior = IOSFling)
                .padding(vertical = 180.dp),
            verticalArrangement = Arrangement.spacedBy(28.dp),
        ) {
            lines.forEachIndexed { index, line ->
                val gap = lines.getOrNull(index + 1)?.let { it.timestamp - line.timestamp } ?: 0.0
                LyricLineView(
                    line = line,
                    gapToNext = gap,
                    isActive = index == currentIndex,
                    // Capped where the styling stops changing, so a line change restyles only the
                    // few lines around it.
                    distance = minOf(currentIndex?.let { abs(index - it) } ?: index, 3),
                    positionMs = positionMs,
                    isPlaying = isPlaying,
                    isReading = isReading,
                    isPicked = picked?.contains(index),
                    onTap = {
                        val run = picked
                        if (run != null) picked = LyricPick.tapping(index, run) else { onSeek((line.timestamp * 1000).toLong()); follow() }
                    },
                    onHold = { isReading = true; picked = index..index },
                    modifier = Modifier.onGloballyPositioned { frames[index] = it.positionInParent().y.toInt() to it.size.height },
                )
            }
        }
        AnimatedVisibility(isReading, Modifier.align(Alignment.BottomEnd).padding(bottom = 56.dp), enter = fadeIn(), exit = fadeOut()) {
            val press = remember { MutableInteractionSource() }
            val run = picked
            if (run != null) Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                val count = run.last - run.first + 1
                SolidPill("Cancel", Cisum.colors.cardInk, Cisum.colors.cardPaper) { picked = null }
                SolidPill(if (count == 1) "Share line" else "Share $count lines", Cisum.colors.cardPaper, Cisum.colors.cardInk) {
                    card = LyricCardContent(lines.slice(run).map { it.text }.filter { it.isNotEmpty() }, track?.title.orEmpty(), track?.artist.orEmpty(), track?.artworkUrl)
                }
            } else GlassSurface(Modifier.glassPress(press).height(40.dp), CircleShape, tint = Color.White.copy(alpha = 0.14f)) {
                Box(Modifier.fillMaxHeight().clickable(press, null, onClick = follow).padding(horizontal = 18.dp), contentAlignment = Alignment.Center) {
                    Text("Follow along", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                }
            }
        }
    }
    card?.let { LyricCardSheet(it) { card = null } }
}

/** Solid, because these sit on picked lines at full brightness, which glass would show through. */
@Composable
private fun SolidPill(title: String, fill: Color, ink: Color, onClick: () -> Unit) {
    val press = remember { MutableInteractionSource() }
    Box(
        Modifier.glassPress(press).height(40.dp).background(fill, CircleShape).clickable(press, null, onClick = onClick).padding(horizontal = 18.dp),
        contentAlignment = Alignment.Center,
    ) { Text(title, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = ink) }
}

// ArtworkNowPlayingView sets `artworkTheme`, and both themes render through it: `.system(size: 32, weight: .bold)`.
private val lyricStyle = aaravgupta.cisum.ui.theme.sf(32f, FontWeight.Bold)

@Composable
private fun LyricLineView(
    line: LyricLine,
    gapToNext: Double,
    isActive: Boolean,
    distance: Int,
    isReading: Boolean,
    /** Whether the line is on the share card being made; null while none is. */
    isPicked: Boolean?,
    positionMs: () -> Long,
    isPlaying: Boolean,
    onTap: () -> Unit,
    onHold: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val spec = IOSMotion.spring<Float>(0.6, 0.75)
    // The artworkTheme values: every other line at 0.3, blur 2.5 per line away, capped at 7.5.
    val opacity by animateFloatAsState(if (isPicked != null) (if (isPicked) 1f else 0.3f) else if (isActive) 1f else if (isReading) 0.75f else 0.3f, spec, label = "opacity")
    val blur by animateFloatAsState(if (isReading) 0f else minOf(distance * 2.5f, 7.5f), spec, label = "blur")
    val scale by animateFloatAsState(if (isReading) 1f else listOf(1f, 0.95f, 0.9f, 0.85f)[distance], spec, label = "scale")
    val glow by animateFloatAsState(if (isActive && isPicked == null) 0.3f else 0f, spec, label = "glow")
    val style = lyricStyle.copy(shadow = Shadow(Color.White.copy(alpha = glow), blurRadius = 10f))

    Box(
        modifier
            .fillMaxWidth()
            .graphicsLayer {
                scaleX = scale; scaleY = scale
                transformOrigin = TransformOrigin(0f, 0.5f)
            }
            // Modifier.blur needs RenderEffect (API 31); older devices get opacity and scale only.
            .then(if (Build.VERSION.SDK_INT >= 31 && blur > 0.05f) Modifier.blur(blur.dp, androidx.compose.ui.draw.BlurredEdgeTreatment.Unbounded) else Modifier)
            .combinedClickable(remember { MutableInteractionSource() }, null, onLongClickLabel = "Share this line", onLongClick = onHold, onClick = onTap),
    ) {
        if (isActive && isPicked == null) {
            SungLine(line, gapToNext, positionMs, isPlaying, style)
        } else {
            Text(line.text, style = style, color = Color.White.copy(alpha = opacity))
        }
    }
}

/**
 * KaraokeText.swift: the active line at 0.3, with a soft-edged front sweeping it to full across each
 * word as it is sung. LRCLIB has line starts only, so word times are SyncedLyricsView's estimate, and
 * estimated words do not swell. Only this line runs a per-frame clock, and a frame only redraws; the
 * 250 ms position ticks are extrapolated between frames while playing.
 */
@Composable
private fun SungLine(line: LyricLine, gap: Double, positionMs: () -> Long, isPlaying: Boolean, style: TextStyle) {
    val words = remember(line, gap) { Lyrics.estimatedWords(line.text, line.timestamp, gap) }
    val text = remember(words) { words.joinToString(" ") { it.first } }
    // Where each word starts in the text.
    val starts = remember(words) { words.runningFold(0) { at, w -> at + w.first.length + 1 } }
    val frame = remember { mutableLongStateOf(0L) }
    val anchor = remember { longArrayOf(-1L, 0L) } // last tick's position, and when it arrived
    val layout = remember { mutableStateOf<TextLayoutResult?>(null) }
    LaunchedEffect(isPlaying) {
        while (isPlaying) withFrameMillis { frame.longValue = it }
    }
    Text(
        text, style = style, color = Color.White.copy(alpha = 0.3f), onTextLayout = { layout.value = it },
        modifier = Modifier.drawWithContent {
            drawContent()
            val laid = layout.value?.takeIf { it.layoutInput.text.length == text.length } ?: return@drawWithContent
            frame.longValue // read: redraw every frame while playing
            val tick = positionMs()
            if (tick != anchor[0]) { anchor[0] = tick; anchor[1] = SystemClock.uptimeMillis() }
            val now = (anchor[0] + if (isPlaying) (SystemClock.uptimeMillis() - anchor[1]).coerceAtMost(500) else 0) / 1000.0
            val current = words.indexOfLast { now >= it.second }.takeIf { it >= 0 } ?: return@drawWithContent
            val (word, start, end) = words[current]
            val fill = ((now - start) / maxOf(end - start, 0.05)).coerceIn(0.0, 1.0).toFloat()
            val row = laid.getLineForOffset(starts[current])
            val top = laid.getLineTop(row); val bottom = laid.getLineBottom(row)
            // Sung lines above the word's own, whole.
            if (row > 0) clipRect(bottom = top) { drawText(laid, Color.White) }
            // Its line up to the front. The soft edge starts and ends outside the word, so 0 is dim and 1 lit.
            val rtl = laid.getBidiRunDirection(starts[current]) == ResolvedTextDirection.Rtl
            val first = laid.getBoundingBox(starts[current]); val last = laid.getBoundingBox(starts[current] + word.length - 1)
            val left = minOf(first.left, last.left); val right = maxOf(first.right, last.right)
            val edge = minOf((bottom - top) * 0.4f, 16.dp.toPx())
            val travelled = (right - left + edge) * fill - edge
            val from = if (rtl) right - travelled else left + travelled
            drawContext.canvas.saveLayer(Rect(0f, top, size.width, bottom), Paint())
            clipRect(top = top, bottom = bottom) { drawText(laid, Color.White) }
            drawRect(
                Brush.horizontalGradient(listOf(Color.Black, Color.Transparent), startX = from, endX = if (rtl) from - edge else from + edge),
                Offset(0f, top), Size(size.width, bottom - top), blendMode = BlendMode.DstIn,
            )
            drawContext.canvas.restore()
        },
    )
}

@Composable
private fun PlainLyricsView(text: String) {
    Text(
        text,
        fontSize = 24.sp,
        fontWeight = FontWeight.Bold,
        color = Color.White.copy(alpha = 0.8f),
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState(), flingBehavior = IOSFling).padding(30.dp),
    )
}

/** LyricsSkeleton: the lyrics' left-aligned, widely spaced lines, shimmering, fading at the edges. */
@Composable
private fun LyricsSkeleton() {
    val widths = listOf(0.92f, 0.7f, 0.84f, 0.5f, 0.88f, 0.64f, 0.78f, 0.56f)
    Column(
        Modifier.fillMaxWidth().shimmering().edgeFade(0.12f, 0.7f),
        verticalArrangement = Arrangement.spacedBy(28.dp),
    ) {
        widths.forEachIndexed { i, w ->
            SkeletonBox(
                Modifier.fillMaxWidth(w).height(30.dp).graphicsLayer { alpha = if (i == 0) 1f else 1f - i * 0.08f },
                cornerRadius = 10.dp,
                onMedia = true,
            )
        }
    }
}
