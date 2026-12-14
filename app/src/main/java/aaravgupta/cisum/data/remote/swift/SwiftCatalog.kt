package aaravgupta.cisum.data.remote.swift

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.swift.SwiftBridge
import org.json.JSONArray
import org.json.JSONObject

/** Typed Kotlin view of the Swift SDK calls the screens use. Models mirror YouTubeSDK's. */
data class ChartItem(
    val id: String,
    val title: String,
    val subtitle: String,
    val rank: String,
    val thumbnailUrl: String?,
    val type: String, // song | video | artist
)

data class MusicArtist(val id: String, val name: String, val thumbnailUrl: String?, val subtitle: String?)
data class MusicPlaylist(val id: String, val title: String, val author: String?, val thumbnailUrl: String?)

object SwiftCatalog {
    suspend fun searchSongs(query: String): List<Track> =
        SwiftBridge.call("youtube.searchSongs", "query" to query).toArray().objects().map { it.toTrack() }

    suspend fun search(query: String): List<Track> =
        SwiftBridge.youtubeSearch(query).objects().map { it.toTrack() }

    suspend fun searchArtists(query: String): List<MusicArtist> =
        SwiftBridge.call("youtube.searchArtists", "query" to query).toArray().objects().map {
            MusicArtist(it.getString("id"), it.optString("name"), it.str("thumbnailURL"), it.str("subscriberCount"))
        }

    suspend fun searchPlaylists(query: String): List<MusicPlaylist> =
        SwiftBridge.call("youtube.searchPlaylists", "query" to query).toArray().objects().map {
            MusicPlaylist(it.getString("id"), it.optString("title"), it.str("author"), it.str("thumbnailURL"))
        }

    suspend fun suggestions(query: String): List<String> =
        SwiftBridge.call("youtube.suggestions", "query" to query).toArray().let { a -> (0 until a.length()).map { a.getString(it) } }

    /** kind: topSongs | topVideos | topArtists | trending */
    suspend fun charts(kind: String, country: String = "US"): List<ChartItem> =
        SwiftBridge.call("youtube.charts", "kind" to kind, "country" to country).toArray().objects().map {
            ChartItem(
                id = it.getString("id"),
                title = it.optString("title"),
                subtitle = it.optString("subtitle"),
                rank = it.optString("rank"),
                thumbnailUrl = it.str("thumbnailURL"),
                type = it.optString("type"),
            )
        }
}

/** Catalog.swift's values. [json] is the album as Swift sent it, passed back to fetch its tracks. */
data class CatalogAlbum(val title: String, val artist: String?, val year: String?, val artworkUrl: String?, val browseId: String?, val json: String)
data class CatalogPlaylist(val title: String, val owner: String?, val artworkUrl: String?, val browseId: String)
data class CatalogArtistSummary(val name: String, val photoUrl: String?, val audience: String?, val browseId: String)
data class CatalogArtist(
    val name: String,
    val browseId: String?,
    val about: String?,
    val photoUrl: String?,
    val audience: String?,
    val genre: String?,
    val topSongs: List<Track>,
    val albums: List<CatalogAlbum>,
    val singles: List<CatalogAlbum>,
    val videos: List<Track>,
    val playlists: List<CatalogPlaylist>,
    val similar: List<CatalogArtistSummary>,
)

/** `catalog.*`: iOS's Catalog actor (YouTube Music pages, iTunes discography). */
object CatalogPages {
    suspend fun artist(name: String, browseId: String?): CatalogArtist {
        val o = JSONObject(SwiftBridge.call("catalog.artist", "name" to name, "browseId" to browseId))
        fun albums(k: String) = o.optJSONArray(k).objects().map { it.toCatalogAlbum() }
        return CatalogArtist(
            name = o.optString("name", name),
            browseId = o.str("youtubeBrowseID"),
            about = o.str("about"),
            photoUrl = o.str("photoURL"),
            audience = o.str("audience"),
            genre = o.str("genre"),
            topSongs = o.optJSONArray("topSongs").objects().map { it.catalogTrack() },
            albums = albums("albums"),
            singles = albums("singles"),
            videos = o.optJSONArray("videos").objects().map { it.catalogTrack() },
            playlists = o.optJSONArray("playlists").objects().map {
                CatalogPlaylist(it.optString("title"), it.str("owner"), it.str("artworkURL"), it.getString("youtubeBrowseID"))
            },
            similar = o.optJSONArray("similar").objects().map {
                CatalogArtistSummary(it.optString("name"), it.str("photoURL"), it.str("audience"), it.getString("youtubeBrowseID"))
            },
        )
    }

    suspend fun playlistTracks(browseId: String): List<Track> =
        SwiftBridge.call("catalog.playlistTracks", "browseId" to browseId).toArray().objects().map { it.catalogTrack() }

    /**
     * An album's tracks. Rows from Apple's catalogue carry an iTunes id, which nothing on Android
     * plays yet; [playable] is false for them until PlaybackResolver is bridged (phase 5).
     */
    suspend fun albumTracks(albumJson: String): List<Pair<Track, Boolean>> =
        SwiftBridge.call("catalog.albumTracks", "album" to albumJson).toArray().objects().map {
            Track(
                id = it.getString("id"), title = it.optString("title"), artist = it.optString("artist"),
                artworkUrl = it.str("artworkURL"), durationMs = (it.optDouble("durationSeconds", 0.0) * 1000).toLong(),
                streamUrl = "", album = it.str("album"), isExplicit = it.optBoolean("isExplicit"),
            ) to (it.optString("sourceID") in setOf("youtube", "youtube_music"))
        }

    /** The JSON `catalog.albumTracks` takes for a YouTube Music album known only by its browse id. */
    fun albumJson(title: String, browseId: String) = JSONObject().put("title", title).put("youtubeBrowseID", browseId).toString()
}

private fun JSONObject.catalogTrack() = Track(
    id = getString("youtubeVideoID"),
    title = optString("title"),
    artist = optString("artist"),
    artworkUrl = str("artworkURL"),
    durationMs = (optDouble("durationSeconds", 0.0) * 1000).toLong(),
    streamUrl = "",
    album = str("album"),
    isExplicit = optBoolean("isExplicit"),
)

private fun JSONObject.toCatalogAlbum() = CatalogAlbum(
    title = optString("title"), artist = str("artist"), year = str("year"), artworkUrl = str("artworkURL"),
    browseId = str("youtubeBrowseID"), json = toString(),
)

private fun JSONArray?.objects() = this?.let { a -> (0 until a.length()).map { a.getJSONObject(it) } }.orEmpty()

fun ChartItem.toTrack() = Track(
    id = id, title = title, artist = subtitle, artworkUrl = thumbnailUrl, durationMs = 0, streamUrl = ""
)

/** A YouTubeMusicSong as JSON → Track. */
fun JSONObject.toTrack(): Track {
    val artists = optJSONArray("artists")
    return Track(
        id = getString("videoId"),
        title = optString("title"),
        artist = (0 until (artists?.length() ?: 0)).joinToString(", ") { artists!!.getString(it) },
        artworkUrl = str("thumbnailURL"),
        durationMs = (optDouble("duration", 0.0) * 1000).toLong(),
        streamUrl = "",
        album = str("album"),
        isExplicit = optBoolean("isExplicit"),
    )
}

private fun String.toArray() = JSONArray(this)
private fun JSONObject.str(key: String) = optString(key).takeIf { it.isNotEmpty() && it != "null" }
