package aaravgupta.cisum.ui.screens.library

import aaravgupta.cisum.ui.components.GlassSurface
import aaravgupta.cisum.ui.components.GlassOn
import aaravgupta.cisum.ui.components.rowClickable
import aaravgupta.cisum.ui.components.IOSFling
import aaravgupta.cisum.data.repository.LibraryPlaylist
import aaravgupta.cisum.data.repository.LibrarySong
import aaravgupta.cisum.ui.components.ArtworkImage
import aaravgupta.cisum.ui.components.CisumAlert
import aaravgupta.cisum.ui.components.CisumButton
import aaravgupta.cisum.ui.components.CisumMenu
import aaravgupta.cisum.ui.components.CisumMenuItem
import aaravgupta.cisum.ui.components.ContentUnavailable
import aaravgupta.cisum.ui.components.DetailPlayShuffleRow
import aaravgupta.cisum.ui.components.InlineNavigationBar
import aaravgupta.cisum.ui.components.LocalGlassBackdrop
import aaravgupta.cisum.ui.components.MediaSectionHeader
import aaravgupta.cisum.ui.components.MediaTile
import aaravgupta.cisum.ui.components.NameAlert
import aaravgupta.cisum.ui.components.NavigationBarView
import aaravgupta.cisum.ui.components.PageInk
import aaravgupta.cisum.ui.components.PaletteScrollView
import aaravgupta.cisum.ui.components.PlayShufflePill
import aaravgupta.cisum.ui.components.SortButton
import aaravgupta.cisum.ui.components.SwipeToDelete
import aaravgupta.cisum.ui.components.TrackListItem
import aaravgupta.cisum.ui.components.TrackMenuRow
import aaravgupta.cisum.ui.components.formatDuration
import aaravgupta.cisum.ui.components.layoutScale
import aaravgupta.cisum.ui.components.mediaPress
import aaravgupta.cisum.ui.components.rememberPalette
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.CisumIcons
import aaravgupta.cisum.ui.theme.IOSFont
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.kyant.backdrop.backdrops.layerBackdrop
import com.kyant.backdrop.backdrops.rememberLayerBackdrop
import kotlinx.coroutines.launch

/** Routes the Library's pages use (AppRoute's library cases). */
object LibraryRoutes {
    const val PLAYLISTS = "library/playlists"
    const val SONGS = "library/songs"
    const val ALBUMS = "library/albums"
    const val ARTISTS = "library/artists"
    fun album(id: String) = "library/album/${android.net.Uri.encode(id)}"
    fun artist(id: String) = "library/artist/${android.net.Uri.encode(id)}"
    fun playlist(id: String) = "library/playlist/${android.net.Uri.encode(id)}"
}

/** PlaylistSource.libraryName, in the order of its cases. */
private val sourceNames = linkedMapOf(
    "youtube" to "YouTube", "youtube_music" to "YouTube Music", "spotify" to "Spotify", "apple_music" to "Apple Music",
    "tidal" to "TIDAL", "qobuz" to "Qobuz", "local" to "Created", "shared" to "Shared", "unknown" to "Other",
)
fun libraryName(source: String) = sourceNames[source] ?: "Other"

/**
 * LibraryView.swift: category rows for the kinds the library has, then Recently Added; with
 * nothing in it, the empty state. New / Import Playlist sit in the profile menu, as on iOS.
 */
