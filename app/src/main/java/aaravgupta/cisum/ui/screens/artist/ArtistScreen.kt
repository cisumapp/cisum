package aaravgupta.cisum.ui.screens.artist

import aaravgupta.cisum.ui.components.IOSFling
import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.remote.swift.CatalogArtist
import aaravgupta.cisum.data.remote.swift.CatalogPages
import aaravgupta.cisum.data.repository.LibraryArtist
import aaravgupta.cisum.data.repository.LibraryRepository
import aaravgupta.cisum.data.settings.AppSettings
import aaravgupta.cisum.data.settings.FollowedArtist
import aaravgupta.cisum.playback.PlaybackCoordinator
import aaravgupta.cisum.ui.components.ArtworkImage
import aaravgupta.cisum.ui.components.DetailActionButton
import aaravgupta.cisum.ui.components.DetailHeroBlends
import aaravgupta.cisum.ui.components.ToolbarButton
import aaravgupta.cisum.ui.components.IOSMotion
import aaravgupta.cisum.ui.components.MediaTile
import aaravgupta.cisum.ui.components.PageInk
import aaravgupta.cisum.ui.components.PaletteScrollView
import aaravgupta.cisum.ui.components.SkeletonBox
import aaravgupta.cisum.ui.components.TrackActions
import aaravgupta.cisum.ui.components.TrackListSkeleton
import aaravgupta.cisum.ui.components.TrackMenuRow
import aaravgupta.cisum.ui.components.layoutScale
import aaravgupta.cisum.ui.components.mediaPress
import aaravgupta.cisum.ui.components.rememberPalette
import aaravgupta.cisum.ui.components.shimmering
import aaravgupta.cisum.ui.screens.album.AlbumCard
import aaravgupta.cisum.ui.screens.album.CatalogRoutes
import aaravgupta.cisum.ui.screens.library.LibraryRoutes
import aaravgupta.cisum.ui.screens.playlists.PlaylistCard
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.CisumIcons
import aaravgupta.cisum.ui.theme.IOSFont
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.animation.Crossfade
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.layout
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

/** ArtistView.swift's data: the Catalog page for a name (and browse id when known), and whether they are followed. */
@HiltViewModel
class ArtistViewModel @Inject constructor(
    saved: SavedStateHandle,
    private val playback: PlaybackCoordinator,
    private val library: LibraryRepository,
    private val settings: AppSettings,
) : ViewModel(), TrackActions {
    val name: String = saved["name"] ?: ""
    private val browseId: String? = saved.get<String>("id")?.ifEmpty { null }
    private val _page = MutableStateFlow<CatalogArtist?>(null)
    val page = _page.asStateFlow()
    private val _loading = MutableStateFlow(true)
    val loading = _loading.asStateFlow()
    val settingsState = settings.settings

    override val libraryState = library.state
    override suspend fun isSaved(track: Track) = library.isSaved(track)
    override suspend fun toggleSaved(track: Track) = library.toggleSaved(track)
    override fun addToPlaylist(track: Track, playlistID: String) { viewModelScope.launch { library.add(track, playlistID) } }
    override fun createAndAdd(track: Track, name: String) { viewModelScope.launch { library.create(name)?.let { library.add(track, it) } } }
    override fun play(tracks: List<Track>, start: Int) { tracks.getOrNull(start)?.let { playback.play(it, tracks) } }

    init {
        viewModelScope.launch {
            _page.value = runCatching { CatalogPages.artist(name, browseId) }.getOrNull()
            _loading.value = false
        }
    }

    private fun matches(a: FollowedArtist) = if (browseId != null && a.browseId != null) a.browseId == browseId else a.name.equals(name, ignoreCase = true)
    fun isFollowed(all: List<FollowedArtist>) = all.any(::matches)

    /** Following puts the artist in the Library, where their whole page stays a tap away. */
    fun toggleFollow() = settings.update { s ->
        val rest = s.followedArtists.filterNot(::matches)
        s.copy(followedArtists = if (rest.size < s.followedArtists.size) rest else rest + FollowedArtist(_page.value?.name ?: name, browseId ?: _page.value?.browseId, _page.value?.photoUrl))
    }

    fun playTop(index: Int, shuffled: Boolean = false) {
        val songs = _page.value?.topSongs.orEmpty().ifEmpty { return }
        val queue = if (shuffled) songs.shuffled() else songs
        playback.play(if (shuffled) queue.first() else songs[index.coerceIn(0, songs.lastIndex)], queue)
    }
}

