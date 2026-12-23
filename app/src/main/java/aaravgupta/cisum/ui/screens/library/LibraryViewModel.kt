package aaravgupta.cisum.ui.screens.library

import aaravgupta.cisum.data.repository.LibraryRepository
import aaravgupta.cisum.data.repository.LibrarySong
import aaravgupta.cisum.playback.PlaybackCoordinator
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.remote.spotify.SpotifySession
import aaravgupta.cisum.data.repository.LibraryPlaylist
import aaravgupta.cisum.ui.components.TrackActions
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.launch
import javax.inject.Inject

const val LIKED_SONGS_ID = "spotify:collection:tracks"

/** The Library's state and actions: LibraryView, LibraryCollections and PlaylistDetail on iOS. */
@HiltViewModel
class LibraryViewModel @Inject constructor(
    private val library: LibraryRepository,
    private val playback: PlaybackCoordinator,
    private val spotify: aaravgupta.cisum.data.remote.spotify.SpotifySession,
    private val settings: aaravgupta.cisum.data.settings.AppSettings,
) : ViewModel(), TrackActions {
    val state = library.state
    val settingsState = settings.settings
    val spotifyAccount = spotify.account

    override val libraryState = library.state
    override suspend fun isSaved(track: Track) = library.isSaved(track)
    override suspend fun toggleSaved(track: Track) = library.toggleSaved(track)
    override fun addToPlaylist(track: Track, playlistID: String) { viewModelScope.launch { library.add(track, playlistID) } }
    override fun createAndAdd(track: Track, name: String) { viewModelScope.launch { library.create(name)?.let { library.add(track, it) } } }
    override fun play(tracks: List<Track>, start: Int) { tracks.getOrNull(start)?.let { playback.play(it, tracks) } }

    private val _syncingLiked = kotlinx.coroutines.flow.MutableStateFlow(false)
    val syncingLiked: kotlinx.coroutines.flow.StateFlow<Boolean> = _syncingLiked
    val error = kotlinx.coroutines.flow.MutableStateFlow<String?>(null)

    init { viewModelScope.launch { if (spotify.account.value == null) runCatching { spotify.refresh() } } }

    /** LibraryView.openLikedSongs: imports Spotify's Liked Songs, then opens them. */
    fun openLikedSongs(then: (String) -> Unit) {
        if (_syncingLiked.value) return
        _syncingLiked.value = true
        viewModelScope.launch {
            runCatching { spotify.importPlaylist(SpotifySession.Playlist(LIKED_SONGS_ID, "Liked Songs", null, null, null)) }
                .onSuccess { library.refresh(); then(it) }
                .onFailure { android.util.Log.e("cisum", "liked songs import failed", it); error.value = "Couldn't import your Spotify Liked Songs. Check that Spotify is connected." }
            _syncingLiked.value = false
        }
    }

    /** LibraryActions.reimport: fetches a Spotify playlist again into the same Library playlist. */
    fun reimport(p: LibraryPlaylist) {
        val id = p.sourceID ?: return
        viewModelScope.launch {
            runCatching { spotify.importPlaylist(SpotifySession.Playlist(id, p.title, null, p.artworkUrl, null)) }
                .onFailure { error.value = "Couldn't import “${p.title}” again. Check that Spotify is connected." }
            library.refresh()
        }
    }

    suspend fun items(playlistID: String) = library.items(playlistID)

    fun create(title: String, then: (String) -> Unit = {}) {
        val name = title.trim().ifEmpty { return }
        viewModelScope.launch { library.create(name)?.let(then) }
    }

    /** Saves a playlist that is not in the Library, its tracks in order. */
    fun addToLibrary(title: String, tracks: List<Track>) = viewModelScope.launch {
        library.create(title)?.let { id -> tracks.forEach { library.add(it, id) } }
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