@Composable
fun LibraryScreen(onProfile: (aaravgupta.cisum.ui.components.ProfileMenuAction) -> Unit, onOpen: (String) -> Unit, vm: LibraryViewModel = hiltViewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    val settings by vm.settingsState.collectAsStateWithLifecycle()
    var naming by remember { mutableStateOf(false) }
    var importing by remember { mutableStateOf(false) }
    val recentlyAdded = state.userPlaylists.sortedByDescending { it.importedAt }.take(12)
    val artists = settings.followedArtists.size

    NavigationBarView(
        title = "Library", onProfile = onProfile,
        customActions = listOf("New Playlist" to { naming = true }, "Import Playlist" to { importing = true }),
    ) {
        if (state.userPlaylists.isEmpty() && state.saved == null && artists == 0) {
            item { EmptyLibrary(vm, onNew = { naming = true }, onImport = { importing = true }, onOpen = onOpen) }
        } else {
            item {
                Column(Modifier.padding(horizontal = 16.dp)) {
                    if (state.userPlaylists.isNotEmpty()) CategoryRow("Playlists", CisumIcons.NoteList, state.userPlaylists.size) { onOpen(LibraryRoutes.PLAYLISTS) }
                    if (state.songs.isNotEmpty()) CategoryRow("Songs", CisumIcons.Note, state.songs.size) { onOpen(LibraryRoutes.SONGS) }
                    if (state.albums.isNotEmpty()) CategoryRow("Albums", CisumIcons.Stack, state.albums.size) { onOpen(LibraryRoutes.ALBUMS) }
                    if (artists > 0) CategoryRow("Artists", CisumIcons.Mic, artists) { onOpen(LibraryRoutes.ARTISTS) }
                    state.saved?.let { CategoryRow("Saved", CisumIcons.Star, it.itemCount) { onOpen(LibraryRoutes.playlist(it.id)) } }
                }
            }
            if (recentlyAdded.isNotEmpty()) {
                item { MediaSectionHeader("Recently Added", Modifier.padding(start = 16.dp, top = 28.dp, bottom = 12.dp)) }
                tileGrid(recentlyAdded, key = { it.id }) { p ->
                    MediaTile(p.artworkUrl, p.title, libraryName(p.source), onDelete = { vm.delete(p.id) }) { onOpen(LibraryRoutes.playlist(p.id)) }
                }
            }
        }
    }
    if (importing) ImportSheet(onDismiss = { importing = false })
    if (naming) NameAlert("New Playlist", "Create", onDismiss = { naming = false }) { name -> naming = false; vm.create(name) { onOpen(LibraryRoutes.playlist(it)) } }
    LibraryErrorAlert(vm)
}

@Composable
private fun LibraryErrorAlert(vm: LibraryViewModel) {
    val error by vm.error.collectAsStateWithLifecycle()
    error?.let { CisumAlert("Library Action Failed", { vm.error.value = null }, message = it, cancel = null) }
}

@Composable
private fun CategoryRow(title: String, icon: ImageVector, count: Int, onClick: () -> Unit) {
    val c = Cisum.colors
    Column(Modifier.mediaPress(onClick = onClick)) {
        Row(Modifier.fillMaxWidth().height(52.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.width(28.dp), contentAlignment = Alignment.Center) { Icon(icon, null, tint = c.textLink, modifier = Modifier.size(24.dp)) }
            Spacer(Modifier.width(14.dp))
            Text(title, style = IOSFont.title3, color = c.textPrimary, modifier = Modifier.weight(1f))
            Text("$count", style = IOSFont.body, color = c.systemSecondary)
            Spacer(Modifier.width(14.dp))
            Icon(CisumIcons.ChevronRight, null, tint = c.systemSecondary, modifier = Modifier.size(14.dp))
        }
        Box(Modifier.padding(start = 42.dp).fillMaxWidth().height(0.5.dp).background(c.separatorLine))
    }
}

/** `LazyVGrid(.adaptive(minimum: 160), spacing: 26)` on a phone: two columns, each tile centred in its own. */
private fun <T> LazyListScope.tileGrid(items: List<T>, key: (T) -> Any, tile: @Composable (T) -> Unit) {
    items.chunked(2).forEach { row ->
        item(key = key(row.first())) {
            Row(Modifier.padding(horizontal = 16.dp).padding(bottom = 30.dp), horizontalArrangement = Arrangement.spacedBy(26.dp)) {
                row.forEach { Box(Modifier.weight(1f), contentAlignment = Alignment.TopCenter) { tile(it) } }
                if (row.size == 1) Spacer(Modifier.weight(1f))
            }
        }
    }
}

/** LibraryArtwork: raised surface, the image filled in, a symbol while there is none. */
@Composable
private fun LibraryArtwork(url: String?, size: Dp = 52.dp, cornerRadius: Dp = 8.dp, symbol: ImageVector = CisumIcons.Note) {
    val c = Cisum.colors
    val shape = RoundedCornerShape(cornerRadius)
    Box(Modifier.size(size).background(c.surfaceRaised, shape), contentAlignment = Alignment.Center) {
        if (url == null) Icon(symbol, null, tint = c.systemSecondary, modifier = Modifier.size(24.dp))
        else ArtworkImage(url, Modifier.fillMaxSize(), shape)
    }
}

/** Spotify Liked Songs, offered while Spotify is connected and they are not imported yet. */
@Composable
private fun canImportLiked(vm: LibraryViewModel): Boolean {
    val account by vm.spotifyAccount.collectAsStateWithLifecycle()
    val state by vm.state.collectAsStateWithLifecycle()
    return account != null && state.playlists.none { it.sourceID == LIKED_SONGS_ID }
}

