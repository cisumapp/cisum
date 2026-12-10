package aaravgupta.cisum.data.lyrics

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.swift.SwiftBridge
import org.json.JSONObject

/** LyricsKit's TimedLyricLine: a line and when it starts, in seconds. */
data class LyricLine(val timestamp: Double, val text: String)

/** PlayerViewModel's LyricsState. */
sealed interface LyricsState {
    data object Idle : LyricsState
    data object Loading : LyricsState
    data class Synced(val lines: List<LyricLine>) : LyricsState
    data class Plain(val text: String) : LyricsState
    data class Unavailable(val message: String) : LyricsState
}

object Lyrics {
    /** LRCLIB through LyricsKit (`lyrics.best`): synced lines first, then plain text, as iOS applies them. */
    suspend fun load(track: Track): LyricsState {
        val record = runCatching {
            SwiftBridge.lyrics(
                track = track.title,
                artist = track.artist.substringBefore(", "),
                album = track.album,
                durationSeconds = (track.durationMs / 1000).toInt().takeIf { it > 0 },
            )
        }.getOrElse { return LyricsState.Unavailable("Lyrics are not available.") }
        val synced = record?.str("syncedLyrics")?.let(::parseLrc).orEmpty()
        val plain = record?.str("plainLyrics")
        return when {
            synced.isNotEmpty() -> LyricsState.Synced(synced)
            !plain.isNullOrBlank() -> LyricsState.Plain(plain)
            else -> LyricsState.Unavailable("No lyrics found for this track.")
        }
    }

    private val stamp = Regex("""\[(\d{1,3}):(\d{1,2}(?:\.\d+)?)]""")

    /**
     * LyricsKit's `ParsedLyrics.parse`: every `[mm:ss.xx]` on a line gives that line's text a start,
     * sorted by time, ties kept in file order.
     * ponytail: ported rather than bridged; it is twenty lines. A `lyrics.parsed` bridge call would
     * return iOS's own lines if the two ever drift.
     */
    fun parseLrc(lrc: String): List<LyricLine> = lrc.lineSequence().flatMap { raw ->
        val matches = stamp.findAll(raw).toList()
        if (matches.isEmpty()) return@flatMap emptySequence()
        val text = raw.substring(matches.last().range.last + 1).trim()
        matches.asSequence().map { m -> LyricLine(m.groupValues[1].toDouble() * 60 + m.groupValues[2].toDouble(), text) }
    }.sortedBy { it.timestamp }.toList() // sortedBy is stable: equal times keep file order.

    /**
     * SyncedLyricsView's `estimatedSyllables` (after vitrine's karaoke estimate): word timing for a
     * line that only has a start. 350 ms + 75 ms a letter, at least 60 % of the gap to the next line
     * but never more than 1.8× the estimate or the gap. Each word's share is its letters + 2.
     */
    fun estimatedWords(text: String, start: Double, gap: Double): List<Triple<String, Double, Double>> {
        val words = text.split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (words.isEmpty()) return emptyList()
        val letters = words.map { w -> w.count { it.isLetterOrDigit() } }
        val total = letters.sum()
        val weight = (total + 2 * words.size).toDouble()
        val estimate = 0.35 + 0.075 * total
        val sung = if (gap > 0) minOf(maxOf(gap * 0.6, estimate), estimate * 1.8, gap) else estimate
        var at = start
        return words.mapIndexed { i, w ->
            val end = at + sung * (letters[i] + 2) / weight
            Triple(w, at, end).also { at = end }
        }
    }

    private fun JSONObject.str(key: String) = optString(key).takeIf { it.isNotEmpty() && it != "null" }
}
