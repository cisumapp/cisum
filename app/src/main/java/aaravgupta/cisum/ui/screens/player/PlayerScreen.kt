package aaravgupta.cisum.ui.screens.player

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.hilt.navigation.compose.hiltViewModel

@Composable
fun PlayerScreen(
    onDismiss: () -> Unit,
    /** The artist's name under the title: collapses the player and opens their page. */
    onOpenArtist: (String) -> Unit,
    viewModel: PlayerViewModel = hiltViewModel()
) {
    val uiState = viewModel.uiState.collectAsStateWithLifecycle().value
    val position = viewModel.positionMs.collectAsStateWithLifecycle()

    val appearance = viewModel.appearance.collectAsStateWithLifecycle().value
    val queue = viewModel.queue.collectAsStateWithLifecycle().value
    val actions = SongActions(
        isSaved = viewModel.isSaved.collectAsStateWithLifecycle().value,
        localPlaylists = viewModel.localPlaylists.collectAsStateWithLifecycle().value,
        onToggleSaved = viewModel::toggleSaved,
        onAddToPlaylist = viewModel::addToPlaylist,
        onCreateAndAdd = viewModel::createPlaylistAndAdd,
        mode = queue.mode,
        onCycleMode = viewModel::cyclePlaybackMode,
    )
    val mode = viewModel.mode.collectAsStateWithLifecycle().value
    val isVinyl = appearance.theme != aaravgupta.cisum.data.settings.PlayerThemeId.AnimatedArtwork
    // Both themes share one layout (DefaultNowPlayingView is ArtworkNowPlayingView with a 30 pt
    // stage inset); only what sits behind it differs.
    ArtworkNowPlayingView(
        uiState = uiState, appearance = appearance, positionMs = { position.value },
        mode = mode, onToggleMode = viewModel::toggleMode,
        onTogglePlayback = viewModel::togglePlayback, onSkipPrevious = viewModel::skipToPrevious,
        onSkipNext = viewModel::skipToNext, onSeek = viewModel::seekTo, onCyclePlaybackMode = viewModel::cyclePlaybackMode,
        playbackMode = queue.mode,
        actions = actions,
        onOpenArtist = onOpenArtist,
        stageTopInset = if (isVinyl) 30.dp else 0.dp,
        background = {
            val track = uiState.nowPlaying
            if (isVinyl) {
                VinylPlayerBackground(
                    artworkUrl = track?.artworkUrl,
                    isPlaying = uiState.isPlaying,
                    previous = queue.tracks.getOrNull(queue.currentIndex - 1).takeIf { queue.currentIndex > 0 },
                    next = queue.tracks.getOrNull(queue.currentIndex + 1).takeIf { queue.currentIndex >= 0 },
                )
            } else {
                CoverHero(
                    url = track?.artworkUrl, showsCover = mode == NowPlayingMode.Artwork, ascii = appearance.asciiArtwork,
                    asciiCellHeight = appearance.asciiCellHeight, grain = appearance.coverGrain, speed = appearance.breatheSpeed,
                    animates = uiState.isPlaying,
                )
            }
        },
        stage = { stage(it, viewModel, uiState.nowPlaying, uiState.isPlaying, position) },
    )
}

@Composable
private fun stage(mode: NowPlayingMode, viewModel: PlayerViewModel, track: aaravgupta.cisum.data.model.Track?, isPlaying: Boolean, position: androidx.compose.runtime.State<Long>) {
            when (mode) {
                NowPlayingMode.Lyrics -> LyricsView(
                    state = viewModel.lyrics.collectAsStateWithLifecycle().value,
                    currentIndex = viewModel.currentLyricIndex.collectAsStateWithLifecycle().value,
                    positionMs = { position.value },
                    isPlaying = isPlaying,
                    onSeek = viewModel::seekTo,
                    track = track,
                )
                NowPlayingMode.Queue -> QueueView(
                    queue = viewModel.queue.collectAsStateWithLifecycle().value,
                    onPlay = viewModel::playQueueEntry,
                    onMove = viewModel::moveQueueEntry,
                    onRemove = viewModel::removeQueueEntry,
                    onShuffle = viewModel::toggleShuffle,
                    onRepeat = viewModel::cycleRepeat,
                    onAutoplay = viewModel::toggleAutoplay,
                )
                NowPlayingMode.Artwork -> Unit
            }
}