@Composable
private fun EmptyLibrary(vm: LibraryViewModel, onNew: () -> Unit, onImport: () -> Unit, onOpen: (String) -> Unit) {
    val c = Cisum.colors
    val syncing by vm.syncingLiked.collectAsStateWithLifecycle()
    Column(
        Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 60.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Icon(CisumIcons.MusicHouse, null, tint = c.systemSecondary, modifier = Modifier.size(52.dp))
        Text("Your Library is empty", style = IOSFont.title3, fontWeight = FontWeight.Bold, color = c.textPrimary)
        Text(
            "Import playlists from Spotify, YouTube or Apple Music, or make your own. Their songs, albums and artists show up here.",
            style = IOSFont.subheadline, color = c.systemSecondary, textAlign = TextAlign.Center,
        )
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            CisumButton("Import Playlist", onImport)
            CisumButton("New Playlist", onNew, prominent = false)
        }
        if (canImportLiked(vm)) Text(
            if (syncing) "Importing Liked Songs…" else "Import Spotify Liked Songs", style = IOSFont.subheadline, color = c.textLink,
            modifier = Modifier.rowClickable(enabled = !syncing) { vm.openLikedSongs { onOpen(LibraryRoutes.playlist(it)) } },
        )
    }
}

// MARK: - Pages

/** `.libraryPage(title:)`: a plain list on the app background under an inline title. */
@Composable
private fun LibraryPage(
    title: String,
    onBack: () -> Unit,
    /** A `.searchable` field: above the rows, scrolled out of sight until the list is pulled down. */
    search: (@Composable () -> Unit)? = null,
    trailing: @Composable RowScope.() -> Unit = {},
    content: LazyListScope.() -> Unit,
) {
    val c = Cisum.colors
    val page = rememberLayerBackdrop()
    val list = rememberLazyListState(initialFirstVisibleItemIndex = if (search != null) 1 else 0)
    Box(Modifier.fillMaxSize().background(c.surfaceBackground)) {
        LazyColumn(flingBehavior = IOSFling, 
            modifier = Modifier.fillMaxSize().layerBackdrop(page).background(c.surfaceBackground).statusBarsPadding().padding(top = 54.dp),
            state = list, contentPadding = PaddingValues(bottom = 140.dp),
        ) {
            if (search != null) item("search") { search() }
            content()
        }
        CompositionLocalProvider(LocalGlassBackdrop provides page) { InlineNavigationBar(title, onBack, trailing) }
    }
}

/** LibrarySongList: header, the Play / Shuffle pill, then the song rows. */
private fun LazyListScope.songList(songs: List<LibrarySong>, showsArtwork: Boolean, vm: LibraryViewModel) {
    item("pill") {
        Box(Modifier.padding(start = 16.dp, top = 16.dp, bottom = 14.dp)) {
            PlayShufflePill(enabled = songs.isNotEmpty(), onPlay = { vm.play(songs, 0) }, onShuffle = { vm.play(songs, 0, shuffled = true) })
        }
    }
    itemsIndexed(songs, key = { _, s -> "song:${s.id}" }) { i, s ->
        val subtitle = listOfNotNull(if (showsArtwork) s.artist else null, s.album).filter { it.isNotEmpty() }.joinToString(" • ")
        Box(Modifier.padding(horizontal = 8.dp)) {
            val t = s.track
            if (t != null) TrackMenuRow(t.copy(title = s.title, artworkUrl = s.artworkUrl ?: t.artworkUrl), subtitle = subtitle, duration = duration(s)) { vm.play(songs, i) }
            else TrackListItem(s.title, subtitle, s.artworkUrl, Modifier.rowClickable { vm.play(songs, i) }, duration(s), s.isExplicit)
        }
    }
}

private fun duration(s: LibrarySong) = if (s.durationMs > 0) formatDuration(s.durationMs) else ""

/** LibrarySongsView: every song, searchable, sorted by title, artist or date added. */
@Composable
fun LibrarySongsPage(onBack: () -> Unit, vm: LibraryViewModel = hiltViewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    var query by remember { mutableStateOf("") }
    var sort by remember { mutableStateOf("Title") }
    val needle = query.trim()
    val filtered = if (needle.isEmpty()) state.songs else state.songs.filter {
        it.title.contains(needle, true) || it.artist.contains(needle, true) || it.album?.contains(needle, true) == true
    }
    val shown = when (sort) {
        "Artist" -> filtered.sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.artist })
        "Recently Added" -> filtered.sortedByDescending { it.addedAt }
        else -> filtered
    }
    LibraryPage(
        "Songs", onBack,
        search = { SearchField(query, "Search your songs") { query = it } },
        trailing = { SortButton(listOf("Title", "Artist", "Recently Added"), sort) { sort = it } },
    ) { songList(shown, showsArtwork = true, vm = vm) }
}

