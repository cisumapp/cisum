package aaravgupta.cisum.service

import android.content.ComponentName
import android.content.Context
import aaravgupta.cisum.data.model.Track
import androidx.core.content.ContextCompat
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

data class PlaybackStateSnapshot(
    val isConnected: Boolean = false,
    val isPlaying: Boolean = false,
    val isBuffering: Boolean = false,
    val currentTrackId: String? = null,
    val currentPositionMs: Long = 0L,
    val durationMs: Long = 0L,
    val volume: Float = 1f,
    val hasNext: Boolean = false,
    val hasPrevious: Boolean = false,
    val errorMessage: String? = null
)

/**
 * The queue as Swift's `PlaybackQueue` (PlaybackCore, the one iOS runs) holds it. Media3's playlist
 * mirrors it item for item, with Media3's own shuffle off, so the notification's controls agree.
 */
data class QueueState(
    val tracks: List<Track> = emptyList(),
    /** Index in [tracks] of what is playing. History is everything before it. */
    val currentIndex: Int = -1,
    val mode: PlaybackMode = PlaybackMode.Off,
    /** Apple Music's ∞: the station keeps the queue going. Persisted; on by default. */
    val autoplay: Boolean = true,
    /** Ids of the entries the station added: the queue view's Autoplay section. */
    val autoplayIds: Set<String> = emptySet(),
)

/** iOS's single cycling playback mode (`Models.PlaybackMode`); [raw] is its Swift rawValue. */
enum class PlaybackMode(val raw: String) {
    Off("off"), Shuffle("shuffle"), RepeatAll("repeatAll"), RepeatOne("repeatOne");

    val isRepeat get() = this == RepeatAll || this == RepeatOne

    companion object {
        fun of(raw: String) = entries.firstOrNull { it.raw == raw } ?: Off
    }
}

