package aaravgupta.cisum.ui.screens.search

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.remote.swift.MusicArtist
import aaravgupta.cisum.data.remote.swift.MusicPlaylist
import aaravgupta.cisum.ui.components.ArtworkImage
import aaravgupta.cisum.ui.components.ContentUnavailable
import aaravgupta.cisum.ui.components.SkeletonBox
import aaravgupta.cisum.ui.components.TrackListSkeleton
import aaravgupta.cisum.ui.components.shimmering
import aaravgupta.cisum.ui.components.layoutScale
import aaravgupta.cisum.data.repository.LibrarySong
import aaravgupta.cisum.ui.components.TrackListItem
import aaravgupta.cisum.ui.components.formatDuration
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.PersonAdd
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle

import androidx.compose.ui.draw.clip
import androidx.compose.animation.togetherWith
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material.icons.automirrored.filled.PlaylistAdd
import kotlinx.coroutines.launch
private enum class SearchFilter(val label: String) { All("All Results"), Library("Library"), Artists("Artists"), Songs("Songs"), Playlists("Playlists") }

/** SearchView.swift + SearchResultsList.swift. The search field lives in the shell's bottom bar. */
@Composable
fun SearchScreen(viewModel: SearchViewModel, onOpen: (String) -> Unit = {}) {
    val c = Cisum.colors
    val state by viewModel.state.collectAsStateWithLifecycle()
    val recent by viewModel.recentSearches.collectAsStateWithLifecycle()
    val query by viewModel.query.collectAsStateWithLifecycle()
    val suggestions by viewModel.suggestions.collectAsStateWithLifecycle()

    Box(Modifier.fillMaxSize().background(c.bg)) {
        androidx.compose.animation.AnimatedContent(
            state,
            contentKey = { it::class },
            // `.transition(.opacity)` on the skeleton; the other states swap in place.
            transitionSpec = { androidx.compose.animation.fadeIn(androidx.compose.animation.core.tween(350)) togetherWith androidx.compose.animation.fadeOut(androidx.compose.animation.core.tween(350)) },
            label = "search-state",
        ) { s ->
            when (s) {
                SearchViewModel.State.Idle ->
                    if (recent.isEmpty()) ContentUnavailable("Search for something", Icons.Filled.Search)
                    else RecentSearches(recent, viewModel::submit, viewModel::removeRecent)
                SearchViewModel.State.Loading -> Column(
                    // 72 pt from the screen's top edge: the tab root ignores the safe area.
                    Modifier.padding(horizontal = 20.dp).padding(top = 72.dp).fillMaxSize(),
                    verticalArrangement = Arrangement.spacedBy(24.dp),
                ) {
                    SkeletonBox(Modifier.fillMaxWidth().aspectRatio(7f / 6f).shimmering(), cornerRadius = 24.dp)
                    TrackListSkeleton(4)
                }
                is SearchViewModel.State.Error -> ContentUnavailable("Error", Icons.Filled.Warning, s.message)
                is SearchViewModel.State.Success -> Results(s, query, viewModel, onOpen)
            }
        }

        // The inverted suggestions overlay: newest at the bottom, right above the search field.
        if (query.isNotEmpty() && suggestions.isNotEmpty() && state !is SearchViewModel.State.Success) {
            Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().background(c.bg).padding(bottom = 150.dp)) {
                suggestions.reversed().forEach { sug ->
                    Row(Modifier.fillMaxWidth().clickable { viewModel.submit(sug) }.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.Search, null, tint = c.primaryText, modifier = Modifier.size(20.dp))
                        Spacer(Modifier.width(12.dp))
                        Text(sug, style = IOSFont.body, color = c.primaryText)
                    }
                    Box(Modifier.fillMaxWidth().height(0.5.dp).background(c.separatorLine))
                }
            }
        }
    }
}