/** `.searchable`'s field in the navigation bar's drawer: a 44 pt capsule. */
@Composable
private fun SearchField(text: String, prompt: String, onChange: (String) -> Unit) {
    val c = Cisum.colors
    GlassOn(c.surfaceBackground) { GlassSurface(Modifier.padding(start = 16.dp, end = 16.dp, top = 1.dp, bottom = 15.dp), CircleShape) { Row(
        Modifier.fillMaxWidth().height(44.dp).padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(CisumIcons.Search, null, tint = c.systemSecondary, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(8.dp))
        Box(Modifier.weight(1f)) {
            if (text.isEmpty()) Text(prompt, style = IOSFont.body, color = c.systemSecondary)
            BasicTextField(text, onChange, singleLine = true, textStyle = IOSFont.body.copy(color = c.textPrimary), cursorBrush = SolidColor(c.textLink), modifier = Modifier.fillMaxWidth())
        }
        if (text.isNotEmpty()) Icon(CisumIcons.CloseCircle, "Clear", tint = c.systemSecondary, modifier = Modifier.size(18.dp).clickable { onChange("") })
    } } }
}

/** LibraryAlbumsView: a grid of the albums the saved songs come from. */
@Composable
fun LibraryAlbumsPage(onBack: () -> Unit, onOpen: (String) -> Unit, vm: LibraryViewModel = hiltViewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    LibraryPage("Albums", onBack) {
        tileGrid(state.albums, key = { it.id }) { a -> MediaTile(a.artworkUrl, a.title, a.artist) { onOpen(LibraryRoutes.album(a.id)) } }
    }
}

