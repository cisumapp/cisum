package aaravgupta.cisum.ui.screens.search

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.remote.swift.MusicArtist
import aaravgupta.cisum.data.remote.swift.MusicPlaylist
import aaravgupta.cisum.data.repository.CatalogRepository
import aaravgupta.cisum.data.remote.swift.SwiftCatalog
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
) : ViewModel() {
    /** Songs from Spotify or Apple Music: no source Android plays knows their id. */
    private var foreign = emptySet<String>()
    private var lastCompleted: String? = null
    private var running: String? = null

    /**
     * Plays a result with the other song results queued after it.
     * ponytail: a Spotify or Apple Music song plays the first YouTube Music match for its title and
     * artist, and such songs are left out of the queue; PlaybackResolver replaces this (phase 5).
     */
    fun play(track: Track) {
        val songs = (_state.value as? State.Success)?.songs.orEmpty()
        viewModelScope.launch {
            val start = if (track.id !in foreign) track else runCatching {
                SwiftCatalog.searchSongs("${track.title} ${track.artist}").firstOrNull()
            }.getOrNull()?.copy(title = track.title, artist = track.artist, artworkUrl = track.artworkUrl, album = track.album) ?: return@launch
            val after = songs.dropWhile { it.id != track.id }.drop(1).filter { it.id !in foreign }
            playback.play(start, listOf(start) + after)
        }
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
        if (text.isBlank()) { _state.value = State.Idle; _suggestions.value = emptyList(); return }
        // performDebouncedSearch: suggestions after 0.4 s, the search after 0.6 s.
        suggestionJob?.cancel()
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
        _suggestions.value = emptyList()
        viewModelScope.launch { history("search.record", "query" to text); refreshRecent() }
        // SearchViewModel.executeSearch: the query that already completed is not searched again.
        if (_state.value is State.Success && text == lastCompleted) return
        if (job?.isActive == true && text == running) return // already searching it
        job?.cancel()
        job = viewModelScope.launch { run(text) }
    }

    fun removeRecent(text: String) { viewModelScope.launch { history("search.remove", "query" to text); refreshRecent() } }

    fun clear() { job?.cancel(); _query.value = ""; _suggestions.value = emptyList(); _state.value = State.Idle }

    private suspend fun run(text: String) {
        _state.value = State.Loading
        lastCompleted = null
        running = text
        _state.value = runCatching { org.json.JSONObject(aaravgupta.cisum.swift.SwiftBridge.call("search.federated", "query" to text)) }
            .fold(
                onSuccess = { page ->
                    page.optString("errorMessage").takeIf { it.isNotEmpty() && it != "null" }?.let { return@fold State.Error(it) }
                    fun rows(k: String) = page.optJSONArray(k)?.let { a -> (0 until a.length()).map { a.getJSONObject(it) } }.orEmpty()
                    val songs = rows("songs")
                    foreign = songs.mapNotNull { it.optJSONObject("ref") }
                        .filter { it.optString("sourceID") !in setOf("youtube", "youtube_music") }
                        .map { it.getString("sourceTrackID") }.toSet()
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
    )
}
