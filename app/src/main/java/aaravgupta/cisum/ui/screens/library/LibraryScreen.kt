package aaravgupta.cisum.ui.screens.library

import aaravgupta.cisum.data.repository.LibraryAlbum
import aaravgupta.cisum.data.repository.LibraryPlaylist
import aaravgupta.cisum.data.repository.LibrarySong
import aaravgupta.cisum.ui.components.ArtworkImage
import aaravgupta.cisum.ui.components.NavigationBarView
import aaravgupta.cisum.ui.components.TrackListItem
import aaravgupta.cisum.ui.components.formatDuration
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBackIos
import androidx.compose.material.icons.automirrored.filled.QueueMusic
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.LibraryMusic
import androidx.compose.material.icons.filled.MusicNote
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Shuffle
import androidx.compose.material.icons.outlined.StarOutline
import androidx.compose.material.icons.outlined.ViewAgenda
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.launch

/** Routes the Library's pages use (AppRoute's library cases). */
object LibraryRoutes {
    const val PLAYLISTS = "library/playlists"
    const val SONGS = "library/songs"
    const val ALBUMS = "library/albums"
    fun album(id: String) = "library/album/${android.net.Uri.encode(id)}"
    fun playlist(id: String) = "library/playlist/${android.net.Uri.encode(id)}"
}

/** PlaylistSource.libraryName. */
fun libraryName(source: String) = when (source) {
    "youtube" -> "YouTube"; "youtube_music" -> "YouTube Music"; "spotify" -> "Spotify"
    "apple_music" -> "Apple Music"; "tidal" -> "TIDAL"; "qobuz" -> "Qobuz"
    "local" -> "Created"; "shared" -> "Shared"; else -> "Other"
}

/**
 * LibraryView.swift: category rows for the kinds the library has, then Recently Added; with
 * nothing in it, the empty state. New / Import Playlist sit in the profile menu, as on iOS.
 * ponytail: no Artists row (iOS lists followed artists, not ported).
 */
@Composable
fun LibraryScreen(onProfile: (aaravgupta.cisum.ui.components.ProfileMenuAction) -> Unit, onOpen: (String) -> Unit, vm: LibraryViewModel = hiltViewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    var naming by remember { mutableStateOf(false) }
    var importing by remember { mutableStateOf(false) }
    val recentlyAdded = state.userPlaylists.sortedByDescending { it.importedAt }.take(12)

    NavigationBarView(
        title = "Library", onProfile = onProfile,
        customActions = listOf("New Playlist" to { naming = true }, "Import Playlist" to { importing = true }),
    ) {
        if (state.userPlaylists.isEmpty() && state.saved == null) {
            item { EmptyLibrary(onNew = { naming = true }, onImport = { importing = true }) }
        } else {
            item {
                Column(Modifier.padding(horizontal = 16.dp)) {
                    if (state.userPlaylists.isNotEmpty()) CategoryRow("Playlists", Icons.AutoMirrored.Filled.QueueMusic, state.userPlaylists.size) { onOpen(LibraryRoutes.PLAYLISTS) }
                    if (state.songs.isNotEmpty()) CategoryRow("Songs", Icons.Filled.MusicNote, state.songs.size) { onOpen(LibraryRoutes.SONGS) }
                    if (state.albums.isNotEmpty()) CategoryRow("Albums", Icons.Outlined.ViewAgenda, state.albums.size) { onOpen(LibraryRoutes.ALBUMS) }
                    state.saved?.let { CategoryRow("Saved", Icons.Outlined.StarOutline, it.itemCount) { onOpen(LibraryRoutes.playlist(it.id)) } }
                }
            }
            if (recentlyAdded.isNotEmpty()) {
                item { SectionHeader("Recently Added", Modifier.padding(start = 16.dp, top = 28.dp, bottom = 12.dp)) }
                tileGrid(recentlyAdded, key = { it.id }) { p ->
                    MediaTile(p.artworkUrl, p.title, libraryName(p.source), onDelete = { vm.delete(p.id) }) { onOpen(LibraryRoutes.playlist(p.id)) }
                }
            }
        }
    }
    if (importing) ImportSheet(onDismiss = { importing = false })
    if (naming) NewPlaylistAlert(onDismiss = { naming = false }) { name -> naming = false; vm.create(name) { onOpen(LibraryRoutes.playlist(it)) } }
}