/** LibraryAlbumView: 220pt cover, title, artist, then the album's saved songs. */
@Composable
fun LibraryAlbumPage(id: String, onBack: () -> Unit, vm: LibraryViewModel = hiltViewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    val album = state.albums.firstOrNull { it.id == id } ?: return LibraryPage("", onBack) {}
    val c = Cisum.colors
    LibraryPage("", onBack) {
        item {
            Column(Modifier.fillMaxWidth().padding(vertical = 11.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Box(Modifier.padding(bottom = 8.dp).shadow(12.dp, RoundedCornerShape(12.dp), ambientColor = Color.Black.copy(alpha = 0.4f), spotColor = Color.Black.copy(alpha = 0.4f))) {
                    LibraryArtwork(album.artworkUrl, 220.dp, 12.dp, CisumIcons.Stack)
                }
                Text(album.title, style = IOSFont.title2, fontWeight = FontWeight.Bold, color = c.textPrimary, textAlign = TextAlign.Center, modifier = Modifier.padding(horizontal = 16.dp))
                Text(album.artist, style = IOSFont.title3, color = c.textLink)
            }
        }
        songList(album.songs, showsArtwork = false, vm = vm)
    }
}

/** LibraryArtistsView: the artists the user follows, each opening their whole page. */
@Composable
fun LibraryArtistsPage(onBack: () -> Unit, onOpen: (String) -> Unit, vm: LibraryViewModel = hiltViewModel()) {
    val settings by vm.settingsState.collectAsStateWithLifecycle()
    val artists = settings.followedArtists.sortedBy { it.name.lowercase() }
    LibraryPage("Artists", onBack) {
        if (artists.isEmpty()) item {
            ContentUnavailable("No artists yet", CisumIcons.Mic, "Follow an artist from their page and they'll be here.", Modifier.fillMaxWidth().padding(top = 80.dp))
        }
        tileGrid(artists, key = { it.browseId ?: it.name }) { a ->
            MediaTile(a.photoUrl, a.name, "Artist", round = true) { onOpen(aaravgupta.cisum.ui.screens.album.CatalogRoutes.artist(a.name, a.browseId)) }
        }
    }
}

/** LibraryArtistView: the songs saved by one artist, their albums on a shelf over them. */
@Composable
fun LibraryArtistPage(id: String, onBack: () -> Unit, onOpen: (String) -> Unit, vm: LibraryViewModel = hiltViewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    val artist = state.artists.firstOrNull { it.id == id } ?: return LibraryPage("", onBack) {}
    LibraryPage(artist.name, onBack) {
        if (artist.albums.isNotEmpty()) item {
            Column(Modifier.padding(vertical = 11.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                MediaSectionHeader("Albums", Modifier.padding(horizontal = 16.dp))
                LazyRow(flingBehavior = IOSFling, horizontalArrangement = Arrangement.spacedBy(26.dp), contentPadding = PaddingValues(horizontal = 16.dp)) {
                    items(artist.albums) { a -> MediaTile(a.artworkUrl, a.title) { onOpen(LibraryRoutes.album(a.id)) } }
                }
                MediaSectionHeader("Songs", Modifier.padding(start = 16.dp, top = 16.dp))
            }
        }
        songList(artist.songs, showsArtwork = true, vm = vm)
    }
}

/** LibraryPlaylistsView: every playlist but Saved, by source, by date or title. */
@Composable
fun LibraryPlaylistsPage(onBack: () -> Unit, onOpen: (String) -> Unit, vm: LibraryViewModel = hiltViewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    val syncing by vm.syncingLiked.collectAsStateWithLifecycle()
    var source by remember { mutableStateOf<String?>(null) }
    var sort by remember { mutableStateOf("Recently Added") }
    val sources = sourceNames.keys.filter { k -> state.userPlaylists.any { it.source == k } }
    val filtered = state.userPlaylists.filter { source == null || it.source == source }
    val shown = if (sort == "Title") filtered.sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.title }) else filtered.sortedByDescending { it.importedAt }
    val liked = canImportLiked(vm) && (source == null || source == "spotify")
    LibraryPage("Playlists", onBack, trailing = { SortButton(listOf("Recently Added", "Title"), sort) { sort = it } }) {
        if (sources.size > 1) item("sources") {
            Row(Modifier.horizontalScroll(rememberScrollState(), flingBehavior = IOSFling).padding(horizontal = 16.dp, vertical = 11.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                SourceChip("All", source == null) { source = null }
                sources.forEach { s -> SourceChip(libraryName(s), source == s) { source = s } }
            }
        }
        if (liked) item("liked") {
            PlaylistRow(null, CisumIcons.HeartFill, "Liked Songs", if (syncing) "Importing from Spotify…" else "Import from Spotify", enabled = !syncing) {
                vm.openLikedSongs { onOpen(LibraryRoutes.playlist(it)) }
            }
        }
        items(shown, key = { it.id }) { p ->
            var menu by remember { mutableStateOf(false) }
            SwipeToDelete({ vm.delete(p.id) }, Modifier.animateItem()) {
                PlaylistRow(p.artworkUrl, CisumIcons.NoteList, p.title, "${libraryName(p.source)} · ${if (p.itemCount == 1) "1 song" else "${p.itemCount} songs"}", onLongClick = { menu = true }) {
                    onOpen(LibraryRoutes.playlist(p.id))
                }
                CisumMenu(menu, { menu = false }) {
                    if (p.source == "spotify" && p.sourceID != null) CisumMenuItem("Import Again", CisumIcons.Refresh) { menu = false; vm.reimport(p) }
                    CisumMenuItem("Delete", CisumIcons.Trash, destructive = true) { menu = false; vm.delete(p.id) }
                }
            }
        }
    }
    LibraryErrorAlert(vm)
}

@Composable
private fun SourceChip(title: String, selected: Boolean, onClick: () -> Unit) {
    val c = Cisum.colors
    Text(
        title, style = IOSFont.subheadline, fontWeight = FontWeight.Medium, color = if (selected) c.surfaceBackground else c.textPrimary,
        modifier = Modifier.clip(CircleShape).background(if (selected) c.textPrimary else c.surfaceRaised).clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 7.dp),
    )
}

/** LibraryListRow: 52 pt artwork, the title over its subtitle. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun PlaylistRow(url: String?, symbol: ImageVector, title: String, subtitle: String, enabled: Boolean = true, onLongClick: (() -> Unit)? = null, onClick: () -> Unit) {
    val c = Cisum.colors
    Row(
        Modifier.fillMaxWidth().rowClickable(enabled = enabled, onLongClick = onLongClick, onClick = onClick).padding(horizontal = 16.dp, vertical = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        LibraryArtwork(url, symbol = symbol)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = IOSFont.body, color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(subtitle, style = IOSFont.subheadline, color = c.systemSecondary, maxLines = 1)
        }
    }
}

/**
 * PlaylistTrackListView as a detail page: the cover as the hero over the artwork's colours, the song
 * count and "…" menu, Play / Shuffle, then the songs. A playlist with no artwork of its own takes
 * its colours from its first song.
 * ponytail: no Mix, Smart Reorder, Merge Saved or past versions; Swift's Android store has none of them yet.
 */
