package aaravgupta.cisum.ui.screens.playlists

import aaravgupta.cisum.ui.theme.CisumIcons
import aaravgupta.cisum.ui.components.CisumMenuItem
import aaravgupta.cisum.ui.components.CisumMenu
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.draw.clip
import androidx.compose.material3.Icon
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.clickable
import aaravgupta.cisum.ui.components.shareCisumLink
import kotlinx.coroutines.launch
import androidx.compose.runtime.rememberCoroutineScope
import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.ui.components.ArtworkImage
import aaravgupta.cisum.ui.components.CardOpenTransition
import aaravgupta.cisum.ui.components.DetailHeroBlends
import aaravgupta.cisum.ui.components.DetailPlayShuffleRow
import aaravgupta.cisum.ui.components.IOSMotion
import aaravgupta.cisum.ui.components.PageInk
import aaravgupta.cisum.ui.components.TrackActions
import aaravgupta.cisum.ui.components.TrackListSkeleton
import aaravgupta.cisum.ui.components.TrackMenuRow
import aaravgupta.cisum.ui.components.layoutScale
import aaravgupta.cisum.ui.components.rememberPalette
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.HorizontalDivider
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.cos
import kotlin.math.sin

/**
 * Playlists/PlaylistCard.swift `init(remote:)`: a 175 × scale cover in a CardOpenTransition,
 * 24 × scale either side and 16 above and below, painted in the artwork's palette background.
 * Open, it is PlaylistTrackListView under the expanded PlaylistCover.
 */
@Composable
fun PlaylistCard(
    title: String,
    artworkUrl: String?,
    /** Its YouTube Music id, which its link is made from. */
    browseId: String,
    actions: TrackActions,
    /** Null where the card has no way in to the Library, as on an artist's page. */
    onAddToLibrary: ((List<Track>) -> Unit)? = null,
    /** The cover as wide as a TrackCard's sleeve, for a page that shows both. */
    songSized: Boolean = false,
    loadTracks: suspend () -> List<Track>,
) {
    val coverScale = if (songSized) 138f / 175f else 1f
    val s = layoutScale() * coverScale
    val bg = rememberPalette(artworkUrl)?.background ?: Color.Black
    // Made when the card is, as `Models.Playlist(...)` is on iOS: the expanded cover shows it.
    val createdAt = remember { Date() }
    Column(Modifier.padding(horizontal = (24 * s).dp, vertical = 16.dp)) {
        CardOpenTransition(
            Modifier.size((175 * s).dp),
            backgroundColor = bg,
            hero = { expanded -> PlaylistCover(expanded, title, createdAt, artworkUrl, bg, scale = coverScale) },
        ) { _ -> PlaylistTrackList(bg, browseId, title, actions, onAddToLibrary, loadTracks) }
    }
}

/**
 * PlaylistCover.swift. Collapsed: the palette-tinted fan of three cards behind the cover and a
 * paper label with the title. Expanded: the fan and label go, the hero blends in, and the title
 * and date sit bottom-left. Changes ride `playerExpandAnimation` (spring 0.5, 0.8).
 */