@Composable
private fun CategoryRow(title: String, icon: ImageVector, count: Int, onClick: () -> Unit) {
    val c = Cisum.colors
    Column(Modifier.clickable(onClick = onClick)) {
        Row(Modifier.fillMaxWidth().padding(vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(icon, null, tint = c.textLink, modifier = Modifier.width(28.dp).size(24.dp))
            Spacer(Modifier.width(14.dp))
            Text(title, style = IOSFont.title3, color = c.primaryText, modifier = Modifier.weight(1f))
            Text("$count", style = IOSFont.body, color = c.secondaryText)
            Spacer(Modifier.width(14.dp))
            Icon(Icons.Filled.ChevronRight, null, tint = c.textTertiary, modifier = Modifier.size(18.dp))
        }
        Box(Modifier.padding(start = 42.dp).fillMaxWidth().height(0.5.dp).background(c.separatorLine))
    }
}

@Composable
private fun SectionHeader(text: String, modifier: Modifier = Modifier) =
    Text(text, style = IOSFont.title2, fontWeight = FontWeight.Bold, color = Cisum.colors.primaryText, modifier = modifier)

/** `LazyVGrid(.adaptive(minimum: 160), spacing: 26)` on a phone: two columns. */
private fun <T> LazyListScope.tileGrid(items: List<T>, key: (T) -> Any, tile: @Composable (T) -> Unit) {
    items.chunked(2).forEach { row ->
        item(key = key(row.first())) {
            Row(Modifier.padding(horizontal = 16.dp).padding(bottom = 30.dp), horizontalArrangement = Arrangement.spacedBy(26.dp)) {
                row.forEach { Box(Modifier.weight(1f)) { tile(it) } }
                if (row.size == 1) Spacer(Modifier.weight(1f))
            }
        }
    }
}

/** MediaTile: square artwork, title, secondary subtitle; long-press for Delete when given. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun MediaTile(url: String?, title: String, subtitle: String, onDelete: (() -> Unit)? = null, onClick: () -> Unit) {
    val c = Cisum.colors
    var menu by remember { mutableStateOf(false) }
    Column(Modifier.combinedClickable(onClick = onClick, onLongClick = onDelete?.let { { menu = true } })) {
        LibraryArtwork(url, Modifier.fillMaxWidth().aspectRatio(1f), cornerRadius = 10)
        Spacer(Modifier.height(8.dp))
        Text(title, style = IOSFont.subheadline, fontWeight = FontWeight.Medium, color = c.primaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(subtitle, style = IOSFont.subheadline, color = c.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (onDelete != null) DropdownMenu(menu, onDismissRequest = { menu = false }) {
            DropdownMenuItem(text = { Text("Delete", color = c.textDestructive) }, onClick = { menu = false; onDelete() })
        }
    }
}

/** LibraryArtwork: raised surface, the image filled in, a music note while there is none. */
@Composable
private fun LibraryArtwork(url: String?, modifier: Modifier, cornerRadius: Int = 8) {
    val c = Cisum.colors
    Box(modifier.background(c.surfaceRaised, RoundedCornerShape(cornerRadius.dp)), contentAlignment = Alignment.Center) {
        if (url == null) Icon(Icons.Filled.MusicNote, null, tint = c.secondaryText, modifier = Modifier.size(28.dp))
        else ArtworkImage(url, Modifier.fillMaxSize(), RoundedCornerShape(cornerRadius.dp))
    }
}

@Composable
private fun EmptyLibrary(onNew: () -> Unit, onImport: () -> Unit) {
    val c = Cisum.colors
    Column(
        Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 60.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Icon(Icons.Filled.LibraryMusic, null, tint = c.secondaryText, modifier = Modifier.size(44.dp))
        Text("Your Library is empty", style = IOSFont.title3, fontWeight = FontWeight.Bold, color = c.primaryText)
        Text(
            "Import playlists from Spotify, YouTube or Apple Music, or make your own. Their songs, albums and artists show up here.",
            style = IOSFont.subheadline, color = c.secondaryText, textAlign = TextAlign.Center,
        )
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Pill("Import Playlist", filled = true, onClick = onImport)
            Pill("New Playlist", filled = false, onClick = onNew)
        }
    }
}

@Composable
private fun Pill(text: String, filled: Boolean, onClick: () -> Unit) {
    val c = Cisum.colors
    Box(
        Modifier
            .background(if (filled) c.primaryText else c.primaryText.copy(alpha = 0.1f), RoundedCornerShape(50))
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 9.dp)
    ) {
        Text(text, style = IOSFont.subheadline, fontWeight = FontWeight.SemiBold, color = if (filled) c.bg else c.primaryText)
    }
}

