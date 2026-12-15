package aaravgupta.cisum.ui.screens.player

import com.kyant.backdrop.backdrops.layerBackdrop
import com.kyant.backdrop.backdrops.rememberLayerBackdrop
import aaravgupta.cisum.service.PlaybackMode
import aaravgupta.cisum.service.PlaybackModeStyle
import androidx.compose.material.icons.filled.Shuffle
import aaravgupta.cisum.data.settings.Appearance
import aaravgupta.cisum.ui.components.IOSMotion
import aaravgupta.cisum.ui.components.glassPress
import aaravgupta.cisum.ui.components.GlassSurface
import android.content.Intent
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.Cast
import androidx.compose.material.icons.filled.Explicit
import androidx.compose.material.icons.filled.FastForward
import androidx.compose.material.icons.filled.FastRewind
import androidx.compose.material.icons.filled.FormatQuote
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Repeat
import androidx.compose.material.icons.filled.RepeatOne
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.layout.layout
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.media3.common.Player

/**
 * UI/AnimatedArtwork/ArtworkNowPlayingView.swift: the cover owns the top of the screen (CoverHero,
 * breathing or ASCII per Player Appearance); everything else sits low and centred. Lyrics slide in
 * from the left, the queue from the right, on the critically damped mode spring (0.42, 1).
 *
 * ponytail: no motion-artwork video (iOS gets it from Apple Music) and the pills are translucent
 * fills, not Kyant glass. The capsule's song actions are Share only; like / add-to-playlist need
 * the library store.
 */
