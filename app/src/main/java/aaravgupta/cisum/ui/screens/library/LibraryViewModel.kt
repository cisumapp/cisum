package aaravgupta.cisum.ui.screens.library

import aaravgupta.cisum.data.repository.LibraryRepository
import aaravgupta.cisum.data.repository.LibrarySong
import aaravgupta.cisum.playback.PlaybackCoordinator
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.launch
import javax.inject.Inject

/** The Library's state and actions: LibraryView, LibraryCollections and PlaylistDetail on iOS. */
@HiltViewModel
class LibraryViewModel @Inject constructor(
    private val library: LibraryRepository,
    private val playback: PlaybackCoordinator,
) : ViewModel() {
    val state = library.state

    suspend fun items(playlistID: String) = library.items(playlistID)

    fun create(title: String, then: (String) -> Unit = {}) {
        val name = title.trim().ifEmpty { return }
        viewModelScope.launch { library.create(name)?.let(then) }
    }

    fun delete(playlistID: String) = viewModelScope.launch { library.delete(playlistID) }
    fun rename(playlistID: String, title: String) = viewModelScope.launch { library.rename(playlistID, title.trim()) }
    fun remove(song: LibrarySong, playlistID: String, then: () -> Unit = {}) =
        viewModelScope.launch { library.remove(song.fingerprint, playlistID); then() }

    /**
     * LibrarySongList.play: queues the songs that can play (a row no service has cannot), starting
     * from the tapped one.
     */
    fun play(songs: List<LibrarySong>, from: Int, shuffled: Boolean = false) {
        val tracks = songs.mapNotNull { it.track }.ifEmpty { return }
        val queue = if (shuffled) tracks.shuffled() else tracks
        val start = if (shuffled) queue.first() else songs.getOrNull(from)?.track ?: tracks.first()
        playback.play(start, queue)
    }
}