@Composable
fun PlaylistPage(id: String, onBack: () -> Unit, vm: LibraryViewModel = hiltViewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    val playlist: LibraryPlaylist = state.playlists.firstOrNull { it.id == id } ?: return LibraryPage("", onBack) {}
    var songs by remember { mutableStateOf<List<LibrarySong>?>(null) }
    val scope = rememberCoroutineScope()
    val context = androidx.compose.ui.platform.LocalContext.current
    LaunchedEffect(id, playlist.itemCount) { songs = vm.items(id) }
    var renaming by remember { mutableStateOf(false) }
    val palette = rememberPalette(playlist.artworkUrl ?: songs?.firstOrNull()?.artworkUrl)
    val bg = palette?.background ?: Cisum.colors.bg
    val inks = PageInk(bg, palette)
    val ink = inks.primary
    val secondary = inks.secondary

    BoxWithConstraints {
        PaletteScrollView(palette, heroHeight = maxWidth, onBack = onBack, hero = {
            aaravgupta.cisum.ui.screens.playlists.PlaylistCover(true, playlist.title, java.util.Date(((playlist.importedAt + 978_307_200) * 1000).toLong()), playlist.artworkUrl, bg, showAllImages = false, inks = inks)
        }) {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                val list = songs ?: return@Column
                if (list.isEmpty()) Text("No tracks found", style = IOSFont.body, color = secondary, modifier = Modifier.padding(16.dp))
                else {
                    Column(Modifier.padding(horizontal = 16.dp).padding(bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Row(Modifier.height(44.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text("${list.size} ${if (list.size == 1) "song" else "songs"}", style = IOSFont.subheadline, fontWeight = FontWeight.Medium, color = secondary)
                            Spacer(Modifier.weight(1f))
                            PlaylistMenu(
                                secondary,
                                onShare = { scope.launch { aaravgupta.cisum.ui.components.shareCisumLink(context, "link.library", "id" to id) } },
                                editable = playlist.source == "local" && playlist.id != aaravgupta.cisum.data.repository.LibraryState.SAVED_ID,
                                onRename = { renaming = true },
                            ) { vm.delete(id); onBack() }
                        }
                        DetailPlayShuffleRow(bg, play = { vm.play(list, 0) }, shuffle = { vm.play(list, 0, shuffled = true) })
                    }
                    list.forEachIndexed { i, s ->
                        val t = s.track
                        if (t != null) TrackMenuRow(
                            t.copy(title = s.title, artworkUrl = s.artworkUrl ?: t.artworkUrl), vm, subtitle = s.artist, primary = ink, secondary = secondary, duration = duration(s),
                            onRemove = if (playlist.source == "local" && playlist.id != aaravgupta.cisum.data.repository.LibraryState.SAVED_ID) ({ vm.remove(s, id) { scope.launch { songs = vm.items(id) } } }) else null,
                        ) { vm.play(list, i) }
                        else TrackListItem(s.title, s.artist, s.artworkUrl, duration = duration(s), isExplicit = s.isExplicit, primary = ink, secondary = secondary)
                        HorizontalDivider(Modifier.padding(horizontal = 16.dp), 0.5.dp, ink.copy(alpha = 0.1f))
                    }
                }
            }
        }
    }
    if (renaming) NameAlert("Rename Playlist", "Save", playlist.title, { renaming = false }) { renaming = false; vm.rename(id, it) }
}

/** `moreMenu`: Share, then Rename and Delete Playlist for playlists made here. */
@Composable
private fun PlaylistMenu(tint: Color, onShare: () -> Unit, editable: Boolean, onRename: () -> Unit, onDelete: () -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box(Modifier.size(44.dp).clip(CircleShape).clickable { open = true }, contentAlignment = Alignment.Center) {
        Icon(CisumIcons.Ellipsis, "More", tint = tint, modifier = Modifier.size(20.dp))
        CisumMenu(open, { open = false }) {
            CisumMenuItem("Share", CisumIcons.Share) { open = false; onShare() }
            if (editable) {
                CisumMenuItem("Rename", CisumIcons.Pencil) { open = false; onRename() }
                CisumMenuItem("Delete Playlist", CisumIcons.Trash, destructive = true) { open = false; onDelete() }
            }
        }
    }
}
