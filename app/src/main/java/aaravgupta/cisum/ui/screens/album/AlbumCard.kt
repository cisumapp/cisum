package aaravgupta.cisum.ui.screens.album

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.ui.components.ArtworkImage
import aaravgupta.cisum.ui.components.CardOpenTransition
import aaravgupta.cisum.ui.components.DetailHeroBlends
import aaravgupta.cisum.ui.components.DetailPlayShuffleRow
import aaravgupta.cisum.ui.components.IOSMotion
import aaravgupta.cisum.ui.components.PageInk
import aaravgupta.cisum.ui.components.TrackListSkeleton
import aaravgupta.cisum.ui.components.TrackMenuRow
import aaravgupta.cisum.ui.components.layoutScale
import aaravgupta.cisum.ui.components.rememberPalette
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.animation.Crossfade
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.GenericShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp

/** ExtrusionShape.swift: a square with two opposite corners cut by 5, so the edge reads as a side. */
private val Extrusion = GenericShape { size, _ ->
    val o = 5f * size.width / 175f
    moveTo(0f, 0f); lineTo(size.width - o, 0f); lineTo(size.width, o)
    lineTo(size.width, size.height); lineTo(o, size.height); lineTo(0f, size.height - o); close()
}

/** AlbumCover.swift: the cover on an extruded edge of its colour; expanded, the hero with title and year. */
@Composable
fun AlbumCover(expanded: Boolean, title: String, year: String?, artworkUrl: String?, background: Color, ink: PageInk = PageInk(background)) {
    Box(Modifier.fillMaxSize()) {
        Box(Modifier.fillMaxSize().background(background, Extrusion).then(if (expanded) Modifier else Modifier.background(Color.Black.copy(alpha = 0.1f), Extrusion)))
        val edge = if (expanded) 0.dp else 5.dp
        ArtworkImage(artworkUrl?.replace(Regex("=w\\d+-h\\d+"), "=w800-h800"), Modifier.fillMaxSize().padding(end = edge, bottom = edge))
        if (expanded) {
            DetailHeroBlends(background)
            Column(Modifier.align(Alignment.BottomStart).padding(16.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(title, style = IOSFont.title, fontWeight = FontWeight.Bold, color = ink.primary)
                if (!year.isNullOrEmpty()) Text(year, style = IOSFont.body, fontWeight = FontWeight.SemiBold, color = ink.secondary)
            }
        }
    }
}

/** AlbumCard.swift `init(remote:)`: a 175 cover that opens into its page, 24 either side, 16 above and below. */
@Composable
fun AlbumCard(title: String, year: String?, artworkUrl: String?, play: (List<Track>, Int) -> Unit, loadTracks: suspend () -> List<Track>) {
    val s = layoutScale()
    val bg = rememberPalette(artworkUrl)?.background ?: Color.Black
    Column(Modifier.padding(horizontal = (24 * s).dp, vertical = 16.dp)) {
        CardOpenTransition(Modifier.size((175 * s).dp), backgroundColor = bg, hero = { AlbumCover(it, title, year, artworkUrl, bg) }) {
            var tracks by remember { mutableStateOf<List<Track>?>(null) }
            LaunchedEffect(Unit) { tracks = runCatching { loadTracks() }.getOrDefault(emptyList()) }
            val ink = PageInk(bg)
            Box(Modifier.fillMaxWidth().heightIn(min = 1900.dp)) {
                Crossfade(tracks, Modifier.padding(16.dp), animationSpec = IOSMotion.easeOut(0.3), label = "albumTracks") { list ->
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        when {
                            list == null -> TrackListSkeleton(8)
                            list.isEmpty() -> Text("No tracks found", style = IOSFont.body, color = ink.secondary, modifier = Modifier.padding(16.dp))
                            else -> {
                                DetailPlayShuffleRow(bg, Modifier.padding(bottom = 12.dp), play = { play(list, 0) }, shuffle = { play(list.shuffled(), 0) })
                                list.forEachIndexed { i, t ->
                                    TrackMenuRow(t, subtitle = t.artist, primary = ink.primary, secondary = ink.secondary) { play(list, i) }
                                    HorizontalDivider(Modifier.padding(horizontal = 16.dp), 0.5.dp, ink.primary.copy(alpha = 0.1f))
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