@Composable
private fun NewPlaylistAlert(onDismiss: () -> Unit, onCreate: (String) -> Unit) {
    var name by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("New Playlist") },
        text = { TextField(name, { name = it }, placeholder = { Text("Name") }, singleLine = true) },
        confirmButton = { TextButton(onClick = { onCreate(name) }) { Text("Create") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}

// MARK: - Pages

/** `.libraryPage(title:)`: inline title with a back chevron over a plain list on the app background. */
@Composable
private fun LibraryPage(title: String, onBack: () -> Unit, trailing: @Composable () -> Unit = {}, content: LazyListScope.() -> Unit) {
    val c = Cisum.colors
    Column(Modifier.fillMaxSize().background(c.surfaceBackground).statusBarsPadding()) {
        Box(Modifier.fillMaxWidth().heightIn(min = 44.dp).padding(horizontal = 8.dp)) {
            Box(Modifier.align(Alignment.CenterStart).clickable(onClick = onBack).padding(8.dp)) {
                Icon(Icons.AutoMirrored.Filled.ArrowBackIos, "Back", tint = c.textLink, modifier = Modifier.size(18.dp))
            }
            Text(title, style = IOSFont.headline, color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.align(Alignment.Center).padding(horizontal = 48.dp))
            Box(Modifier.align(Alignment.CenterEnd)) { trailing() }
        }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 140.dp), content = content)
    }
}

/** LibrarySongList: header, the Play / Shuffle pill, then the song rows. */
private fun LazyListScope.songList(songs: List<LibrarySong>, showsArtwork: Boolean, vm: LibraryViewModel, onLongPress: ((LibrarySong) -> Unit)? = null) {
    item { PlayShufflePill(enabled = songs.isNotEmpty(), onPlay = { vm.play(songs, 0) }, onShuffle = { vm.play(songs, 0, shuffled = true) }) }
    itemsIndexed(songs, key = { _, s -> s.id }) { i, s ->
        TrackListItem(
            trackName = s.title,
            artistName = listOfNotNull(if (showsArtwork) s.artist else null, s.album).filter { it.isNotEmpty() }.joinToString(" • "),
            artworkUrl = s.artworkUrl,
            duration = formatDuration(s.durationMs),
            isExplicit = s.isExplicit,
            modifier = Modifier.padding(horizontal = 4.dp).clickable { vm.play(songs, i) },
            onMore = { onLongPress?.invoke(s) },
        )
    }
}

/** PlayShufflePill: one capsule split into Play and Shuffle halves. */
@Composable
private fun PlayShufflePill(enabled: Boolean, onPlay: () -> Unit, onShuffle: () -> Unit) {
    val c = Cisum.colors
    Row(
        Modifier.padding(horizontal = 16.dp, vertical = 8.dp).fillMaxWidth().height(48.dp)
            .background(c.fillSubtle, RoundedCornerShape(50)),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        listOf(Triple("Play", Icons.Filled.PlayArrow, onPlay), Triple("Shuffle", Icons.Filled.Shuffle, onShuffle)).forEachIndexed { i, (label, icon, action) ->
            if (i == 1) Box(Modifier.width(0.5.dp).height(24.dp).background(c.separatorLine))
            Row(
                Modifier.weight(1f).fillMaxSize().clickable(enabled = enabled, onClick = action),
                horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(icon, null, tint = c.textLink, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(6.dp))
                Text(label, style = IOSFont.body, fontWeight = FontWeight.SemiBold, color = c.textLink)
            }
        }
    }
}

/** LibrarySongsView: every song, searchable, sorted by title, artist or date added. */
@Composable
fun LibrarySongsPage(onBack: () -> Unit, vm: LibraryViewModel = hiltViewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    var query by remember { mutableStateOf("") }
    var sort by remember { mutableStateOf("Title") }
    var menu by remember { mutableStateOf(false) }
    val needle = query.trim()
    val filtered = if (needle.isEmpty()) state.songs else state.songs.filter {
        it.title.contains(needle, true) || it.artist.contains(needle, true) || it.album?.contains(needle, true) == true
    }
    val shown = when (sort) {
        "Artist" -> filtered.sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.artist })
        "Recently Added" -> filtered.sortedByDescending { it.addedAt }
        else -> filtered
    }
    LibraryPage("Songs", onBack, trailing = {
        Box {
            Text("Sort", style = IOSFont.body, color = Cisum.colors.textLink, modifier = Modifier.clickable { menu = true }.padding(8.dp))
            DropdownMenu(menu, onDismissRequest = { menu = false }) {
                listOf("Title", "Artist", "Recently Added").forEach { s ->
                    DropdownMenuItem(text = { Text(if (s == sort) "✓ $s" else s) }, onClick = { sort = s; menu = false })
                }
            }
        }
    }) {
        item { SearchField(query, "Search your songs") { query = it } }
        songList(shown, showsArtwork = true, vm = vm)
    }
}

