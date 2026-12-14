package aaravgupta.cisum.data.repository

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.di.ApplicationScope
import aaravgupta.cisum.service.refToTrack
import aaravgupta.cisum.service.toRef
import aaravgupta.cisum.swift.SwiftBridge
import android.content.Context
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.json.JSONArray
import java.io.File
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Listening history, kept by Swift (`listen.*`, `history.*`: SQLite behind iOS's
 * `ListeningHistoryStoring`). A play is counted the way iOS's PlayerViewModel counts it: the
 * seconds actually heard, from playhead ticks, recorded when the next play begins.
 * [entries] is Home's "Jump Back In": the newest 15 distinct recordings.
 */
@Singleton
class ListeningHistory @Inject constructor(
    @ApplicationContext context: Context,
    @ApplicationScope private val scope: CoroutineScope,
) {
    private val legacyFile = File(context.filesDir, "listening_history.json")
    private val state = MutableStateFlow<List<Track>>(emptyList())
    val entries: StateFlow<List<Track>> = state.asStateFlow()
    /** Keeps begin / tick / finish in the order the player sent them. */
    private val order = Mutex()

    init {
        scope.launch {
            importLegacy()
            refresh()
        }
    }

    /** A new play started: the one before it is recorded if it was heard for a second or more. */
    fun begin(track: Track) = send("listen.begin", "ref" to track.toRef()) { refresh() }

    fun tick(positionSeconds: Double, isPlaying: Boolean) =
        send("listen.tick", "seconds" to positionSeconds, "playing" to isPlaying)

    private fun send(method: String, vararg args: Pair<String, Any?>, then: suspend () -> Unit = {}) = scope.launch {
        order.withLock { runCatching { SwiftBridge.call(method, *args) } }
        then()
    }

    private suspend fun refresh() {
        runCatching { JSONArray(SwiftBridge.call("history.jumpBackIn")) }.onSuccess { a ->
            state.value = (0 until a.length()).map { a.getJSONObject(it).refToTrack() }
        }
    }

    /** The JSON file this class used to write, moved into Swift's store once. */
    private suspend fun importLegacy() {
        if (!legacyFile.exists()) return
        val refs = runCatching {
            val a = JSONArray(legacyFile.readText())
            JSONArray((0 until a.length()).map { i ->
                val o = a.getJSONObject(i)
                Track(o.getString("id"), o.optString("title"), o.optString("artist"), o.optString("artworkUrl").takeIf { it.isNotEmpty() && it != "null" },
                    o.optLong("durationMs"), "", o.optString("album").takeIf { it.isNotEmpty() && it != "null" }).toRef()
            })
        }.getOrNull()
        if (refs == null || runCatching { SwiftBridge.call("history.import", "refs" to refs) }.isSuccess) legacyFile.delete()
    }
}