/**
 * ArtistView.swift: the photo as a wide hero (max(260, 56% of the height)), the name and its
 * buttons lifted 80 over its faded foot (they move into the toolbar once scrolled under it), the
 * saved songs, top songs, then shelves of albums, singles, playlists and similar artists, and About.
 */
@Composable
fun ArtistScreen(onBack: () -> Unit, onOpen: (String) -> Unit, vm: ArtistViewModel = hiltViewModel()) {
    val page by vm.page.collectAsStateWithLifecycle()
    val loading by vm.loading.collectAsStateWithLifecycle()
    val settings by vm.settingsState.collectAsStateWithLifecycle()
    val library by vm.libraryState.collectAsStateWithLifecycle()
    val followed = vm.isFollowed(settings.followedArtists)
    val palette = rememberPalette(page?.photoUrl)
    val bg = palette?.background ?: Cisum.colors.bg
    val ink = PageInk(bg, palette)

    BoxWithConstraints {
        val heroHeight = maxOf(260.dp, maxHeight * 0.56f)
        PaletteScrollView(
            palette, heroHeight, onBack, scrolledPast = heroHeight - 180.dp,
            actions = {
                ToolbarButton(if (followed) CisumIcons.Check else CisumIcons.Plus, if (followed) "Following" else "Follow") { vm.toggleFollow() }
                ToolbarButton(CisumIcons.Shuffle, "Shuffle") { vm.playTop(0, shuffled = true) }
                ToolbarButton(CisumIcons.Play, "Play") { vm.playTop(0) }
            },
            hero = {
                Box(Modifier.fillMaxSize()) {
                    ArtworkImage(page?.photoUrl?.replace(Regex("=w\\d+-h\\d+"), "=w1200-h1200"), Modifier.fillMaxSize())
                    DetailHeroBlends(bg, washesTop = palette != null)
                }
            },
        ) {
            // `.padding(.top, -80)`: over the hero's faded foot, the rest of the page moving up with it.
            Column(
                Modifier.layout { m, c ->
                    val p = m.measure(c); val lift = 80.dp.roundToPx()
                    layout(p.width, p.height - lift) { p.place(0, -lift) }
                }.padding(start = 24.dp, end = 24.dp, bottom = 20.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Text(page?.name ?: vm.name, style = IOSFont.largeTitle, fontWeight = FontWeight.Bold, color = ink.primary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    DetailActionButton(if (followed) CisumIcons.Check else CisumIcons.Plus, if (followed) "Following" else "Follow", bg) { vm.toggleFollow() }
                    Spacer(Modifier.weight(1f))
                    DetailActionButton(CisumIcons.Shuffle, null, bg) { vm.playTop(0, shuffled = true) }
                    DetailActionButton(CisumIcons.Play, "Play", bg) { vm.playTop(0) }
                }
            }
            library.artists.firstOrNull { it.name.equals(page?.name ?: vm.name, ignoreCase = true) }?.let { a -> SavedSongsRow(a, ink) { onOpen(LibraryRoutes.artist(a.id)) } }
            Crossfade(page, animationSpec = IOSMotion.easeOut(0.35), label = "sections") { p ->
                when {
                    p != null -> Sections(p, vm, onOpen, ink)
                    loading -> Skeleton(ink)
                    else -> Text("Couldn't load this artist.", style = IOSFont.subheadline, color = ink.secondary, modifier = Modifier.padding(24.dp))
                }
            }
        }
    }
}

/** ArtistSavedSongsRow: into the Library's page for them. */
@Composable
private fun SavedSongsRow(artist: LibraryArtist, ink: PageInk, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().mediaPress(onClick = onClick).padding(horizontal = 24.dp, vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(CisumIcons.StarFill, null, tint = ink.accent, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(12.dp))
        Text("Saved Songs", style = IOSFont.headline, color = ink.primary, modifier = Modifier.weight(1f))
        Text("${artist.songs.size}", style = IOSFont.body, color = ink.secondary)
        Spacer(Modifier.width(12.dp))
        Icon(CisumIcons.ChevronRight, null, tint = ink.secondary, modifier = Modifier.size(14.dp))
    }
}

@Composable
private fun Sections(p: CatalogArtist, vm: ArtistViewModel, onOpen: (String) -> Unit, ink: PageInk) {
    Column {
        if (p.topSongs.isNotEmpty()) Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            SectionHeader("Top Songs", ink, Modifier.padding(bottom = 16.dp))
            p.topSongs.take(5).forEachIndexed { i, t ->
                TrackMenuRow(t, primary = ink.primary, secondary = ink.secondary) { vm.playTop(i) }
                HorizontalDivider(Modifier.padding(horizontal = 16.dp), 0.5.dp, ink.primary.copy(alpha = 0.1f))
            }
        }
        listOf("Albums" to p.albums, "Singles & EPs" to p.singles).forEach { (title, albums) ->
            Shelf(title, albums, ink) { a ->
                AlbumCard(a.title, a.year, a.artworkUrl, vm::play) {
                    CatalogPages.albumTracks(a.json).map { t -> t.copy(artist = t.artist.ifEmpty { a.artist ?: p.name }, artworkUrl = t.artworkUrl ?: a.artworkUrl, album = t.album ?: a.title) }
                }
            }
        }
        Shelf("Playlists", p.playlists, ink) { PlaylistCard(it.title, it.artworkUrl, it.browseId, vm) { CatalogPages.playlistTracks(it.browseId) } }
        Shelf("Fans Also Like", p.similar, ink) { a ->
            Box(Modifier.padding(horizontal = 12.dp)) {
                MediaTile(a.photoUrl, a.name, a.audience, round = true, primary = ink.primary, secondary = ink.secondary) { onOpen(CatalogRoutes.artist(a.name, a.browseId)) }
            }
        }
        p.about?.takeIf { it.isNotBlank() }?.let { About(it, ink) }
    }
}

