package aaravgupta.cisum.ui.screens.player

import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import aaravgupta.cisum.ui.components.FeedbackOn
import aaravgupta.cisum.ui.components.SymbolReplace
import androidx.compose.foundation.layout.fillMaxHeight
import kotlinx.coroutines.launch
import androidx.compose.ui.draw.drawBehind
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.requiredHeight
import androidx.compose.foundation.layout.offset
import com.kyant.backdrop.backdrops.layerBackdrop
import com.kyant.backdrop.backdrops.rememberLayerBackdrop
import aaravgupta.cisum.service.PlaybackMode
import aaravgupta.cisum.service.PlaybackModeStyle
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
import aaravgupta.cisum.ui.theme.CisumIcons
import androidx.compose.material3.Icon
import aaravgupta.cisum.ui.theme.Text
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
 * ponytail: no motion-artwork video (iOS gets it from Apple Music).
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
    onOpenArtist: (String) -> Unit = {},
    /** Keeps lyrics and the queue below the record's side discs and their labels (Vinyl theme). */
    stageTopInset: androidx.compose.ui.unit.Dp = 0.dp,
    /** Behind everything: the cover hero (Animated Artwork) or the record (Vinyl). */
    background: @Composable () -> Unit,
    stage: @Composable (NowPlayingMode) -> Unit,
) {
    val track = uiState.nowPlaying
    val spring = IOSMotion.spring<Float>(0.42, 1.0)
    val show = { target: NowPlayingMode -> onToggleMode(target) }

    // `.sensoryFeedback`: a tick for play, pause and the mode, an impact for each new song.
    FeedbackOn(uiState.isPlaying, HapticFeedbackType.SegmentTick)
    FeedbackOn(playbackMode, HapticFeedbackType.SegmentTick)
    FeedbackOn(track?.id, HapticFeedbackType.ContextClick)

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
                        if (uiState.isExplicit) Icon(CisumIcons.Explicit, "Explicit", tint = Color.White.copy(alpha = 0.7f), modifier = Modifier.size(14.dp))
                    }
                    Text(track?.artist.orEmpty(), fontSize = 17.sp, fontWeight = FontWeight.Medium, color = Color.White.copy(alpha = 0.75f), maxLines = 1, overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.clickable(androidx.compose.runtime.remember { androidx.compose.foundation.interaction.MutableInteractionSource() }, null, enabled = !track?.artist.isNullOrEmpty()) { onOpenArtist(track?.artist.orEmpty()) })
                }
            }

            Row(Modifier.fillMaxWidth().padding(bottom = 26.dp), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                RoundPill(CisumIcons.QuoteBubble, mode == NowPlayingMode.Lyrics, if (mode == NowPlayingMode.Lyrics) "Hide Lyrics" else "Lyrics") { show(NowPlayingMode.Lyrics) }
                // The pill is as wide as what is in it, centred in the slot between the round buttons.
                Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                    GlassSurface(Modifier.height(50.dp), CircleShape, tint = Color.White.copy(alpha = 0.14f)) {
                        if (mode == NowPlayingMode.Artwork) {
                            Row(Modifier.fillMaxHeight().padding(horizontal = 26.dp), verticalAlignment = Alignment.CenterVertically) {
                                SongActionButtons(track, actions, spacing = 30.dp, showsPlaylistButton = true)
                            }
                        } else {
                            Box(Modifier.fillMaxHeight().clickable { show(NowPlayingMode.Artwork) }.padding(horizontal = 22.dp), contentAlignment = Alignment.Center) {
                                Text("${track?.title.orEmpty()} • ${track?.artist.orEmpty()}", fontSize = 17.sp, fontWeight = FontWeight.Medium, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
                RoundPill(CisumIcons.ListBullet, mode == NowPlayingMode.Queue, if (mode == NowPlayingMode.Queue) "Hide Queue" else "Queue") { show(NowPlayingMode.Queue) }
            }

            Box {
                MusicProgressScrubber(positionMs, uiState.playbackDurationMs, onSeek)
                Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth(0.52f).offset(y = (-2).dp).requiredHeight(12.dp), contentAlignment = Alignment.Center) {
                    Text(uiState.streamLabel, fontSize = 10.sp, color = Color.White.copy(alpha = 0.6f), maxLines = 1, overflow = TextOverflow.MiddleEllipsis)
                }
            }

            // iOS's slots: play lays out 25 wide (75 less its -25 padding), the skips 50, repeat's tap target 44.
            Row(Modifier.fillMaxWidth().padding(top = 18.dp).height(75.dp), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                OutputSwitcherButton()
                Transport(CisumIcons.Backward, "Skip Backward", 41, 50, 50, uiState.canSkipPrevious, onSkipPrevious)
                Transport(if (uiState.isPlaying) CisumIcons.Pause else CisumIcons.Play, if (uiState.isPlaying) "Pause" else "Play", 50, 75, 25, track != null, onTogglePlayback)
                Transport(CisumIcons.Forward, "Skip Forward", 41, 50, 50, uiState.canSkipNext, onSkipNext)
                // iOS's single mode button: off → shuffle → repeat all → repeat one, the icon cross-fading.
                SymbolReplace(
                    when (playbackMode) {
                        PlaybackMode.Shuffle -> CisumIcons.Shuffle
                        PlaybackMode.RepeatOne -> CisumIcons.RepeatOne
                        else -> CisumIcons.Repeat
                    },
                ) { symbol ->
                    Icon(
                        symbol, PlaybackModeStyle.title(playbackMode), tint = Color.White,
                        modifier = Modifier.size(44.dp).alpha(if (playbackMode == PlaybackMode.Off) 0.55f else 1f)
                            .clickable(androidx.compose.runtime.remember { androidx.compose.foundation.interaction.MutableInteractionSource() }, null, onClick = onCyclePlaybackMode).padding(9.5.dp),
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
            Modifier.fillMaxSize().clip50().clickable(press, null, onClick = onClick),
            contentAlignment = Alignment.Center,
        ) { Icon(icon, label, tint = Color.White, modifier = Modifier.size(22.dp)) }
    }
}

/** Previous/TogglePlayPause/ForwardButton: the symbol over a [circle] that flashes at 60% and fades when tapped. */
@Composable
private fun Transport(icon: ImageVector, label: String, size: Int, circle: Int, slot: Int, enabled: Boolean, onClick: () -> Unit) {
    val flash = androidx.compose.runtime.remember { androidx.compose.animation.core.Animatable(0f) }
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    Box(Modifier.width(slot.dp), contentAlignment = Alignment.Center) {
        Box(
            Modifier.requiredSize(circle.dp).alpha(if (enabled) 1f else 0.5f)
                .clickable(androidx.compose.runtime.remember { androidx.compose.foundation.interaction.MutableInteractionSource() }, null, enabled = enabled) {
                    onClick()
                    scope.launch { flash.snapTo(0.6f); flash.animateTo(0f, androidx.compose.animation.core.tween(200, 200, androidx.compose.animation.core.EaseOut)) }
                }
                .drawBehind { drawCircle(Color.White, alpha = flash.value) },
            contentAlignment = Alignment.Center,
        ) { SymbolReplace(icon) { Icon(it, label, tint = Color.White, modifier = Modifier.size(size.dp)) } }
    }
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
            CisumIcons.AirPlayAudio, "Audio output", tint = Color.White,
            modifier = Modifier.size(40.dp).clickable { android.media.MediaRouter2.getInstance(context).showSystemOutputSwitcher() }.padding(10.5.dp),
        )
    } else Spacer(Modifier.width(40.dp))
}
