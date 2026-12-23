package aaravgupta.cisum.data.repository

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.di.ApplicationScope
import aaravgupta.cisum.service.refToTrack
import aaravgupta.cisum.service.toRef
import aaravgupta.cisum.swift.SwiftBridge
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import javax.inject.Inject
import javax.inject.Singleton

/** A Library row: LibraryIndex.Song, or a playlist's row. [track] is null when no service has it. */
data class LibrarySong(
    val id: String,
    val title: String,
    val artist: String,
    val album: String?,
    val artworkUrl: String?,
    val durationMs: Long,
    val isExplicit: Boolean,
    val fingerprint: String,
    /** Seconds since 2001 (Swift's Date encoding); only compared. */
    val addedAt: Double,
    val track: Track?,
)

data class LibraryAlbum(val id: String, val title: String, val artist: String, val artworkUrl: String?, val songs: List<LibrarySong>)
data class LibraryArtist(val id: String, val name: String, val artworkUrl: String?, val songs: List<LibrarySong>, val albums: List<LibraryAlbum>)
data class LibraryPlaylist(
    val id: String,
    val title: String,
    val artworkUrl: String?,
    /** PlaylistSource raw value: local, shared, spotify, youtube, … */
    val source: String,
    val itemCount: Int,
    val importedAt: Double,
    val sourceID: String? = null,
)

data class LibraryState(
    val playlists: List<LibraryPlaylist> = emptyList(),
    val songs: List<LibrarySong> = emptyList(),
    val albums: List<LibraryAlbum> = emptyList(),
    val artists: List<LibraryArtist> = emptyList(),
) {
    val saved get() = playlists.firstOrNull { it.id == SAVED_ID }
    /** Every playlist but Saved, which has its own row. */
    val userPlaylists get() = playlists.filter { it.id != SAVED_ID }

    companion object { const val SAVED_ID = "cisum.saved" }
}

/**
 * The Library, kept by Swift (`library.*`): playlists in SQLite behind iOS's `PlaylistStoring`, and
 * the songs, albums and artists `LibraryIndex` works out from them. Every change refreshes [state].
 */
@Singleton
class LibraryRepository @Inject constructor(@ApplicationScope private val scope: CoroutineScope) {
    private val _state = MutableStateFlow(LibraryState())
    val state: StateFlow<LibraryState> = _state.asStateFlow()

    init { scope.launch { refresh() } }

    suspend fun refresh() {
        runCatching { JSONObject(SwiftBridge.call("library.state")) }.onSuccess { o ->
            _state.value = LibraryState(
                playlists = o.getJSONArray("playlists").objects().map { p ->
                    LibraryPlaylist(
                        id = p.getString("playlistID"),
                        title = p.optString("title"),
                        artworkUrl = p.optString("artworkURLString").ifEmpty { null },
                        source = p.optString("sourceProvider", "unknown"),
                        itemCount = p.optInt("itemCount"),
                        importedAt = p.optDouble("importedAt", 0.0),
                        sourceID = p.optString("sourcePlaylistID").ifEmpty { null },
                    )
                },
                songs = o.getJSONArray("songs").songs(),
                albums = o.getJSONArray("albums").objects().map { it.album() },
                artists = o.getJSONArray("artists").objects().map { a ->
                    LibraryArtist(
                        a.getString("id"), a.optString("name"), a.optString("artworkURL").ifEmpty { null },
                        a.getJSONArray("songs").songs(), a.getJSONArray("albums").objects().map { it.album() },
                    )
                },
            )
        }
    }

    suspend fun items(playlistID: String): List<LibrarySong> =
        runCatching { JSONArray(SwiftBridge.call("library.items", "playlistID" to playlistID)).songs() }.getOrDefault(emptyList())

    suspend fun isSaved(track: Track): Boolean =
        runCatching { JSONObject(SwiftBridge.call("library.isSaved", *track.args())).optBoolean("saved") }.getOrDefault(false)

    /** Saves the song, or unsaves it. Returns whether it is saved now. */
    suspend fun toggleSaved(track: Track): Boolean {
        val saved = runCatching { JSONObject(SwiftBridge.call("library.toggleSaved", *track.args())).optBoolean("saved") }.getOrDefault(false)
        refresh()
        return saved
    }

    suspend fun add(track: Track, playlistID: String) = change("library.add", *track.args(), "playlistID" to playlistID)
    suspend fun remove(fingerprint: String, playlistID: String) = change("library.remove", "fingerprint" to fingerprint, "playlistID" to playlistID)
    suspend fun rename(playlistID: String, title: String) = change("library.rename", "playlistID" to playlistID, "title" to title)
    suspend fun delete(playlistID: String) = change("library.delete", "playlistID" to playlistID)

    /** Creates an empty playlist; returns its id. */
    suspend fun create(title: String): String? {
        val id = runCatching { JSONObject(SwiftBridge.call("library.create", "title" to title)).getString("id") }.getOrNull()
        refresh()
        return id
    }

    private suspend fun change(method: String, vararg args: Pair<String, Any?>) {
        runCatching { SwiftBridge.call(method, *args) }
        refresh()
    }

    private fun Track.args() = arrayOf("ref" to toRef(), "isExplicit" to isExplicit)
}

private fun JSONArray.objects() = (0 until length()).map { getJSONObject(it) }

private fun JSONArray.songs() = objects().map { s ->
    LibrarySong(
        id = s.getString("id"),
        title = s.optString("title"),
        artist = s.optString("artist"),
        album = s.optString("album").ifEmpty { null },
        artworkUrl = s.optString("artworkURL").ifEmpty { null },
        durationMs = (s.optDouble("durationSeconds", 0.0) * 1000).toLong(),
        isExplicit = s.optBoolean("isExplicit"),
        fingerprint = s.optString("fingerprint"),
        addedAt = s.optDouble("addedAt", 0.0),
        track = s.optJSONObject("ref")?.refToTrack()?.copy(isExplicit = s.optBoolean("isExplicit")),
    )
}

private fun JSONObject.album() = LibraryAlbum(
    getString("id"), optString("title"), optString("artist"), optString("artworkURL").ifEmpty { null },
    getJSONArray("songs").songs(),
)