@Composable
private fun SearchField(text: String, prompt: String, onChange: (String) -> Unit) {
    val c = Cisum.colors
    Row(
        Modifier.padding(horizontal = 16.dp, vertical = 6.dp).fillMaxWidth().height(36.dp)
            .background(c.fillSubtle, RoundedCornerShape(10.dp)).padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Filled.Search, null, tint = c.textSecondary, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(6.dp))
        Box(Modifier.weight(1f)) {
            if (text.isEmpty()) Text(prompt, style = IOSFont.body, color = c.textSecondary)
            BasicTextField(text, onChange, singleLine = true, textStyle = IOSFont.body.copy(color = c.textPrimary), cursorBrush = SolidColor(c.textLink), modifier = Modifier.fillMaxWidth())
        }
    }
}

/** LibraryAlbumsView: a grid of the albums the saved songs come from. */
@Composable
fun LibraryAlbumsPage(onBack: () -> Unit, onOpen: (String) -> Unit, vm: LibraryViewModel = hiltViewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    LibraryPage("Albums", onBack) {
        item { Spacer(Modifier.height(8.dp)) }
        tileGrid(state.albums, key = { it.id }) { a -> MediaTile(a.artworkUrl, a.title, a.artist) { onOpen(LibraryRoutes.album(a.id)) } }
    }
}

/** LibraryAlbumView: 220pt cover, title, artist, then the album's saved songs. */
@Composable
fun LibraryAlbumPage(id: String, onBack: () -> Unit, vm: LibraryViewModel = hiltViewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    val album: LibraryAlbum = state.albums.firstOrNull { it.id == id } ?: return LibraryPage("", onBack) {}
    val c = Cisum.colors
    LibraryPage("", onBack) {
        item {
            Column(Modifier.fillMaxWidth().padding(top = 8.dp, bottom = 8.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                LibraryArtwork(album.artworkUrl, Modifier.size(220.dp).padding(bottom = 8.dp), cornerRadius = 12)
                Text(album.title, style = IOSFont.title2, fontWeight = FontWeight.Bold, color = c.primaryText, textAlign = TextAlign.Center, modifier = Modifier.padding(horizontal = 16.dp))
                Text(album.artist, style = IOSFont.title3, color = c.textLink)
            }
        }
        songList(album.songs, showsArtwork = false, vm = vm)
    }
}

/** LibraryPlaylistsView: every playlist but Saved. */
@Composable
fun LibraryPlaylistsPage(onBack: () -> Unit, onOpen: (String) -> Unit, vm: LibraryViewModel = hiltViewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    val c = Cisum.colors
    LibraryPage("Playlists", onBack) {
        itemsIndexed(state.userPlaylists, key = { _, p -> p.id }) { _, p ->
            Row(
                Modifier.fillMaxWidth().clickable { onOpen(LibraryRoutes.playlist(p.id)) }.padding(horizontal = 16.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                LibraryArtwork(p.artworkUrl, Modifier.size(52.dp))
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(p.title, style = IOSFont.body, color = c.primaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text("${libraryName(p.source)} • ${p.itemCount} songs", style = IOSFont.subheadline, color = c.secondaryText, maxLines = 1)
                }
            }
        }
    }
}

/**
 * A saved playlist's songs, in order. ponytail: iOS's PlaylistDetail (cover, mix mode, reorder,
 * share) is phase 4; this is the list, with remove on the row's ellipsis.
 */
@Composable
fun PlaylistPage(id: String, onBack: () -> Unit, vm: LibraryViewModel = hiltViewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    val playlist: LibraryPlaylist? = state.playlists.firstOrNull { it.id == id }
    var songs by remember { mutableStateOf<List<LibrarySong>>(emptyList()) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(id, playlist?.itemCount) { songs = vm.items(id) }
    var removing by remember { mutableStateOf<LibrarySong?>(null) }
    LibraryPage(playlist?.title ?: "", onBack) {
        songList(songs, showsArtwork = true, vm = vm, onLongPress = { removing = it })
    }
    removing?.let { s ->
        AlertDialog(
            onDismissRequest = { removing = null },
            title = { Text("Remove “${s.title}”?") },
            confirmButton = { TextButton(onClick = { removing = null; vm.remove(s, id) { scope.launch { songs = vm.items(id) } } }) { Text("Remove", color = Cisum.colors.textDestructive) } },
            dismissButton = { TextButton(onClick = { removing = null }) { Text("Cancel") } },
        )
    }
}