/** The idle List: a "Recent Searches" section of clock rows, swipe left to delete. */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
private fun RecentSearches(recent: List<String>, onSelect: (String) -> Unit, onRemove: (String) -> Unit) {
    val c = Cisum.colors
    LazyColumn(Modifier.statusBarsPadding(), contentPadding = PaddingValues(bottom = 140.dp)) {
        // Plain List section header: headline, 16 pt in, right under the safe area.
        item { Text("Recent Searches", style = IOSFont.headline, color = c.primaryText, modifier = Modifier.padding(horizontal = 16.dp).padding(bottom = 4.dp)) }
        items(recent, key = { it }) { r ->
            val dismiss = androidx.compose.material3.rememberSwipeToDismissBoxState(
                confirmValueChange = { if (it == androidx.compose.material3.SwipeToDismissBoxValue.EndToStart) { onRemove(r); true } else false },
            )
            androidx.compose.material3.SwipeToDismissBox(
                dismiss,
                enableDismissFromStartToEnd = false,
                backgroundContent = {
                    Box(Modifier.fillMaxSize().background(Color(0xFFFF3B30)), contentAlignment = Alignment.CenterEnd) {
                        Text("Delete", style = IOSFont.body, color = Color.White, modifier = Modifier.padding(end = 20.dp))
                    }
                },
                modifier = Modifier.animateItem(),
            ) {
                Column(Modifier.background(c.bg)) {
                    // A 52 pt row: the clock at 16, the text at 56.
                    Row(Modifier.fillMaxWidth().height(52.dp).clickable { onSelect(r) }.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Outlined.Schedule, null, tint = c.secondaryText, modifier = Modifier.size(22.dp))
                        Spacer(Modifier.width(18.dp))
                        Text(r, style = IOSFont.body, color = c.primaryText)
                    }
                    Box(Modifier.padding(start = 56.dp, end = 16.dp).fillMaxWidth().height(0.5.dp).background(c.separatorLine))
                }
            }
        }
    }
}

@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun Results(s: SearchViewModel.State.Success, query: String, vm: SearchViewModel, onOpen: (String) -> Unit) {
    val c = Cisum.colors
    val routes = aaravgupta.cisum.ui.screens.album.CatalogRoutes
    val openArtist: (MusicArtist) -> Unit = { a -> onOpen(routes.artist(a.name, a.id.ifEmpty { null })) }
    val openPlaylist: (MusicPlaylist) -> Unit = { p -> if (p.id.isNotEmpty()) onOpen(routes.playlist(p.title, p.author, p.thumbnailUrl, p.id)) }
    val songRow: @Composable (Track) -> Unit = { t -> SearchSongRow(t, vm) { vm.play(t) } }
    val libraryState by vm.libraryState.collectAsStateWithLifecycle()
    val libraryMatches = remember(query, libraryState) { vm.libraryMatches(query) }
    var filter by remember(query) { mutableStateOf(SearchFilter.All) }
    val available = SearchFilter.entries.filter {
        when (it) {
            SearchFilter.All -> true
            SearchFilter.Library -> libraryMatches.isNotEmpty()
            SearchFilter.Artists -> s.artists.isNotEmpty()
            SearchFilter.Songs -> s.songs.isNotEmpty()
            SearchFilter.Playlists -> s.playlists.isNotEmpty()
        }
    }
    val topArtist = s.topArtist
    val cardSongs = if (topArtist != null) s.topArtistSongs else emptyList()

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SegmentedPicker(available, filter) { filter = it }
        // LazyVStack(spacing: 32) inside 20 pt page margins, 12 pt under the chips, 140 pt clear at the bottom.
        LazyColumn(contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 140.dp), verticalArrangement = Arrangement.spacedBy(32.dp)) {
            when (filter) {
                SearchFilter.All -> {
                    if (topArtist != null) item("card") {
                        // topArtistCard: the card, then its songs, 12 apart.
                        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                            TopArtistSearchResultCard(topArtist, cardSongs.map { it.artworkUrl }) { openArtist(topArtist) }
                            if (cardSongs.isNotEmpty()) Column { cardSongs.forEach { songRow(it) } }
                        }
                    }
                    if (s.artists.isNotEmpty()) item("artists") {
                        Section("Artists", { filter = SearchFilter.Artists }) {
                            LazyRow(horizontalArrangement = Arrangement.spacedBy(26.dp), modifier = Modifier.fillMaxWidth()) {
                                items(s.artists) { ArtistBubble(it, openArtist) }
                            }
                        }
                    }
                    val preview = s.songs.filterNot { t -> topArtist != null && cardSongs.any { it.id == t.id } }.take(4)
                    if (preview.isNotEmpty()) item("songs") {
                        Section("Songs", { filter = SearchFilter.Songs }) { Column { preview.forEach { songRow(it) } } }
                    }
                    if (libraryMatches.isNotEmpty()) item("library") {
                        val rows = libraryMatches.take(4)
                        Section("In Your Library", { filter = SearchFilter.Library }) { LibraryRows(rows, vm) }
                    }
                    if (s.playlists.isNotEmpty()) item("playlists") {
                        Section("Playlists", { filter = SearchFilter.Playlists }) {
                            LazyRow(horizontalArrangement = Arrangement.spacedBy(26.dp)) { items(s.playlists) { PlaylistCard(it, openPlaylist) } }
                        }
                    }
                    if (s.songs.isEmpty() && s.artists.isEmpty() && s.playlists.isEmpty()) item("empty") {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Filled.PersonAdd, null, tint = c.secondaryText, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(8.dp))
                            Text("Connect Spotify in Settings for richer results.", style = IOSFont.footnote, color = c.secondaryText)
                        }
                    }
                }
                SearchFilter.Library -> item { LibraryRows(libraryMatches, vm) }
                // VStack(spacing: 4) of SearchArtistRow.
                SearchFilter.Artists -> item { Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { s.artists.forEach { SearchArtistRow(it, openArtist) } } }
                SearchFilter.Songs -> item { Column { s.songs.forEach { songRow(it) } } }
                SearchFilter.Playlists -> item { Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp), horizontalAlignment = Alignment.CenterHorizontally) { s.playlists.forEach { PlaylistCard(it, openPlaylist) } } }
            }
        }
    }
}

