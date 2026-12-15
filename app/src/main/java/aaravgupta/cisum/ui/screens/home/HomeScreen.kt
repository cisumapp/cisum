package aaravgupta.cisum.ui.screens.home

import aaravgupta.cisum.data.model.Track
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
import androidx.compose.material3.Text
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
fun HomeScreen(onProfile: (aaravgupta.cisum.ui.components.ProfileMenuAction) -> Unit, onOpen: (String) -> Unit = {}, viewModel: HomeViewModel = hiltViewModel()) {
    // HomeView.playItem: songs and videos play; playlists, albums and artists open their page.
    val open: (HomeViewModel.Entry) -> Unit = { e ->
        when (e.kind) {
            "album" -> onOpen(aaravgupta.cisum.ui.screens.album.CatalogRoutes.album(e.title, e.subtitle, e.artworkUrl, e.id))
            "artist" -> onOpen(aaravgupta.cisum.ui.screens.album.CatalogRoutes.artist(e.title, e.id))
            "playlist" -> onOpen(aaravgupta.cisum.ui.screens.album.CatalogRoutes.playlist(e.title, e.subtitle, e.artworkUrl, e.id))
            else -> viewModel.play(e)
        }
    }
    val ui by viewModel.uiState.collectAsStateWithLifecycle()
    val jumpBackIn by viewModel.jumpBackIn.collectAsStateWithLifecycle()
    // "Artist • Album", or "• Single" when there is no album, as HomeFeedItem.displayItem() does.
    val subtitle = { t: Track -> "${t.artist} • ${t.album ?: "Single"}" }

    androidx.compose.material3.pulltorefresh.PullToRefreshBox(
        isRefreshing = ui.isLoading && ui.items.isNotEmpty(),
        onRefresh = viewModel::refresh,
    ) {
    NavigationBarView(title = "Home", onProfile = onProfile) {
        item { Spacer(Modifier.height(16.dp)) }
        ui.errorMessage?.let { msg -> if (ui.items.isEmpty()) item { StatusMessage("Unable to Load Home\n$msg") } }

        if (jumpBackIn.isNotEmpty()) item {
            HorizontalTrackSection("Jump Back In", jumpBackIn, subtitle) { viewModel.play(it, jumpBackIn) }
            Spacer(Modifier.height(24.dp))
        }
        if (ui.topSongs.isNotEmpty()) item {
            EntrySection("Top Songs", ui.topSongs, open)
            Spacer(Modifier.height(24.dp))
        }
        if (ui.trending.isNotEmpty()) item {
            EntrySection("Trending", ui.trending, open)
            Spacer(Modifier.height(24.dp))
        }
        if (ui.items.isNotEmpty()) {
            item { Column { SectionTitle("Recommended for You"); Spacer(Modifier.height(12.dp)) } }
            // LazyVGrid(.adaptive(minimum: 160)): two cards a row on a phone.
            items(ui.items.chunked(2), key = { row -> row.first().key }) { row ->
                Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    row.forEach { e ->
                        LaunchedEffect(e.key) { viewModel.onItemAppear(e) }
                        TrackCard(e.title, e.subtitle, e.artworkUrl, e.duration) { open(e) }
                    }
                }
            }
        }
        // Below the sections, as on iOS, so the feed arriving doesn't push them down.
        if (ui.isLoading && ui.items.isEmpty()) item { StatusMessage("Loading Home Feed...") }
        if (ui.isLoadingMore) item { StatusMessage("Loading More...") }
        ui.footerMessage?.let { if (ui.items.isNotEmpty()) item { StatusMessage(it) } }
        item { Spacer(Modifier.height(120.dp)) }
    }
}
}

@Composable
private fun SectionTitle(title: String) =
    Text(title, style = IOSFont.title2, fontWeight = FontWeight.Bold, color = Cisum.colors.primaryText, modifier = Modifier.padding(horizontal = 16.dp))

/** HorizontalTrackSection over display items: the titles and subtitles Swift normalised. */
@Composable
private fun EntrySection(title: String, entries: List<HomeViewModel.Entry>, onPlay: (HomeViewModel.Entry) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SectionTitle(title)
        LazyRow(contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            items(entries, key = { it.key }) { e -> TrackCard(e.title, e.subtitle, e.artworkUrl, e.duration) { onPlay(e) } }
        }
    }
}
