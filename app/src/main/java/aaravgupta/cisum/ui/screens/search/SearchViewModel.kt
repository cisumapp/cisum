package aaravgupta.cisum.ui.screens.search

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.remote.swift.MusicArtist
import aaravgupta.cisum.data.remote.swift.MusicPlaylist
import aaravgupta.cisum.data.repository.CatalogRepository
import aaravgupta.cisum.playback.PlaybackCoordinator
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

/**
 * SearchViewModel.swift: one federated search (Spotify, YouTube Music, YouTube, Apple Music) run
 * and ranked by Swift's SearchCore over `search.federated`, debounced as the user types, plus
 * recent searches. The results list's choices (named artist, artist bubbles, playlist shelf)
 * come from Swift too.
 */
@HiltViewModel
class SearchViewModel @Inject constructor(
    private val catalog: CatalogRepository,
    private val playback: PlaybackCoordinator,
    private val settings: aaravgupta.cisum.data.settings.AppSettings,
    private val library: aaravgupta.cisum.data.repository.LibraryRepository,
) : ViewModel(), aaravgupta.cisum.ui.components.TrackActions {
    /** The Library, for "In Your Library" and the song rows' Save / Add to Playlist. */
    override val libraryState = library.state

    /** SearchResultsList.libraryMatches: the user's songs whose title, artist or album has the query. */
    fun libraryMatches(query: String): List<aaravgupta.cisum.data.repository.LibrarySong> {
        val q = query.trim().ifEmpty { return emptyList() }
        return libraryState.value.songs.filter {
            it.title.contains(q, ignoreCase = true) || it.artist.contains(q, ignoreCase = true) || it.album?.contains(q, ignoreCase = true) == true
        }
    }

    /** Library songs play as a queue, like the Library's own song lists. */
    override fun play(tracks: List<Track>, start: Int) {
        val list = tracks.ifEmpty { return }
        playback.play(list.getOrElse(start) { list.first() }, list)
    }

    fun playLibrary(songs: List<aaravgupta.cisum.data.repository.LibrarySong>, from: Int) {
        val tracks = songs.mapNotNull { it.track }.ifEmpty { return }
        playback.play(songs.getOrNull(from)?.track ?: tracks.first(), tracks)
    }

    override suspend fun isSaved(track: Track) = library.isSaved(track)
    override suspend fun toggleSaved(track: Track) = library.toggleSaved(track)
    override fun addToPlaylist(track: Track, playlistID: String) { viewModelScope.launch { library.add(track, playlistID) } }
    override fun createAndAdd(track: Track, name: String) { viewModelScope.launch { library.create(name)?.let { library.add(track, it) } } }

    /** A playlist's songs, copied into a new Library playlist. */
    fun addToLibrary(title: String, tracks: List<Track>) {
        viewModelScope.launch { library.create(title)?.let { id -> tracks.forEach { library.add(it, id) } } }
    }

    private var lastCompleted: String? = null
    private var running: String? = null

    /**
     * Plays a result with the other song results queued after it. Spotify and Apple Music songs
     * are matched to YouTube Music when the player reaches them, as iOS's resolver does.
     */
    fun play(track: Track) {
        val songs = (_state.value as? State.Success)?.songs.orEmpty()
        playback.play(track, if (songs.any { it.id == track.id }) songs else listOf(track))
    }

    sealed interface State {
        data object Idle : State
        data object Loading : State
        data class Error(val message: String) : State
        data class Success(
            val songs: List<Track>,
            val artists: List<MusicArtist>,
            val playlists: List<MusicPlaylist>,
            /** The artist the query names, who heads the results, and their songs. */
            val topArtist: MusicArtist? = null,
            val topArtistSongs: List<Track> = emptyList(),
        ) : State
    }

    private val _query = MutableStateFlow("")
    val query: StateFlow<String> = _query.asStateFlow()
    private val _state = MutableStateFlow<State>(State.Idle)
    val state: StateFlow<State> = _state.asStateFlow()
    /** Recent searches from Swift's search history (`search.*`), ranked as iOS ranks them. */
    private val _recent = MutableStateFlow<List<String>>(emptyList())
    val recentSearches: StateFlow<List<String>> = _recent.asStateFlow()

    init {
        viewModelScope.launch {
            // The list AppSettings used to keep, moved into Swift's store once, oldest first.
            val legacy = settings.settings.value.recentSearches
            if (legacy.isNotEmpty()) {
                legacy.asReversed().forEach { history("search.record", "query" to it) }
                settings.update { it.copy(recentSearches = emptyList()) }
            }
            refreshRecent()
        }
    }

    private suspend fun history(method: String, vararg args: Pair<String, Any?>) =
        runCatching { aaravgupta.cisum.swift.SwiftBridge.call(method, *args) }.getOrNull()

    /** SearchViewModel.swift: the 15 top entries when the field is empty. */
    private suspend fun refreshRecent() {
        history("search.top", "prefix" to "", "limit" to 15)?.let { json ->
            val a = org.json.JSONArray(json)
            _recent.value = (0 until a.length()).map { a.getString(it) }
        }
    }
    private val _suggestions = MutableStateFlow<List<String>>(emptyList())
    val suggestions: StateFlow<List<String>> = _suggestions.asStateFlow()

    private var job: Job? = null
    private var suggestionJob: Job? = null

    fun onQueryChange(text: String) {
        _query.value = text
        job?.cancel()
        suggestionJob?.cancel()
        if (text.isBlank()) { _state.value = State.Idle; _suggestions.value = emptyList(); return }
        // performDebouncedSearch: suggestions after 0.4 s, the search after 0.6 s.
        suggestionJob = viewModelScope.launch {
            delay(400)
            _suggestions.value = runCatching { catalog.suggestions(text) }.getOrDefault(emptyList())
        }
        job = viewModelScope.launch {
            delay(600)
            run(text)
        }
    }

    fun submit(text: String = _query.value) {
        if (text.isBlank()) return
        _query.value = text
        suggestionJob?.cancel()
        _suggestions.value = emptyList()
        // A pasted link is opened, not remembered as a search.
        if ("://" !in text) viewModelScope.launch { history("search.record", "query" to text); refreshRecent() }
        // SearchViewModel.executeSearch: the query that already completed is not searched again.
        if (_state.value is State.Success && text == lastCompleted) return
        if (job?.isActive == true && text == running) return // already searching it
        job?.cancel()
        job = viewModelScope.launch { run(text) }
    }

    fun removeRecent(text: String) { viewModelScope.launch { history("search.remove", "query" to text); refreshRecent() } }

    fun clear() { job?.cancel(); suggestionJob?.cancel(); _query.value = ""; _suggestions.value = emptyList(); _state.value = State.Idle }

    private val links = kotlinx.coroutines.channels.Channel<String>(kotlinx.coroutines.channels.Channel.CONFLATED)
    /** The query was a playlist's link: the shell asks about adding it. */
    val playlistLink = links.receiveAsFlow()

    private suspend fun run(text: String) {
        _state.value = State.Loading
        lastCompleted = null
        running = text
        _state.value = runCatching { org.json.JSONObject(aaravgupta.cisum.swift.SwiftBridge.call("search.federated", "query" to text)) }
            .fold(
                onSuccess = { page ->
                    if (page.optBoolean("opensPlaylist")) { clear(); links.trySend(text); return }
                    page.optString("errorMessage").takeIf { it.isNotEmpty() && it != "null" }?.let { return@fold State.Error(it) }
                    fun rows(k: String) = page.optJSONArray(k)?.let { a -> (0 until a.length()).map { a.getJSONObject(it) } }.orEmpty()
                    val songs = rows("songs")
                    State.Success(
                        songs = songs.mapNotNull { it.toTrack() },
                        artists = rows("artists").map { it.toArtist() },
                        playlists = rows("playlists").map { MusicPlaylist(it.optString("browseId"), it.optString("title"), it.optString("artist").ifEmpty { null }, it.str("artworkURL")) },
                        topArtist = page.optJSONObject("topArtist")?.toArtist(),
                        topArtistSongs = rows("topArtistSongs").mapNotNull { it.toTrack() },
                    )
                },
                onFailure = { State.Error(it.message ?: "Search failed") },
            )
        if (_state.value is State.Success) lastCompleted = text
    }
}

private fun org.json.JSONObject.str(k: String) = optString(k).takeIf { it.isNotEmpty() && it != "null" }

private fun org.json.JSONObject.toArtist() =
    MusicArtist(optString("browseId"), optString("title"), str("artworkURL"), optString("subtitle").takeIf { it != "Artist" })

/** A song row: its PlayableRef's id, subtitle split into artist and album as iOS shows it. */
private fun org.json.JSONObject.toTrack(): Track? {
    val ref = optJSONObject("ref") ?: return null
    val subtitle = optString("subtitle")
    return Track(
        id = ref.getString("sourceTrackID"),
        title = optString("title"),
        artist = optString("artist"),
        artworkUrl = str("artworkURL"),
        durationMs = (ref.optDouble("durationSeconds", 0.0) * 1000).toLong(),
        streamUrl = "",
        album = ref.str("album") ?: subtitle.substringAfter(" • ", "").ifEmpty { null },
        isExplicit = optBoolean("isExplicit"),
        sourceID = ref.optString("sourceID").takeIf { it != "youtube" && it != "youtube_music" },
    )
}