@Composable
private fun LibraryRows(songs: List<LibrarySong>, vm: SearchViewModel) {
    Column {
        songs.forEachIndexed { i, song ->
            val t = song.track ?: Track(song.id, song.title, song.artist, song.artworkUrl, song.durationMs, "", song.album, song.isExplicit)
            SearchSongRow(t, vm) { vm.playLibrary(songs, i) }
        }
    }
}

/** `.pickerStyle(.segmented)`: a rounded track with a sliding white thumb. */
@Composable
private fun SegmentedPicker(options: List<SearchFilter>, selected: SearchFilter, onSelect: (SearchFilter) -> Unit) {
    val c = Cisum.colors
    BoxWithConstraints(
        Modifier.padding(horizontal = 20.dp, vertical = 8.dp).fillMaxWidth().height(36.dp)
            .background(c.surface, RoundedCornerShape(50)).padding(3.dp)
    ) {
        val w = maxWidth / options.size
        val x by animateDpAsState(w * options.indexOf(selected).coerceAtLeast(0), spring(dampingRatio = 0.8f, stiffness = 500f), label = "segment")
        Box(Modifier.offset(x = x).width(w).fillMaxHeight().shadow(2.dp, RoundedCornerShape(50)).background(if (c.isDark) c.elevatedSurface else Color.White, RoundedCornerShape(50)))
        Row(Modifier.fillMaxSize()) {
            options.forEach { o ->
                Box(Modifier.weight(1f).fillMaxHeight().clickable { onSelect(o) }, contentAlignment = Alignment.Center) {
                    Text(o.label, style = IOSFont.subheadline, fontWeight = if (o == selected) FontWeight.SemiBold else FontWeight.Normal, color = c.primaryText, maxLines = 1)
                }
            }
        }
    }
}

/** `section(_:filter:)`: a "Title ›" button over its content, 14 apart; the button jumps to the filter. */
@Composable
private fun Section(title: String, onHeader: () -> Unit, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(Modifier.clickable(interactionSource = null, indication = null, onClick = onHeader), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(title, style = IOSFont.title3, fontWeight = FontWeight.Bold, color = Cisum.colors.primaryText)
            Icon(Icons.Filled.ChevronRight, null, tint = Cisum.colors.secondaryText, modifier = Modifier.size(18.dp))
        }
        content()
    }
}