class PlaybackController(
    context: Context
) {
    private val appContext = context.applicationContext
    private val pendingActions = mutableListOf<(MediaController) -> Unit>()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    private var controllerFuture: ListenableFuture<MediaController>? = null
    private var mediaController: MediaController? = null
    private var playerListener: Player.Listener? = null
    private var statePublisherJob: Job? = null

    private val _playbackState = MutableStateFlow(PlaybackStateSnapshot())
    val playbackState: StateFlow<PlaybackStateSnapshot> = _playbackState.asStateFlow()

    /** Swift's queue and the Media3 mirror change together, one op at a time. */
    private val queueLock = Mutex()
    /** Swift's queue carries `PlayableRef`s; these give back the full tracks behind them. */
    private val tracksById = HashMap<String, Track>()

    private val prefs = appContext.getSharedPreferences("cisum.player", Context.MODE_PRIVATE)
    private val _queue = MutableStateFlow(QueueState(autoplay = prefs.getBoolean("autoplay", true)))
    val queue: StateFlow<QueueState> = _queue.asStateFlow()

    init {
        connectIfNeeded()
    }

    fun playTracks(queue: List<Track>, startTrackId: String) {
        if (queue.isEmpty()) return
        queue.forEach { tracksById[it.id] = it }
        val start = queue.indexOfFirst { it.id == startTrackId }.coerceAtLeast(0)
        // An unshuffled replace leaves Swift's queue exactly as given, so Media3 starts now instead of
        // after the main-actor hop (which waits behind the player's expand animation, ~150 ms).
        withController { c ->
            c.shuffleModeEnabled = false
            c.setMediaItems(queue.map { it.toMediaItem() }, start, 0L)
            c.prepare()
            c.play()
        }
        resetRadio()
        queueOp("replace", "refs" to queue.toRefs(), "start" to start)
    }

    // MARK: Autoplay — PlayerViewModel.refillRadioIfNeeded on iOS, the same StationMixer (`radio.next`).

    private var radioSeed: org.json.JSONObject? = null
    private var radioContinuation: String? = null
    private var radioExhausted = false
    private var radioJob: Job? = null

    /** A new queue the user chose starts a new station. */
    private fun resetRadio() {
        radioJob?.cancel(); radioJob = null
        radioSeed = null; radioContinuation = null; radioExhausted = false
        _queue.value = _queue.value.copy(autoplayIds = emptySet())
    }

    /** Turning autoplay off also removes what it queued, as Apple Music does; on, it refills at once. */
    fun setAutoplay(enabled: Boolean) {
        prefs.edit().putBoolean("autoplay", enabled).apply()
        val q = _queue.value
        _queue.value = q.copy(autoplay = enabled)
        if (enabled) return refillRadioIfNeeded(_queue.value)
        q.tracks.indices.reversed().filter { it > q.currentIndex && q.tracks[it].id in q.autoplayIds }.forEach(::removeQueueEntry)
        resetRadio()
    }

    /** Appends the station's next page once fewer than 3 tracks remain after the current one. */
    private fun refillRadioIfNeeded(state: QueueState) {
        val pos = state.currentIndex
        if (!state.autoplay || radioJob != null || radioExhausted || state.mode.isRepeat || pos < 0 ||
            state.tracks.size - pos - 1 >= 3) return
        val seed = radioSeed ?: state.tracks[pos].toRef()
        radioJob = scope.launch {
            val reply = runCatching {
                org.json.JSONObject(aaravgupta.cisum.swift.SwiftBridge.call("radio.next", "seed" to seed.toString(), "continuation" to radioContinuation.orEmpty()))
            }.onFailure { android.util.Log.e("cisum", "radio.next failed", it) }.getOrNull()
            radioSeed = seed
            radioContinuation = reply?.optString("continuation")?.takeIf { reply.has("continuation") && !reply.isNull("continuation") }
            val refs = reply?.optJSONArray("refs") ?: org.json.JSONArray()
            if (refs.length() == 0) {
                if (radioContinuation == null) radioExhausted = true
                radioJob = null
                return@launch
            }
            val before = _queue.value.tracks.map { it.id }.toSet()
            queueOp("appendUnique", "refs" to refs.toString()) { c, st ->
                mirrorAroundCurrent(c, st)
                _queue.value = st.copy(autoplayIds = st.autoplayIds + st.tracks.map { it.id }.filter { it !in before })
                radioJob = null
            }
        }
    }

    /** [restored]: the last song, shown after a relaunch with nothing loaded yet; play starts it. */
    fun togglePlayPause(restored: Track? = null) {
        withController { controller ->
            if (controller.mediaItemCount == 0 && restored != null) {
                playTracks(listOf(restored), restored.id)
            } else if (controller.isPlaying) {
                controller.pause()
            } else {
                controller.play()
            }
        }
    }

    fun skipToNext() {
        withController { controller ->
            if (controller.hasNextMediaItem()) {
                controller.seekToNextMediaItem()
            }
        }
    }

    fun skipToPrevious() {
        withController { controller ->
            if (controller.hasPreviousMediaItem()) {
                controller.seekToPreviousMediaItem()
            } else {
                controller.seekTo(0L)
            }
        }
    }

    fun seekTo(positionMs: Long) {
        withController { controller ->
            controller.seekTo(positionMs.coerceAtLeast(0L))
            publishState(controller)
        }
    }

    fun setVolume(volume: Float) {
        withController { controller ->
            controller.volume = volume.coerceIn(0f, 1f)
            publishState(controller)
        }
    }

    /** Plays the queue entry at [index] (an index into [QueueState.tracks]). */
    fun playQueueEntry(index: Int) = queueOp("jump", "index" to index) { c, _ ->
        c.seekTo(index, 0L)
        c.play()
    }

    /** Adds [track] after the current entry ([next]) or at the end. */
    fun enqueue(track: Track, next: Boolean) {
        tracksById[track.id] = track
        queueOp("append", "refs" to listOf(track).toRefs()) { c, st ->
            mirrorAroundCurrent(c, st)
            // Swift's `insertNext`, spelt with the ops the bridge has.
            if (next) queueOp("move", "from" to st.tracks.lastIndex, "to" to st.currentIndex + 1, apply = ::mirrorAroundCurrent)
        }
    }

    /** Moves an entry so it ends up at [to], as Compose's reorder reports it. */
    fun moveQueueEntry(from: Int, to: Int) =
        // Swift takes `List.onMove`'s destination: the index to land before, counted with the entry in place.
        queueOp("move", "from" to from, "to" to if (to > from) to + 1 else to, apply = ::mirrorAroundCurrent)

    fun removeQueueEntry(index: Int) = queueOp("remove", "index" to index) { c, _ -> c.removeMediaItem(index) }

    /** The queue's shuffle pill: shuffle ↔ off. */
    fun toggleShuffle() = setMode(if (_queue.value.mode == PlaybackMode.Shuffle) PlaybackMode.Off else PlaybackMode.Shuffle)

    /** The queue's repeat pill: off → all → one → off, as iOS's `cycleRepeat`. */
    fun cycleRepeat() = setMode(
        when (_queue.value.mode) {
            PlaybackMode.RepeatAll -> PlaybackMode.RepeatOne
            PlaybackMode.RepeatOne -> PlaybackMode.Off
            else -> PlaybackMode.RepeatAll
        }
    )

    /** The transport's mode button: off → shuffle → repeat all → repeat one, as iOS's `cyclePlaybackMode`. */
    fun cyclePlaybackMode() = queueOp("cycleMode", apply = ::mirrorAroundCurrent)

    private fun setMode(mode: PlaybackMode) = queueOp("setMode", "mode" to mode.raw, apply = ::mirrorAroundCurrent)

    /**
     * Runs `queue.<op>` on Swift's queue, then [apply] mirrors the result into Media3. Ops are
     * serialized, so Media3 never sees them out of order.
     */
    private fun queueOp(op: String, vararg args: Pair<String, Any?>, apply: (MediaController, QueueState) -> Unit = { _, _ -> }) {
        scope.launch {
            queueLock.withLock {
                val state = runCatching { swiftQueue(op, *args) }
                    .onFailure { android.util.Log.e("cisum", "queue.$op failed", it) }
                    .getOrNull() ?: return@withLock
                _queue.value = state.copy(autoplay = _queue.value.autoplay, autoplayIds = _queue.value.autoplayIds.intersect(state.tracks.map { it.id }.toSet()))
                refillRadioIfNeeded(_queue.value)
                withController { c ->
                    apply(c, _queue.value)
                    c.repeatMode = when (state.mode) {
                        PlaybackMode.RepeatAll -> Player.REPEAT_MODE_ALL
                        PlaybackMode.RepeatOne -> Player.REPEAT_MODE_ONE
                        else -> Player.REPEAT_MODE_OFF
                    }
                }
            }
        }
    }

    private suspend fun swiftQueue(op: String, vararg args: Pair<String, Any?>): QueueState {
        val json = org.json.JSONObject(aaravgupta.cisum.swift.SwiftBridge.call("queue.$op", *args))
        val entries = json.getJSONArray("entries")
        return QueueState(
            tracks = (0 until entries.length()).map { entries.getJSONObject(it).toTrack() },
            currentIndex = if (json.isNull("position")) -1 else json.optInt("position", -1),
            mode = PlaybackMode.of(json.optString("mode")),
        )
    }

    /** A `PlayableRef` back to the track it came from, or one built from the ref when it is unknown. */
    private fun org.json.JSONObject.toTrack(): Track = tracksById[getString("sourceTrackID")] ?: refToTrack()

    /**
     * Makes Media3's playlist match [state] without touching the playing item: everything after it
     * is replaced first, then everything before it, so the current index lands on Swift's position.
     */
    private fun mirrorAroundCurrent(c: MediaController, state: QueueState) {
        val pos = state.currentIndex
        if (pos < 0 || c.mediaItemCount == 0) return
        val items = state.tracks.map { it.toMediaItem() }
        val cur = c.currentMediaItemIndex
        c.replaceMediaItems(cur + 1, c.mediaItemCount, items.subList(pos + 1, items.size))
        c.replaceMediaItems(0, cur, items.subList(0, pos))
    }

    fun release() {
        statePublisherJob?.cancel()
        statePublisherJob = null
        playerListener?.let { listener ->
            mediaController?.removeListener(listener)
        }
        playerListener = null
        mediaController = null
        controllerFuture?.let { future ->
            MediaController.releaseFuture(future)
        }
        controllerFuture = null
        _playbackState.value = PlaybackStateSnapshot()
    }

    private fun withController(action: (MediaController) -> Unit) {
        val existingController = mediaController
        if (existingController != null) {
            action(existingController)
            return
        }

        pendingActions += action
        connectIfNeeded()
    }

    @Synchronized
    private fun connectIfNeeded() {
        if (mediaController != null || controllerFuture != null) {
            return
        }

        val sessionToken = SessionToken(
            appContext,
            ComponentName(appContext, MediaPlaybackService::class.java)
        )

        val future = MediaController.Builder(appContext, sessionToken)
            .buildAsync()
        controllerFuture = future

        future.addListener(
            {
                val createdController = runCatching { future.get() }
                    .getOrNull()

                if (createdController == null) {
                    _playbackState.value = PlaybackStateSnapshot(isConnected = false)
                    controllerFuture = null
                    return@addListener
                }

                attachController(createdController)
            },
            ContextCompat.getMainExecutor(appContext)
        )
    }

    private fun attachController(controller: MediaController) {
        mediaController = controller

        val listener = object : Player.Listener {
            override fun onEvents(player: Player, events: Player.Events) {
                publishState(player)
                // A track ending, next / previous and the notification's buttons move Media3 on
                // its own; Swift's position follows, so the queue's history stays right.
                if (events.contains(Player.EVENT_MEDIA_ITEM_TRANSITION) &&
                    player.currentMediaItemIndex != _queue.value.currentIndex
                ) queueOp("jump", "index" to player.currentMediaItemIndex)
            }

            override fun onPlayerError(error: PlaybackException) {
                _playbackState.value = _playbackState.value.copy(
                    errorMessage = formatPlaybackError(error)
                )
            }
        }

        playerListener = listener
        controller.addListener(listener)
        publishState(controller)
        startStatePublisher(controller)

        val queuedActions = pendingActions.toList()
        pendingActions.clear()
        queuedActions.forEach { pendingAction ->
            pendingAction(controller)
        }
    }

    private fun startStatePublisher(controller: MediaController) {
        statePublisherJob?.cancel()
        statePublisherJob = scope.launch {
            while (isActive) {
                publishState(controller)
                delay(if (controller.isPlaying) 250L else 750L)
            }
        }
    }

    private fun publishState(player: Player) {
        val playerDuration = player.duration
        val resolvedDuration = if (playerDuration > 0L) {
            playerDuration
        } else {
            0L
        }

        _playbackState.value = PlaybackStateSnapshot(
            isConnected = true,
            isPlaying = player.isPlaying,
            isBuffering = player.playbackState == Player.STATE_BUFFERING,
            currentTrackId = player.currentMediaItem?.mediaId,
            currentPositionMs = player.currentPosition.coerceAtLeast(0L),
            durationMs = resolvedDuration,
            volume = player.volume.coerceIn(0f, 1f),
            hasNext = player.hasNextMediaItem(),
            hasPrevious = player.hasPreviousMediaItem(),
            errorMessage = player.playerError?.let(::formatPlaybackError)
        )
    }

    private fun formatPlaybackError(error: PlaybackException): String {
        return listOfNotNull(
            error.errorCodeName.takeIf { it.isNotBlank() },
            error.message,
            error.cause?.message
        )
            .distinct()
            .joinToString(" • ")
            .ifBlank { "Playback failed" }
    }
}