/** ArtistSectionHeader: "Title ›", title-size bold. */
@Composable
private fun SectionHeader(title: String, ink: PageInk, modifier: Modifier = Modifier) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(title, style = IOSFont.title, fontWeight = FontWeight.Bold, color = ink.primary)
        Icon(CisumIcons.ChevronRight, null, tint = ink.primary, modifier = Modifier.size(19.dp))
    }
}

/** ArtistShelf: a heading over cards scrolling edge to edge, each with its own side padding. */
@Composable
private fun <T> Shelf(title: String, items: List<T>, ink: PageInk, card: @Composable (T) -> Unit) {
    if (items.isEmpty()) return
    Column(Modifier.padding(top = 16.dp, bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SectionHeader(title, ink, Modifier.padding(horizontal = 16.dp).padding(bottom = 16.dp))
        LazyRow(flingBehavior = IOSFling) { items(items) { card(it) } }
    }
}

/** ArtistAbout: four lines until More is tapped. */
@Composable
private fun About(text: String, ink: PageInk) {
    var expanded by remember { mutableStateOf(false) }
    Column(Modifier.padding(16.dp).animateContentSize(IOSMotion.spring(0.5, 0.85)), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SectionHeader("About", ink)
        Text(text, style = IOSFont.body, color = ink.secondary, maxLines = if (expanded) Int.MAX_VALUE else 4, overflow = TextOverflow.Ellipsis)
        Text(if (expanded) "Less" else "More", style = IOSFont.body, fontWeight = FontWeight.SemiBold, color = ink.primary, modifier = Modifier.mediaPress { expanded = !expanded })
    }
}

/** ArtistPageSkeleton: a songs list and a shelf of covers, empty. */
@Composable
private fun Skeleton(ink: PageInk) {
    val s = layoutScale()
    Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
        Column(Modifier.padding(16.dp)) {
            SectionHeader("Top Songs", ink, Modifier.padding(bottom = 24.dp))
            TrackListSkeleton(5)
        }
        Column {
            SectionHeader("Albums", ink, Modifier.padding(horizontal = 16.dp).padding(bottom = 24.dp))
            Row(Modifier.padding(horizontal = 24.dp).shimmering(), horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                repeat(2) { SkeletonBox(Modifier.size((175 * s).dp), cornerRadius = 0.dp) }
            }
        }
    }
}