@Composable
fun ArtworkNowPlayingView(
    uiState: PlayerUiState,
    appearance: Appearance,
    positionMs: () -> Long,
    mode: NowPlayingMode,
    onToggleMode: (NowPlayingMode) -> Unit,
    onTogglePlayback: () -> Unit,
    onSkipPrevious: () -> Unit,
    onSkipNext: () -> Unit,
    onSeek: (Long) -> Unit,
    onCyclePlaybackMode: () -> Unit,
    playbackMode: PlaybackMode,
    actions: SongActions = SongActions(),
    /** Keeps lyrics and the queue below the record's side discs and their labels (Vinyl theme). */
    stageTopInset: androidx.compose.ui.unit.Dp = 0.dp,
    /** Behind everything: the cover hero (Animated Artwork) or the record (Vinyl). */
    background: @Composable () -> Unit,
    stage: @Composable (NowPlayingMode) -> Unit,
) {
    val track = uiState.nowPlaying
    val spring = IOSMotion.spring<Float>(0.42, 1.0)
    val show = { target: NowPlayingMode -> onToggleMode(target) }

    // The pills refract the player's own cover, not the page under the player.
    val coverBackdrop = rememberLayerBackdrop()
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        Box(Modifier.fillMaxSize().background(Color.Black).layerBackdrop(coverBackdrop)) { background() }
        androidx.compose.runtime.CompositionLocalProvider(aaravgupta.cisum.ui.components.LocalGlassBackdrop provides coverBackdrop) {
        Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = 28.dp).padding(bottom = 8.dp)) {
            Box(Modifier.padding(top = 10.dp).size(40.dp, 5.dp).align(Alignment.CenterHorizontally).background(Color.White.copy(alpha = 0.4f), CircleShape))

            AnimatedContent(
                targetState = mode,
                transitionSpec = {
                    // One strip: lyrics live left of the cover, the queue right of it.
                    val dir = if (targetState.ordinal > initialState.ordinal) 1 else -1
                    val offset = IOSMotion.spring<androidx.compose.ui.unit.IntOffset>(0.42, 1.0)
                    (slideInHorizontally(offset) { it * dir } + fadeIn(spring)) togetherWith
                        (slideOutHorizontally(offset) { -it * dir } + fadeOut(spring))
                },
                // Outset before the offscreen layer: the layer clips to its bounds, so widened inside
                // it the lyrics' first letters were cut off. iOS's mask is likewise wider (-60).
                modifier = Modifier.padding(top = stageTopInset).weight(1f).fillMaxWidth().outset(12.dp)
                    .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                    .drawWithContent {
                        drawContent()
                        drawRect(Brush.verticalGradient(0.9f to Color.Black, 1f to Color.Transparent), blendMode = BlendMode.DstIn)
                    },
                label = "artworkStage",
            ) { m -> Box(Modifier.fillMaxSize()) { if (m != NowPlayingMode.Artwork) stage(m) } }

            AnimatedVisibility(
                mode == NowPlayingMode.Artwork,
                enter = fadeIn(spring) + slideInVertically { it },
                exit = fadeOut(spring) + slideOutVertically { it },
            ) {
                Column(Modifier.fillMaxWidth().padding(bottom = 30.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(track?.title.orEmpty(), fontSize = 20.sp, fontWeight = FontWeight.SemiBold, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                        if (uiState.isExplicit) Icon(Icons.Default.Explicit, "Explicit", tint = Color.White.copy(alpha = 0.7f), modifier = Modifier.size(14.dp))
                    }
                    Text(track?.artist.orEmpty(), fontSize = 17.sp, fontWeight = FontWeight.Medium, color = Color.White.copy(alpha = 0.75f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }

            Row(Modifier.fillMaxWidth().padding(bottom = 26.dp), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                RoundPill(Icons.Default.FormatQuote, mode == NowPlayingMode.Lyrics, if (mode == NowPlayingMode.Lyrics) "Hide Lyrics" else "Lyrics") { show(NowPlayingMode.Lyrics) }
                GlassSurface(Modifier.weight(1f).height(50.dp), CircleShape, tint = Color.White.copy(alpha = 0.14f)) {
                    if (mode == NowPlayingMode.Artwork) {
                        // actionPill(spacing: 30, padding: 26), or the tighter one when that does not fit.
                        androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxSize()) {
                            val airy = maxWidth >= 243.dp
                            Row(Modifier.fillMaxSize().padding(horizontal = if (airy) 26.dp else 14.dp), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
                                SongActionButtons(track, actions, spacing = if (airy) 30.dp else 8.dp, showsPlaylistButton = true)
                            }
                        }
                    } else {
                        Box(Modifier.fillMaxSize().clickable { show(NowPlayingMode.Artwork) }.padding(horizontal = 22.dp), contentAlignment = Alignment.Center) {
                            Text("${track?.title.orEmpty()} • ${track?.artist.orEmpty()}", fontSize = 17.sp, fontWeight = FontWeight.Medium, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                    }
                }
                RoundPill(Icons.AutoMirrored.Filled.List, mode == NowPlayingMode.Queue, if (mode == NowPlayingMode.Queue) "Hide Queue" else "Queue") { show(NowPlayingMode.Queue) }
            }

            Box {
                MusicProgressScrubber(positionMs, uiState.playbackDurationMs, onSeek, Modifier.height(72.dp))
                val label = listOf(uiState.streamingServiceName, uiState.audioCodecLabel).filter { it.isNotBlank() }.joinToString(" · ")
                Text(label, fontSize = 11.sp, color = Color.White.copy(alpha = 0.6f), maxLines = 1, overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth(0.45f).padding(bottom = 2.dp), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
            }

            Row(Modifier.fillMaxWidth().padding(top = 18.dp), verticalAlignment = Alignment.CenterVertically) {
                OutputSwitcherButton()
                Spacer(Modifier.weight(1f))
                Transport(Icons.Default.FastRewind, "Previous", 40, uiState.canSkipPrevious, onSkipPrevious)
                Spacer(Modifier.weight(1f))
                Transport(if (uiState.isPlaying) Icons.Default.Pause else Icons.Default.PlayArrow, "Play/Pause", 56, track != null, onTogglePlayback)
                Spacer(Modifier.weight(1f))
                Transport(Icons.Default.FastForward, "Next", 40, uiState.canSkipNext, onSkipNext)
                Spacer(Modifier.weight(1f))
                // iOS's single mode button: off → shuffle → repeat all → repeat one, the icon cross-fading.
                AnimatedContent(playbackMode, transitionSpec = { fadeIn() togetherWith fadeOut() }, label = "mode") { mode ->
                    Icon(
                        when (mode) {
                            PlaybackMode.Shuffle -> Icons.Default.Shuffle
                            PlaybackMode.RepeatOne -> Icons.Default.RepeatOne
                            else -> Icons.Default.Repeat
                        },
                        PlaybackModeStyle.title(mode), tint = Color.White,
                        modifier = Modifier.size(40.dp).alpha(if (mode == PlaybackMode.Off) 0.55f else 1f)
                            .clickable(onClick = onCyclePlaybackMode).padding(8.dp),
                    )
                }
            }
        }
        }
    }
}

/** RoundGlassButton: a 50 dp circle, brighter while its mode is on. */
@Composable
private fun RoundPill(icon: ImageVector, isOn: Boolean, label: String, onClick: () -> Unit) {
    val press = androidx.compose.runtime.remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    GlassSurface(Modifier.glassPress(press).size(50.dp), CircleShape, tint = Color.White.copy(alpha = if (isOn) 0.35f else 0.14f)) {
        Box(
            Modifier.fillMaxSize().clip50().clickable(press, androidx.compose.material3.ripple(), onClick = onClick),
            contentAlignment = Alignment.Center,
        ) { Icon(icon, label, tint = Color.White, modifier = Modifier.size(22.dp)) }
    }
}

@Composable
private fun Transport(icon: ImageVector, label: String, size: Int, enabled: Boolean, onClick: () -> Unit) {
    Icon(icon, label, tint = Color.White, modifier = Modifier.size(size.dp).alpha(if (enabled) 1f else 0.4f).clickable(enabled = enabled, onClick = onClick))
}

/** `.padding(.horizontal, -12)`: lyrics and the queue reach 12 dp past the page margin. */
private fun Modifier.outset(horizontal: androidx.compose.ui.unit.Dp) = layout { measurable, constraints ->
    val extra = horizontal.roundToPx() * 2
    val placeable = measurable.measure(constraints.copy(minWidth = constraints.minWidth + extra, maxWidth = constraints.maxWidth + extra))
    layout(constraints.maxWidth, placeable.height) { placeable.place(-extra / 2, 0) }
}

private fun Modifier.clip50() = this.then(Modifier.graphicsLayer { shape = CircleShape; clip = true })

/** AirPlayButton: Android's system output switcher (Android 14+); an empty slot before that. */
@Composable
internal fun OutputSwitcherButton() {
    val context = LocalContext.current
    if (android.os.Build.VERSION.SDK_INT >= 34) {
        Icon(
            Icons.Default.Cast, "Audio output", tint = Color.White,
            modifier = Modifier.size(40.dp).clickable { android.media.MediaRouter2.getInstance(context).showSystemOutputSwitcher() }.padding(8.dp),
        )
    } else Spacer(Modifier.width(40.dp))
}