/** SearchSongRow: TrackListItem; its context menu is Save / Remove from Saved and Add to Playlist. */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun SearchSongRow(t: Track, vm: SearchViewModel, onPlay: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    var sheet by remember { mutableStateOf(false) }
    var saved by remember(t.id) { mutableStateOf(false) }
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    androidx.compose.runtime.LaunchedEffect(t.id) { saved = runCatching { vm.isSaved(t) }.getOrDefault(false) }
    Box {
        TrackListItem(
            t.title,
            t.album?.let { "${t.artist} • $it" } ?: t.artist,
            t.artworkUrl,
            Modifier.combinedClickable(onLongClick = { menu = true }, onClick = onPlay),
            duration = formatDuration(t.durationMs),
            isExplicit = t.isExplicit,
            onMore = { menu = true },
        )
        androidx.compose.material3.DropdownMenu(menu, { menu = false }) {
            androidx.compose.material3.DropdownMenuItem(
                { Text(if (saved) "Remove from Saved" else "Save") },
                { menu = false; scope.launch { saved = vm.toggleSaved(t) } },
                leadingIcon = { Icon(if (saved) Icons.Filled.StarBorder else Icons.Filled.Star, null) },
            )
            androidx.compose.material3.DropdownMenuItem(
                { Text("Add to Playlist") }, { menu = false; sheet = true },
                leadingIcon = { Icon(Icons.AutoMirrored.Filled.PlaylistAdd, null) },
            )
        }
    }
    if (sheet) {
        val library by vm.libraryState.collectAsStateWithLifecycle()
        aaravgupta.cisum.ui.screens.player.AddToPlaylistSheet(
            library.userPlaylists.filter { it.source == "local" },
            onDismiss = { sheet = false },
            onAdd = { vm.addToPlaylist(t, it); sheet = false },
            onCreate = { vm.createAndAdd(t, it); sheet = false },
        )
    }
}

/** TopArtistSearchResultCard.swift: photo filling a 7:6 card, the name over a bottom shade, up to five covers. */
@Composable
private fun TopArtistSearchResultCard(artist: MusicArtist, previews: List<String?>, onOpen: () -> Unit) {
    val shape = RoundedCornerShape(24.dp)
    Box(Modifier.fillMaxWidth().aspectRatio(7f / 6f).clip(shape).background(Cisum.colors.fillStrong).clickable(onClick = onOpen)) {
        ArtworkImage(artist.thumbnailUrl?.replace(Regex("=w\\d+-h\\d+"), "=w800-h800"), Modifier.fillMaxSize())
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.5f)))))
        Column(Modifier.fillMaxSize().padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.BottomStart) {
                Text(artist.name, style = IOSFont.largeTitle, fontWeight = FontWeight.SemiBold, color = Color.White)
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                previews.take(5).forEach { url ->
                    ArtworkImage(url, Modifier.size(70.dp).clip(RoundedCornerShape(12.dp)).background(Cisum.colors.fillStrong), RoundedCornerShape(12.dp))
                }
            }
        }
    }
}

/** artistBubble: a 100 pt round photo over its name, 7 apart. */
@Composable
private fun ArtistBubble(a: MusicArtist, onOpen: (MusicArtist) -> Unit) {
    Column(Modifier.width(100.dp).clickable(interactionSource = null, indication = null) { onOpen(a) }, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(7.dp)) {
        ArtworkImage(a.thumbnailUrl, Modifier.size(100.dp).clip(CircleShape).background(Cisum.colors.fillSubtle), CircleShape)
        Text(a.name, style = IOSFont.footnote, fontWeight = FontWeight.Medium, color = Cisum.colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** SearchArtistRow: a 44 pt round photo, the name (headline) over "Artist" (caption), 12 apart. */
@Composable
private fun SearchArtistRow(a: MusicArtist, onOpen: (MusicArtist) -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(interactionSource = null, indication = null) { onOpen(a) }, verticalAlignment = Alignment.CenterVertically) {
        ArtworkImage(a.thumbnailUrl, Modifier.size(44.dp).clip(CircleShape).background((if (Cisum.colors.isDark) Color.White else Color.Black).copy(alpha = 0.22f)), CircleShape)
        Spacer(Modifier.width(12.dp))
        Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(a.name, style = IOSFont.headline, color = Cisum.colors.primaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text("Artist", style = IOSFont.caption, color = Cisum.colors.secondaryText)
        }
    }
}

/** ponytail: a cover and title; PlaylistCard's stacked cover and card-open zoom are the next port. */
@Composable
private fun PlaylistCard(p: MusicPlaylist, onOpen: (MusicPlaylist) -> Unit) {
    val side = (175 * layoutScale()).dp
    Column(Modifier.width(side).clickable(interactionSource = null, indication = null) { onOpen(p) }, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        ArtworkImage(p.thumbnailUrl, Modifier.size(side), RoundedCornerShape(12.dp))
        Text(p.title, style = IOSFont.footnote, fontWeight = FontWeight.SemiBold, color = Cisum.colors.primaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
        p.author?.let { Text(it, style = IOSFont.caption, color = Cisum.colors.secondaryText, maxLines = 1) }
    }
}
