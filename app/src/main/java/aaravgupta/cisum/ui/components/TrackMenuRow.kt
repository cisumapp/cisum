package aaravgupta.cisum.ui.components

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.repository.LibraryState
import aaravgupta.cisum.ui.theme.Cisum
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import aaravgupta.cisum.ui.theme.CisumIcons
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

/** iOS's `playbackCommands` environment, as far as a track row needs it. */
interface PlaybackCommands {
    fun playNext(track: Track)
    fun addToQueue(track: Track)
}
val LocalPlaybackCommands = androidx.compose.runtime.staticCompositionLocalOf<PlaybackCommands?> { null }

/** TrackListItem with its context menu (long press or "…"), `trackRowMenu`: Play Next and
 * Add to Queue, then with [actions] Save / Remove from Saved and Add to Playlist. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun TrackMenuRow(
    t: Track,
    actions: TrackActions? = null,
    subtitle: String = t.album?.let { "${t.artist} • $it" } ?: t.artist,
    primary: Color = Cisum.colors.primaryText,
    secondary: Color = Cisum.colors.secondaryText,
    modifier: Modifier = Modifier,
    duration: String = formatDuration(t.durationMs),
    /** Takes the song out of the playlist the row is in; null leaves it out of the menu. */
    onRemove: (() -> Unit)? = null,
    onPlay: () -> Unit,
) {
    var menu by remember { mutableStateOf(false) }
    var sheet by remember { mutableStateOf(false) }
    var saved by remember(t.id) { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val commands = LocalPlaybackCommands.current
    if (actions != null) LaunchedEffect(t.id) { saved = runCatching { actions.isSaved(t) }.getOrDefault(false) }
    TrackListItem(
        t.title, subtitle, t.artworkUrl,
        modifier.combinedClickable(onLongClick = { menu = true }, onClick = onPlay),
        duration = duration,
        isExplicit = t.isExplicit,
        onMore = { menu = true },
        primary = primary,
        secondary = secondary,
        menu = {
            CisumMenu(menu, { menu = false }) {
                CisumMenuItem("Play Next", CisumIcons.PlayNext) { menu = false; commands?.playNext(t) }
                CisumMenuItem("Add to Queue", CisumIcons.PlayLast) { menu = false; commands?.addToQueue(t) }
                if (actions != null) {
                    CisumMenuDivider()
                    CisumMenuItem(if (saved) "Remove from Saved" else "Save", if (saved) CisumIcons.StarSlash else CisumIcons.Star) {
                        menu = false; scope.launch { saved = actions.toggleSaved(t) }
                    }
                    CisumMenuItem("Add to Playlist", CisumIcons.ListPlus) { menu = false; sheet = true }
                }
                if (onRemove != null) CisumMenuItem("Remove from Playlist", CisumIcons.Trash, destructive = true) { menu = false; onRemove() }
            }
        },
    )
    if (sheet && actions != null) {
        val library by actions.libraryState.collectAsStateWithLifecycle()
        aaravgupta.cisum.ui.screens.player.AddToPlaylistSheet(
            library.userPlaylists.filter { it.source == "local" },
            onDismiss = { sheet = false },
            onAdd = { actions.addToPlaylist(t, it); sheet = false },
            onCreate = { actions.createAndAdd(t, it); sheet = false },
        )
    }
}
