package aaravgupta.cisum.playback

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.repository.ListeningHistory
import aaravgupta.cisum.di.ApplicationScope
import aaravgupta.cisum.domain.repository.MusicRepository
import aaravgupta.cisum.service.PlaybackController
import aaravgupta.cisum.service.toRef
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import javax.inject.Inject
import javax.inject.Singleton

/**
 * iOS's `playbackCommands.load(_, preserveQueue: false)` plus `playerPresentationController.expand()`:
 * resolve through Swift, record the play, hand the stream to Media3, open the player.
 */
@Singleton
class PlaybackCoordinator @Inject constructor(
    private val repository: MusicRepository,
    private val controller: PlaybackController,
    private val history: ListeningHistory,
    private val streams: aaravgupta.cisum.service.stream.StreamUrlResolver,
    @ApplicationScope private val scope: CoroutineScope,
) {
    // A channel, so a link that starts the app still opens the player once the UI is there.
    private val expand = Channel<Unit>(Channel.CONFLATED)
    val expandRequests: Flow<Unit> = expand.receiveAsFlow()

    /** What the player was last given. It moves through this on its own. */
    @Volatile private var queue: List<Track> = emptyList()

    init {
        // The playhead, so history counts the seconds actually heard (iOS's ListenTally). Only
        // while playing: a paused tick adds nothing, and resuming from the same spot still counts.
        scope.launch {
            controller.playbackState.collect { s ->
                if (s.currentTrackId != null && s.isPlaying) history.tick(s.currentPositionMs / 1000.0, true)
            }
        }
        // A track ending, next / previous, and the notification's buttons all change the track
        // without going through play(). Follow the player, or the screen keeps showing the track
        // that was tapped.
        scope.launch {
            controller.playbackState.map { it.currentTrackId }.distinctUntilChanged().collect { id ->
                val track = queue.firstOrNull { it.id == id } ?: return@collect
                if (repository.nowPlaying.value?.id != id) {
                    repository.setNowPlaying(track)
                    history.begin(track)
                }
            }
        }
    }

    /**
     * Plays [track], with [queue] around it for next / previous. Nothing is resolved up front: the
     * resolve starts now, in parallel with the player connecting, and the player picks it up when it
     * opens the item; the rest of the queue resolves when it is reached.
     */
    fun play(track: Track, queue: List<Track> = listOf(track), openPlayer: Boolean = true) {
        aaravgupta.cisum.perf.Perf.playRequestedAt = android.os.SystemClock.elapsedRealtime()
        if (openPlayer) expand.trySend(Unit)
        streams.prefetch(track.id, track.sourceID?.let { track.toRef().toString() })
        this.queue = queue.ifEmpty { listOf(track) }
        repository.setNowPlaying(track)
        history.begin(track)
        scope.launch(Dispatchers.Main) { // MediaController is main-thread only
            controller.playTracks(queue.ifEmpty { listOf(track) }, track.id)
        }
    }

    /** PlayerViewModel.playNext / addToQueue: with nothing playing, both just play the song. */
    fun enqueue(track: Track, next: Boolean) {
        if (controller.queue.value.currentIndex < 0) return play(track)
        queue = queue + track
        scope.launch(Dispatchers.Main) { controller.enqueue(track, next) }
    }
}
