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
        stage = { mode ->
            when (mode) {
                NowPlayingMode.Lyrics -> LyricsView(
                    state = viewModel.lyrics.collectAsStateWithLifecycle().value,
                    currentIndex = viewModel.currentLyricIndex.collectAsStateWithLifecycle().value,
                    positionMs = { position.value },
                    isPlaying = uiState.isPlaying,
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
    )
}