private val youTubeId = Regex("^[A-Za-z0-9_-]{11}$")

private fun Track.toMediaItem(): MediaItem {
    return MediaItem.Builder()
        .setMediaId(id)
        // YouTube tracks are resolved by the player when it opens them (StreamUrlResolver);
        // anything else (an iTunes preview) already has its URL.
        .setUri(
            when {
                sourceID != null -> aaravgupta.cisum.service.stream.StreamUrlResolver.uriFor(id, toRef().toString())
                youTubeId.matches(id) -> aaravgupta.cisum.service.stream.StreamUrlResolver.uriFor(id)
                else -> android.net.Uri.parse(streamUrl)
            }
        )
        .setMediaMetadata(
            MediaMetadata.Builder()
                .setTitle(title)
                .setArtist(artist)
                .setAlbumTitle(album)
                .setArtworkUri(artworkUrl?.let(android.net.Uri::parse))
                .setDurationMs(durationMs.takeIf { it > 0 })
                .build()
        )
        .build()
}
/** As Swift `PlayableRef`s, the JSON `queue.replace` / `queue.append` take. */
private fun List<Track>.toRefs(): String = org.json.JSONArray(map { it.toRef() }).toString()

/** The track as a Swift `PlayableRef`. */
fun Track.toRef(): org.json.JSONObject = org.json.JSONObject()
    .put("sourceID", sourceID ?: if (youTubeId.matches(id)) "youtube" else "url")
    .put("sourceTrackID", id)
    .put("title", title)
    .put("artist", artist)
    .putOpt("artworkURL", artworkUrl?.takeIf { it.isNotBlank() })
    .putOpt("durationSeconds", (durationMs / 1000.0).takeIf { durationMs > 0 })
    .putOpt("album", album)

/** A Swift `PlayableRef` as a track. */
fun org.json.JSONObject.refToTrack() = Track(
    id = getString("sourceTrackID"),
    title = optString("title"),
    artist = optString("artist"),
    artworkUrl = optString("artworkURL").ifEmpty { null },
    durationMs = (optDouble("durationSeconds", 0.0) * 1000).toLong(),
    streamUrl = "",
    album = optString("album").ifEmpty { null },
    sourceID = optString("sourceID").takeIf { it !in setOf("", "youtube", "youtube_music", "url") },
)

/** Names for the four playback modes, as iOS's `PlaybackModeStyle`. */
object PlaybackModeStyle {
    fun title(mode: PlaybackMode) = when (mode) {
        PlaybackMode.Off -> "Shuffle Off"
        PlaybackMode.Shuffle -> "Shuffle On"
        PlaybackMode.RepeatAll -> "Repeat Queue"
        PlaybackMode.RepeatOne -> "Repeat Song"
    }
}
