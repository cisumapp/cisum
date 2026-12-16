package aaravgupta.cisum.data.remote.spotify

import aaravgupta.cisum.swift.SwiftBridge
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.json.JSONArray
import org.json.JSONObject

/**
 * SpotifySessionCoordinator over the Swift bridge (`spotify.session.*`, `spotify.library.*`).
 * The login WebView hands over the `sp_dc` cookies; Swift keeps them and mints tokens.
 */
class SpotifySession {
    data class Playlist(val id: String, val title: String, val owner: String?, val artworkUrl: String?, val trackCount: Int?)
    data class Track(val id: String, val title: String, val artist: String, val album: String?, val isrc: String?, val durationMs: Long, val artworkUrl: String?, val explicit: Boolean)

    /** The account's display name while connected (iOS's `accountDescriptor`), else null. */
    private val mutableAccount = MutableStateFlow<String?>(null)
    val account: StateFlow<String?> = mutableAccount.asStateFlow()

    suspend fun signIn(spDc: String, spKey: String?, spT: String?) =
        update(SwiftBridge.call("spotify.session.signIn", "spDc" to spDc, "spKey" to spKey.orEmpty(), "spT" to spT.orEmpty()))

    suspend fun refresh() = update(SwiftBridge.call("spotify.session.status"))

    suspend fun signOut() = update(SwiftBridge.call("spotify.session.signOut"))

    suspend fun playlists(): List<Playlist> = JSONArray(SwiftBridge.call("spotify.library.playlists")).objects().map {
        Playlist(it.getString("id"), it.getString("title"), it.str("owner"), it.str("artworkUrl"), it.optInt("trackCount", -1).takeIf { n -> n >= 0 })
    }

    suspend fun tracks(playlistId: String): List<Track> = JSONArray(SwiftBridge.call("spotify.library.tracks", "id" to playlistId)).objects().map {
        Track(it.getString("id"), it.getString("title"), it.getString("artist"), it.str("album"), it.str("isrc"), it.getLong("durationMs"), it.str("artworkUrl"), it.optBoolean("explicit"))
    }

    /** Imports one playlist (or Liked Songs) into the Library, as iOS's ImportDownloadManager does; its Library id. */
    suspend fun importPlaylist(p: Playlist): String =
        JSONObject(SwiftBridge.call("spotify.library.import", "id" to p.id, "title" to p.title, "owner" to p.owner.orEmpty(), "artworkUrl" to p.artworkUrl.orEmpty())).getString("id")

    private fun update(reply: String) = JSONObject(reply).let { mutableAccount.value = if (it.getBoolean("connected")) it.optString("name", "Connected") else null }

    private fun JSONArray.objects() = (0 until length()).map { getJSONObject(it) }
    private fun JSONObject.str(k: String) = if (isNull(k)) null else optString(k).ifEmpty { null }
}
