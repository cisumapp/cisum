package aaravgupta.cisum.data.model

data class Track(
    val id: String,
    val title: String,
    val artist: String,
    val artworkUrl: String?,
    val durationMs: Long,
    val streamUrl: String,
    val album: String? = null,
    val isExplicit: Boolean = false,
    /** Set by playback resolution: "YouTube Music", "audio/mp4", "mp4a.40.2". */
    val sourceName: String? = null,
    val mimeType: String? = null,
    val codec: String? = null,
    /**
     * The `PlayableRef` service when it is not YouTube: "spotify", "apple_music". Such a track is
     * matched to a YouTube Music track when the player opens it (`match.youtube`).
     */
    val sourceID: String? = null,
)
