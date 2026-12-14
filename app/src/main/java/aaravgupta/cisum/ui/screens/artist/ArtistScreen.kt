package aaravgupta.cisum.ui.screens.artist

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.remote.swift.CatalogArtist
import aaravgupta.cisum.data.remote.swift.CatalogPages
import aaravgupta.cisum.playback.PlaybackCoordinator
import aaravgupta.cisum.ui.components.ArtworkImage
import aaravgupta.cisum.ui.components.PaletteScrollView
import aaravgupta.cisum.ui.components.SkeletonBox
import aaravgupta.cisum.ui.components.TrackListItem
import aaravgupta.cisum.ui.components.formatDuration
import aaravgupta.cisum.ui.components.rememberPalette
import aaravgupta.cisum.ui.screens.album.CatalogRoutes
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import aaravgupta.cisum.ui.components.IOSMotion
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Shuffle
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject

/** ArtistView.swift's data: the Catalog page for a name (and browse id when known). */
@HiltViewModel
class ArtistViewModel @Inject constructor(
    saved: SavedStateHandle,
    private val playback: PlaybackCoordinator,
) : ViewModel() {
    val name: String = saved["name"] ?: ""
    private val browseId: String? = saved.get<String>("id")?.ifEmpty { null }
    private val _page = MutableStateFlow<CatalogArtist?>(null)
    val page = _page.asStateFlow()
    private val _loading = MutableStateFlow(true)
    val loading = _loading.asStateFlow()

    init {
        viewModelScope.launch {
            _page.value = runCatching { CatalogPages.artist(name, browseId) }.getOrNull()
            _loading.value = false
        }
    }

    fun play(index: Int, shuffled: Boolean = false) {
        val songs = _page.value?.topSongs.orEmpty().ifEmpty { return }
        val queue = if (shuffled) songs.shuffled() else songs
        playback.play(if (shuffled) queue.first() else songs[index.coerceIn(0, songs.lastIndex)], queue)
    }
}

/**
 * ArtistView.swift: the photo as a wide hero (max(260, 56% of the height)), the name and Shuffle /
 * Play lifted 80 over its faded foot, top songs, then shelves of albums, singles, playlists and
 * similar artists, and About. ponytail: no Follow (needs the `Artist` model, phase 3c) and no
 * toolbar hand-over of the buttons.
 */
@Composable
fun ArtistScreen(onOpen: (String) -> Unit, vm: ArtistViewModel = hiltViewModel()) {
    val page by vm.page.collectAsStateWithLifecycle()
    val loading by vm.loading.collectAsStateWithLifecycle()
    val palette = rememberPalette(page?.photoUrl)
    val primary = palette?.title ?: Cisum.colors.primaryText
    val secondary = palette?.songs ?: Cisum.colors.secondaryText

    BoxWithConstraints {
        val heroHeight = maxOf(260.dp, maxHeight * 0.56f)
        PaletteScrollView(palette, heroHeight = heroHeight, hero = {
            Box(Modifier.fillMaxSize()) {
                ArtworkImage(page?.photoUrl?.replace(Regex("=w\\d+-h\\d+"), "=w1200-h1200"), Modifier.fillMaxSize())
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.55f to Color.Transparent, 1f to (palette?.background ?: Cisum.colors.bg))))
            }
        }) {
            Column(Modifier.offset(y = (-80).dp).padding(horizontal = 24.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Text(page?.name ?: vm.name, fontSize = 34.sp, fontWeight = FontWeight.Bold, color = primary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Spacer(Modifier.weight(1f))
                    DetailActionButton(Icons.Filled.Shuffle, null) { vm.play(0, shuffled = true) }
                    DetailActionButton(Icons.Filled.PlayArrow, "Play") { vm.play(0) }
                }
            }
            AnimatedContent(page, transitionSpec = { fadeIn(IOSMotion.easeOut(0.35)) togetherWith fadeOut(IOSMotion.easeOut(0.35)) }, label = "sections") { p ->
                Column(Modifier.offset(y = (-60).dp)) {
                    when {
                        p != null -> Sections(p, vm, onOpen, primary, secondary)
                        loading -> Skeleton()
                        else -> Text("Couldn't load this artist.", style = IOSFont.subheadline, color = secondary, modifier = Modifier.padding(24.dp))
                    }
                }
            }
        }
    }
}

