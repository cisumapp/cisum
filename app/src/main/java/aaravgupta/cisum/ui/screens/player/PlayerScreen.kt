package aaravgupta.cisum.ui.screens.player

import androidx.compose.runtime.Composable
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.hilt.navigation.compose.hiltViewModel

@Composable
fun PlayerScreen(
    onDismiss: () -> Unit,
    viewModel: PlayerViewModel = hiltViewModel()
) {
    val uiState = viewModel.uiState.collectAsStateWithLifecycle().value
    val position = viewModel.positionMs.collectAsStateWithLifecycle()

    val appearance = viewModel.appearance.collectAsStateWithLifecycle().value
    val actions = SongActions(
        isSaved = viewModel.isSaved.collectAsStateWithLifecycle().value,
        localPlaylists = viewModel.localPlaylists.collectAsStateWithLifecycle().value,
        onToggleSaved = viewModel::toggleSaved,
        onAddToPlaylist = viewModel::addToPlaylist,
        onCreateAndAdd = viewModel::createPlaylistAndAdd,
    )
    if (appearance.theme == aaravgupta.cisum.data.settings.PlayerThemeId.AnimatedArtwork) {
        ArtworkNowPlayingView(
            uiState = uiState, appearance = appearance, positionMs = { position.value },
            mode = viewModel.mode.collectAsStateWithLifecycle().value, onToggleMode = viewModel::toggleMode,
            onTogglePlayback = viewModel::togglePlayback, onSkipPrevious = viewModel::skipToPrevious,
            onSkipNext = viewModel::skipToNext, onSeek = viewModel::seekTo, onCyclePlaybackMode = viewModel::cyclePlaybackMode,
            playbackMode = viewModel.queue.collectAsStateWithLifecycle().value.mode,
            actions = actions,
            stage = { stage(it, viewModel, uiState.isPlaying, position) },
        )
        return
    }
    NowPlayingView(
        uiState = uiState,
        positionMs = { position.value },
        onDismiss = onDismiss,
        onTogglePlayback = viewModel::togglePlayback,
        onSkipPrevious = viewModel::skipToPrevious,
        onSkipNext = viewModel::skipToNext,
        onSeek = viewModel::seekTo,
        onVolumeChange = viewModel::setVolume,
        mode = viewModel.mode.collectAsStateWithLifecycle().value,
        onToggleMode = viewModel::toggleMode,
        actions = actions,
        stage = { stage(it, viewModel, uiState.isPlaying, position) }
    )
}

@Composable
private fun stage(mode: NowPlayingMode, viewModel: PlayerViewModel, isPlaying: Boolean, position: androidx.compose.runtime.State<Long>) {
            when (mode) {
                NowPlayingMode.Lyrics -> LyricsView(
                    state = viewModel.lyrics.collectAsStateWithLifecycle().value,
                    currentIndex = viewModel.currentLyricIndex.collectAsStateWithLifecycle().value,
                    positionMs = { position.value },
                    isPlaying = isPlaying,
                    onSeek = viewModel::seekTo,
                )
                NowPlayingMode.Queue -> QueueView(
                    queue = viewModel.queue.collectAsStateWithLifecycle().value,
                    onPlay = viewModel::playQueueEntry,
                    onMove = viewModel::moveQueueEntry,
                    onRemove = viewModel::removeQueueEntry,
                    onShuffle = viewModel::toggleShuffle,
                    onRepeat = viewModel::cycleRepeat,
                )
                NowPlayingMode.Artwork -> Unit
            }
}
