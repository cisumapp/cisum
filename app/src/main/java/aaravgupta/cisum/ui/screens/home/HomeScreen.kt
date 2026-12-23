package aaravgupta.cisum.ui.screens.home

import aaravgupta.cisum.ui.components.IOSFling
import aaravgupta.cisum.ui.components.Refreshable
import aaravgupta.cisum.ui.components.LoadingView
import aaravgupta.cisum.ui.components.ContentUnavailable
import aaravgupta.cisum.ui.components.CisumButton
import aaravgupta.cisum.ui.theme.CisumIcons
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.ui.Alignment
import androidx.compose.ui.unit.Dp
import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.remote.swift.CatalogPages
import aaravgupta.cisum.ui.screens.library.LibraryViewModel
import aaravgupta.cisum.ui.screens.playlists.PlaylistCard
import androidx.compose.runtime.remember
import aaravgupta.cisum.ui.components.HorizontalTrackSection
import aaravgupta.cisum.ui.theme.IOSFont
import aaravgupta.cisum.ui.components.NavigationBarView
import aaravgupta.cisum.ui.components.StatusMessage
import aaravgupta.cisum.ui.components.TrackCard
import aaravgupta.cisum.ui.theme.Cisum
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle

/**
 * HomeView.swift: Jump Back In, Top Songs, Trending, then "Recommended for You". Pull to refresh:
 * Material's indicator in place of iOS's ProgressView.
 */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(onProfile: (aaravgupta.cisum.ui.components.ProfileMenuAction) -> Unit, onOpen: (String) -> Unit = {}, viewModel: HomeViewModel = hiltViewModel(), library: LibraryViewModel = hiltViewModel()) {
    // HomeView.playItem: songs and videos play; albums and artists open their page. Playlists open in their card.
    val open: (HomeViewModel.Entry) -> Unit = { e ->
        when (e.kind) {
            "album" -> onOpen(aaravgupta.cisum.ui.screens.album.CatalogRoutes.album(e.title, e.subtitle, e.artworkUrl, e.id))
            "artist" -> onOpen(aaravgupta.cisum.ui.screens.album.CatalogRoutes.artist(e.title, e.id))
            else -> viewModel.play(e)
        }
    }
    val ui by viewModel.uiState.collectAsStateWithLifecycle()
    val (playlists, recommended) = remember(ui.items) { ui.items.partition { it.kind == "playlist" } }
    androidx.compose.runtime.LaunchedEffect(Unit) { viewModel.freshen() }
    val jumpBackIn by viewModel.jumpBackIn.collectAsStateWithLifecycle()
    // "Artist • Album", or "• Single" when there is no album, as HomeFeedItem.displayItem() does.
    val subtitle = { t: Track -> "${t.artist} • ${t.album ?: "Single"}" }

    // SwiftUI's LazyVStack(spacing: 24): every block but the first has it above.
    var first = true
    fun gap() = if (first) { first = false; 16.dp } else 24.dp
    Refreshable(ui.isLoading && ui.items.isNotEmpty(), viewModel::refresh) {
        NavigationBarView(title = "Home", onProfile = onProfile) {
            if (jumpBackIn.isNotEmpty()) {
                val top = gap()
                item { Box(Modifier.padding(top = top)) { HorizontalTrackSection("Jump Back In", jumpBackIn, subtitle) { viewModel.play(it, jumpBackIn) } } }
            }
            ui.moreLikeTitle?.let { title -> val top = gap(); item { EntrySection(title, ui.moreLike, top, open) } }
            if (ui.topSongs.isNotEmpty()) { val top = gap(); item { EntrySection("Top Songs", ui.topSongs, top, open) } }
            if (ui.trending.isNotEmpty()) { val top = gap(); item { EntrySection("Trending", ui.trending, top, open) } }
            ui.errorMessage?.let { message ->
                if (ui.items.isEmpty()) item {
                    Column(Modifier.fillMaxWidth().padding(top = 24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(24.dp)) {
                        ContentUnavailable("Unable to Load Home", CisumIcons.WifiWarning, message, Modifier.fillMaxWidth())
                        CisumButton("Retry", viewModel::refresh)
                    }
                }
            }
            if (playlists.isNotEmpty()) {
                val top = gap()
                item {
                    Column(Modifier.padding(top = top), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        SectionTitle("Playlists")
                        // No margin: each card carries its own, for the covers fanned behind it.
                        LazyRow(flingBehavior = IOSFling, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            items(playlists, key = { it.key }) { e ->
                                PlaylistCard(e.title, e.artworkUrl, e.id, library, onAddToLibrary = { library.addToLibrary(e.title, it) }, songSized = true) { CatalogPages.playlistTracks(e.id) }
                            }
                        }
                    }
                }
            }
            if (recommended.isNotEmpty()) {
                val top = gap()
                item { Box(Modifier.padding(top = top, bottom = 12.dp)) { SectionTitle("Recommended for You") } }
                // LazyVGrid(.adaptive(minimum: 160)): two cards a row on a phone, each centred in its column.
                items(recommended.chunked(2), key = { row -> row.first().key }) { row ->
                    Row(Modifier.padding(horizontal = 16.dp).padding(bottom = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        row.forEach { e ->
                            // The last card stands for the end of the feed, which may be playlists shown above.
                            LaunchedEffect(e.key, ui.items.size) { viewModel.onItemAppear(if (e.key == recommended.last().key) ui.items.last() else e) }
                            Box(Modifier.weight(1f).wrapContentWidth(unbounded = true)) { TrackCard(e.title, e.subtitle, e.artworkUrl, e.duration, e.isExplicit) { open(e) } }
                        }
                        if (row.size == 1) Spacer(Modifier.weight(1f))
                    }
                }
            }
            // Below the sections, as on iOS, so the feed arriving doesn't push them down.
            if (ui.isLoading && ui.items.isEmpty()) { val top = gap(); item { LoadingView("Loading Home Feed...", Modifier.padding(top = top)) } }
            if (ui.isLoadingMore) item { LoadingView("Loading More...", Modifier.padding(top = 12.dp)) }
            ui.footerMessage?.let { if (ui.items.isNotEmpty()) item { StatusMessage(it) } }
        }
    }
}

@Composable
private fun SectionTitle(title: String) =
    Text(title, style = IOSFont.title2, fontWeight = FontWeight.Bold, color = Cisum.colors.primaryText, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 16.dp))

/** HorizontalTrackSection over display items: the titles and subtitles Swift normalised. */
@Composable
private fun EntrySection(title: String, entries: List<HomeViewModel.Entry>, top: Dp, onPlay: (HomeViewModel.Entry) -> Unit) {
    Column(Modifier.padding(top = top), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SectionTitle(title)
        LazyRow(flingBehavior = IOSFling, contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            items(entries, key = { it.key }) { e -> TrackCard(e.title, e.subtitle, e.artworkUrl, e.duration, e.isExplicit) { onPlay(e) } }
        }
    }
}