@Composable
private fun Sections(p: CatalogArtist, vm: ArtistViewModel, onOpen: (String) -> Unit, primary: Color, secondary: Color) {
    if (p.topSongs.isNotEmpty()) {
        SectionHeader("Top Songs", primary, Modifier.padding(horizontal = 24.dp, vertical = 16.dp))
        p.topSongs.take(5).forEachIndexed { i, t ->
            TrackListItem(t.title, t.album ?: t.artist, t.artworkUrl, Modifier.padding(horizontal = 16.dp).clickable { vm.play(i) }, formatDuration(t.durationMs), t.isExplicit)
        }
    }
    Shelf("Albums", p.albums, primary) { a -> Card(a.artworkUrl, a.title, a.year ?: "", RoundedCornerShape(10.dp), primary, secondary) { onOpen(CatalogRoutes.album(a.title, a.artist ?: p.name, a.artworkUrl, a.browseId, a.json)) } }
    Shelf("Singles & EPs", p.singles, primary) { a -> Card(a.artworkUrl, a.title, a.year ?: "", RoundedCornerShape(10.dp), primary, secondary) { onOpen(CatalogRoutes.album(a.title, a.artist ?: p.name, a.artworkUrl, a.browseId, a.json)) } }
    Shelf("Playlists", p.playlists, primary) { pl -> Card(pl.artworkUrl, pl.title, pl.owner ?: "", RoundedCornerShape(10.dp), primary, secondary) { onOpen(CatalogRoutes.playlist(pl.title, pl.owner, pl.artworkUrl, pl.browseId)) } }
    Shelf("Fans Also Like", p.similar, primary, cardInset = 12) { a -> Card(a.photoUrl, a.name, a.audience ?: "", CircleShape, primary, secondary) { onOpen(CatalogRoutes.artist(a.name, a.browseId)) } }
    p.about?.takeIf { it.isNotBlank() }?.let { About(it, primary, secondary) }
}

/** ArtistSectionHeader: "Title ›", title-size bold. */
@Composable
private fun SectionHeader(title: String, color: Color, modifier: Modifier = Modifier) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(title, style = IOSFont.title, fontWeight = FontWeight.Bold, color = color)
        Icon(Icons.Filled.ChevronRight, null, tint = color, modifier = Modifier.size(22.dp))
    }
}

/** ArtistShelf: a heading over cards scrolling edge to edge, each with its own side padding. */
@Composable
private fun <T> Shelf(title: String, items: List<T>, color: Color, cardInset: Int = 28, card: @Composable (T) -> Unit) {
    if (items.isEmpty()) return
    Column(Modifier.padding(vertical = 16.dp)) {
        SectionHeader(title, color, Modifier.padding(horizontal = 24.dp).padding(bottom = 16.dp))
        LazyRow(contentPadding = PaddingValues(horizontal = (24 - cardInset).coerceAtLeast(0).dp)) {
            items(items) { Box(Modifier.padding(horizontal = cardInset.dp / 2)) { card(it) } }
        }
    }
}

@Composable
private fun Card(url: String?, title: String, subtitle: String, shape: Shape, primary: Color, secondary: Color, onClick: () -> Unit) {
    Column(Modifier.width(160.dp).clickable(onClick = onClick), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        ArtworkImage(url, Modifier.size(160.dp), shape)
        Spacer(Modifier.height(6.dp))
        Text(title, style = IOSFont.subheadline, fontWeight = FontWeight.Medium, color = primary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (subtitle.isNotEmpty()) Text(subtitle, style = IOSFont.subheadline, color = secondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** ArtistAbout: four lines until More is tapped (snappy). */
@Composable
private fun About(text: String, primary: Color, secondary: Color) {
    var expanded by remember { mutableStateOf(false) }
    Column(Modifier.padding(24.dp).animateContentSize(tween(250)), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SectionHeader("About", primary)
        Text(text, style = IOSFont.body, color = secondary, maxLines = if (expanded) Int.MAX_VALUE else 4, overflow = TextOverflow.Ellipsis)
        Text(if (expanded) "Less" else "More", style = IOSFont.body, fontWeight = FontWeight.SemiBold, color = primary, modifier = Modifier.clickable { expanded = !expanded })
    }
}

/** DetailActionButton: a 44-high capsule, white symbol and label on a translucent fill. */
@Composable
private fun DetailActionButton(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String?, onClick: () -> Unit) {
    Row(
        Modifier.height(44.dp).background(Color.Black.copy(alpha = 0.32f), CircleShape).clickable(onClick = onClick)
            .padding(horizontal = if (label == null) 14.dp else 18.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Icon(icon, label, tint = Color.White, modifier = Modifier.size(18.dp))
        if (label != null) Text(label, style = IOSFont.body, fontWeight = FontWeight.SemiBold, color = Color.White)
    }
}

/** ArtistPageSkeleton. */
@Composable
private fun Skeleton() {
    Column(Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        SkeletonBox(Modifier.size(140.dp, 28.dp), cornerRadius = 6.dp, onMedia = true)
        repeat(5) { SkeletonBox(Modifier.fillMaxWidth().height(56.dp), cornerRadius = 8.dp, onMedia = true) }
    }
}