@Composable
fun PlaylistCover(expanded: Boolean, title: String, createdAt: Date, artworkUrl: String?, background: Color, showAllImages: Boolean = true, inks: PageInk = PageInk(background), scale: Float = 1f) {
    val collapsed by animateFloatAsState(if (expanded) 0f else 1f, IOSMotion.spring(0.5, 0.8), label = "playlistCover")
    Box(Modifier.fillMaxSize()) {
        if (showAllImages) {
            FanCard(background.copy(alpha = 0.9f), 30f * scale, -25f * scale, 5f, 0.5f, collapsed)
            FanCard(background.copy(alpha = 0.7f), -30f * scale, 0f, -15f, 0.3f, collapsed)
            FanCard(background.copy(alpha = 0.5f), 30f * scale, 25f * scale, 15f, 0.5f, collapsed)
        }
        Box(Modifier.fillMaxSize().background(background).background(Color.Black.copy(alpha = 0.1f * collapsed)))
        ArtworkImage(artworkUrl, Modifier.fillMaxSize())
        AnimatedVisibility(!expanded, Modifier.align(Alignment.Center), enter = fadeIn(IOSMotion.spring(0.5, 0.8)), exit = fadeOut(IOSMotion.spring(0.5, 0.8))) {
            // A paper label stuck on the cover: ink on white in both modes.
            Text(
                title, style = if (scale < 1f) IOSFont.caption else IOSFont.subheadline, fontWeight = FontWeight.SemiBold, color = Cisum.colors.textOnAccent,
                modifier = Modifier.background(Color.White).padding(4.dp),
            )
        }
        AnimatedVisibility(expanded, Modifier.fillMaxSize(), enter = fadeIn(IOSMotion.spring(0.5, 0.8)), exit = fadeOut(IOSMotion.spring(0.5, 0.8))) {
            Box(Modifier.fillMaxSize()) {
                DetailHeroBlends(background)
                Column(Modifier.align(Alignment.BottomStart).padding(16.dp)) {
                    Text(title, style = IOSFont.title, fontWeight = FontWeight.Bold, color = inks.primary, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    // `Date.formatted()`: numeric date with a four-digit year and the short time, in the device's locale.
                    val pattern = android.text.format.DateFormat.getBestDateTimePattern(Locale.getDefault(), "yyyyMdjmm")
                    Text(SimpleDateFormat(pattern, Locale.getDefault()).format(createdAt), fontWeight = FontWeight.SemiBold, style = IOSFont.body, color = inks.secondary)
                }
            }
        }
    }
}

/** One card of the fan: `.offset(x, y).rotationEffect(deg).scaleEffect(0.8)`, so the offset turns and shrinks with it. */
@Composable
private fun FanCard(color: Color, x: Float, y: Float, degrees: Float, dim: Float, collapsed: Float) {
    val r = Math.toRadians(degrees.toDouble())
    Box(
        Modifier.fillMaxSize().graphicsLayer {
            translationX = 0.8f * (x * cos(r) - y * sin(r)).toFloat() * density
            translationY = 0.8f * (x * sin(r) + y * cos(r)).toFloat() * density
            rotationZ = degrees
            scaleX = 0.8f; scaleY = 0.8f
            alpha = collapsed
            shadowElevation = 5.dp.toPx()
        }.background(color).background(Color.Black.copy(alpha = dim * collapsed)),
    )
}

/**
 * PlaylistTrackListView, not as a detail page: at least 1900 tall so the cover can scroll, the
 * list 16 in. Skeleton (8 rows) until the tracks arrive, crossfaded in (easeOut 0.3); then the
 * song count, Play / Shuffle, and the rows with dividers, inked for the palette background.
 */
@Composable
private fun PlaylistTrackList(bg: Color, browseId: String, title: String, actions: TrackActions, onAddToLibrary: ((List<Track>) -> Unit)?, loadTracks: suspend () -> List<Track>) {
    var tracks by remember { mutableStateOf<List<Track>?>(null) }
    LaunchedEffect(Unit) { tracks = runCatching { loadTracks() }.getOrDefault(emptyList()) }
    val inks = PageInk(bg)
    val ink = inks.primary
    val secondary = inks.secondary
    Box(Modifier.fillMaxWidth().heightIn(min = 1900.dp)) {
        Crossfade(tracks, Modifier.padding(16.dp), animationSpec = IOSMotion.easeOut(0.3), label = "playlistTracks") { list ->
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                when {
                    list == null -> TrackListSkeleton(8)
                    list.isEmpty() -> Text("No tracks found", color = secondary, modifier = Modifier.padding(16.dp))
                    else -> {
                        Column(Modifier.padding(horizontal = 16.dp).padding(bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                            Row(Modifier.height(44.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text("${list.size} ${if (list.size == 1) "song" else "songs"}", style = IOSFont.subheadline, fontWeight = FontWeight.Medium, color = secondary)
                                Spacer(Modifier.weight(1f))
                                RemotePlaylistMenu(secondary, browseId, title, onAddToLibrary?.let { add -> { add(list) } })
                            }
                            DetailPlayShuffleRow(bg, play = { actions.play(list, 0) }, shuffle = { actions.play(list.shuffled(), 0) })
                        }
                        list.forEachIndexed { i, t ->
                            TrackMenuRow(t, actions, subtitle = t.artist, primary = ink, secondary = secondary) { actions.play(list, i) }
                            HorizontalDivider(Modifier.padding(horizontal = 16.dp), 0.5.dp, ink.copy(alpha = 0.1f))
                        }
                    }
                }
            }
        }
    }
}

/** The header's "…": Share, and Add to Library where the card offers it. */
@Composable
private fun RemotePlaylistMenu(tint: Color, browseId: String, title: String, onAdd: (() -> Unit)?) {
    var open by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    Box(Modifier.size(44.dp).clip(CircleShape).clickable { open = true }, contentAlignment = Alignment.Center) {
        Icon(CisumIcons.Ellipsis, "More", tint = tint, modifier = Modifier.size(20.dp))
        CisumMenu(open, { open = false }) {
            CisumMenuItem("Share", CisumIcons.Share) {
                open = false
                scope.launch { shareCisumLink(context, "link.playlist", "browseId" to browseId, "name" to title) }
            }
            if (onAdd != null) CisumMenuItem("Add to Library", CisumIcons.Plus) { open = false; onAdd() }
        }
    }
}
