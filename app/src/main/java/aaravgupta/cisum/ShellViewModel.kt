package aaravgupta.cisum

import aaravgupta.cisum.data.repository.LibraryRepository
import aaravgupta.cisum.data.repository.ListeningHistory
import aaravgupta.cisum.domain.repository.MusicRepository
import aaravgupta.cisum.playback.PlaybackCoordinator
import aaravgupta.cisum.service.PlaybackController
import aaravgupta.cisum.service.refToTrack
import aaravgupta.cisum.swift.SwiftBridge
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import org.json.JSONObject
import javax.inject.Inject

/** A shared playlist waiting for a yes before it is imported (iOS's DeepLinkCoordinator). */
data class SharedPlaylist(val url: String, val title: String, val message: String, val failed: Boolean = false)

/** RootView's state: the mini player's track and transport, and requests to open the player. */
@HiltViewModel
class ShellViewModel @Inject constructor(
    private val repository: MusicRepository,
    private val controller: PlaybackController,
    private val playback: PlaybackCoordinator,
    private val library: LibraryRepository,
    history: ListeningHistory,
    account: aaravgupta.cisum.data.remote.account.CisumAccount,
) : ViewModel() {
    val user = account.user
    val nowPlaying = repository.nowPlaying
    val playbackState = controller.playbackState
    val expandRequests = playback.expandRequests

    init {
        // Like iOS, the mini player comes back with the last song played once history has loaded.
        viewModelScope.launch {
            val last = history.entries.first { it.isNotEmpty() }.first()
            if (repository.nowPlaying.value == null) repository.setNowPlaying(last)
        }
    }

    /** iOS's `playbackCommands` environment, for the track rows' menus. */
    val commands = object : aaravgupta.cisum.ui.components.PlaybackCommands {
        override fun playNext(track: aaravgupta.cisum.data.model.Track) = playback.enqueue(track, next = true)
        override fun addToQueue(track: aaravgupta.cisum.data.model.Track) = playback.enqueue(track, next = false)
    }

    val sharedPlaylist = MutableStateFlow<SharedPlaylist?>(null)
    /** A link could not be read. */
    val linkFailed = MutableStateFlow(false)
    private val imported = Channel<Unit>(Channel.CONFLATED)
    /** A shared playlist has landed in the Library. */
    val showLibrary = imported.receiveAsFlow()

    /** cisum.openLink: a song plays, a playlist asks first. */
    fun openLink(url: String) {
        viewModelScope.launch {
            val link = runCatching { JSONObject(SwiftBridge.call("link.open", "url" to url)) }.getOrElse {
                linkFailed.value = true
                return@launch
            }
            when (link.getString("kind")) {
                "song" -> playback.play(link.getJSONObject("ref").refToTrack())
                "playlist" -> sharedPlaylist.value = SharedPlaylist(url, link.getString("title"), link.getString("message"))
            }
        }
    }

    fun importShared(playlist: SharedPlaylist) {
        sharedPlaylist.value = null
        viewModelScope.launch {
            runCatching { SwiftBridge.call("link.import", "url" to playlist.url) }
                .onSuccess { library.refresh(); imported.trySend(Unit) }
                .onFailure { sharedPlaylist.value = playlist.copy(failed = true) }
        }
    }

    fun togglePlayPause() = controller.togglePlayPause(repository.nowPlaying.value)
    fun skipToNext() = controller.skipToNext()
    fun skipToPrevious() = controller.skipToPrevious()
}
