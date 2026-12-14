package aaravgupta.cisum.ui.components

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.repository.LibraryState
import aaravgupta.cisum.ui.theme.Cisum
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Box
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.PlaylistAdd
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

/** What a song row's menu and a playlist's Play need: the `savedLibrary` / `playbackCommands` environment on iOS. */
interface TrackActions {
    val libraryState: StateFlow<LibraryState>
    suspend fun isSaved(track: Track): Boolean
    suspend fun toggleSaved(track: Track): Boolean
    fun addToPlaylist(track: Track, playlistID: String)
    fun createAndAdd(track: Track, name: String)
    fun play(tracks: List<Track>, start: Int)
}

/** TrackListItem with its context menu (long press or "…"): Save / Remove from Saved, Add to Playlist. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun TrackMenuRow(
    t: Track,
    actions: TrackActions,
    subtitle: String = t.album?.let { "${t.artist} • $it" } ?: t.artist,
    primary: Color = Cisum.colors.primaryText,
    secondary: Color = Cisum.colors.secondaryText,
    onPlay: () -> Unit,
) {
    var menu by remember { mutableStateOf(false) }
    var sheet by remember { mutableStateOf(false) }
    var saved by remember(t.id) { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(t.id) { saved = runCatching { actions.isSaved(t) }.getOrDefault(false) }
    Box {
        TrackListItem(
            t.title, subtitle, t.artworkUrl,
            Modifier.combinedClickable(onLongClick = { menu = true }, onClick = onPlay),
            duration = formatDuration(t.durationMs),
            isExplicit = t.isExplicit,
            onMore = { menu = true },
            primary = primary,
            secondary = secondary,
        )
        DropdownMenu(menu, { menu = false }) {
            DropdownMenuItem(
                { Text(if (saved) "Remove from Saved" else "Save") },
                { menu = false; scope.launch { saved = actions.toggleSaved(t) } },
                leadingIcon = { Icon(if (saved) Icons.Filled.StarBorder else Icons.Filled.Star, null) },
            )
            DropdownMenuItem(
                { Text("Add to Playlist") }, { menu = false; sheet = true },
                leadingIcon = { Icon(Icons.AutoMirrored.Filled.PlaylistAdd, null) },
            )
        }
    }
    if (sheet) {
        val library by actions.libraryState.collectAsStateWithLifecycle()
        aaravgupta.cisum.ui.screens.player.AddToPlaylistSheet(
            library.userPlaylists.filter { it.source == "local" },
            onDismiss = { sheet = false },
            onAdd = { actions.addToPlaylist(t, it); sheet = false },
            onCreate = { actions.createAndAdd(t, it); sheet = false },
        )
    }
}
