package aaravgupta.cisum.ui.screens.home

import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.repository.ListeningHistory
import aaravgupta.cisum.perf.Perf
import aaravgupta.cisum.playback.PlaybackCoordinator
import aaravgupta.cisum.swift.SwiftBridge
import android.util.Log
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject

/**
 * Home, drawn from Swift's `HomeViewModel` (Modules/Features/Home/HomeCore) over `home.*`: the
 * same charts, YouTube Music sections, main feed, cache and paging iOS runs. Kotlin keeps only
 * "Jump Back In" (listening history moves to Swift with the models, phase 3).
 */
@HiltViewModel
class HomeViewModel @Inject constructor(
    history: ListeningHistory,
    private val playback: PlaybackCoordinator,
    settings: aaravgupta.cisum.data.settings.AppSettings,
) : ViewModel() {
    /** "Jump Back In": the last 15 plays. */
    val jumpBackIn = history.entries.map { it.take(15) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    /** One HomeFeedItemWithDisplay. [track] is set for songs and videos. */
    data class Entry(
        val key: String,
        val kind: String,
        val id: String,
        val title: String,
        val subtitle: String,
        val artworkUrl: String?,
        val duration: String,
        val isExplicit: Boolean,
        val track: Track?,
    )

    data class UiState(
        val moreLikeTitle: String? = null,
        val moreLike: List<Entry> = emptyList(),
        val topSongs: List<Entry> = emptyList(),
        val trending: List<Entry> = emptyList(),
        val items: List<Entry> = emptyList(),
        val isLoading: Boolean = true,
        val isLoadingMore: Boolean = false,
        val errorMessage: String? = null,
        val footerMessage: String? = null,
        val canLoadMore: Boolean = false,
    )

    private val state = MutableStateFlow(UiState())
    val uiState: StateFlow<UiState> = state.asStateFlow()
    private var loadMoreJob: Job? = null

    init {
        viewModelScope.launch { send("load").join(); send("freshen") }
        viewModelScope.launch {
            settings.settings.map { it.regionOverride }.distinctUntilChanged().drop(1).collect { refresh() }
        }
    }

    /** HomeView's `.task` on coming back: Swift rebuilds the feed if the user has played something new. */
    fun freshen() { if (!state.value.isLoading) send("freshen") }

    fun refresh() {
        state.value = state.value.copy(isLoading = true, errorMessage = null)
        send("refresh")
    }

    /**
     * HomeView's `.onAppear { loadMoreIfNeeded }`. Swift decides; this only skips the bridge
     * call for rows nowhere near the end (Swift's threshold is 8) or while a page is loading.
     */
    fun onItemAppear(entry: Entry) {
        val s = state.value
        if (!s.canLoadMore || loadMoreJob?.isActive == true) return
        if (s.items.indexOfFirst { it.key == entry.key } < s.items.size - 8) return
        state.value = s.copy(isLoadingMore = true)
        loadMoreJob = send("loadMore", "key" to entry.key)
    }

    /** HomeView.playItem: songs and videos replace the queue with just themselves. */
    fun play(entry: Entry) { entry.track?.let { playback.play(it) } }

    fun play(track: Track, section: List<Track>) = playback.play(track, section)

    private fun send(op: String, vararg args: Pair<String, Any?>) = viewModelScope.launch {
        // Parsed off the main thread: a signed-in feed is large enough to block input for 5 s (ANR).
        runCatching { SwiftBridge.call("home.$op", *args).let { kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { parse(JSONObject(it)) } } }
            .onSuccess { state.value = it }
            .onFailure {
                Log.w(Perf.TAG, "home.$op failed: ${it.message}")
                state.value = state.value.copy(isLoading = false, isLoadingMore = false,
                    errorMessage = state.value.errorMessage ?: it.message)
            }
    }

    private fun parse(o: JSONObject) = UiState(
        moreLikeTitle = o.str("moreLikeTitle"),
        moreLike = o.entries("moreLike"),
        topSongs = o.entries("topSongs"),
        trending = o.entries("trending"),
        items = o.entries("items"),
        isLoading = o.optBoolean("isLoading"),
        isLoadingMore = o.optBoolean("isLoadingMore"),
        errorMessage = o.str("errorMessage"),
        footerMessage = o.str("footerMessage"),
        canLoadMore = o.optBoolean("canLoadMore"),
    )

    private fun JSONObject.str(k: String) = if (isNull(k)) null else optString(k)

    private fun JSONObject.entries(k: String): List<Entry> {
        val a = optJSONArray(k) ?: JSONArray()
        return (0 until a.length()).map { i ->
            val e = a.getJSONObject(i)
            val artwork = e.str("artworkURL")
            Entry(
                key = e.getString("key"),
                kind = e.optString("kind"),
                id = e.optString("id"),
                title = e.optString("title"),
                subtitle = e.optString("subtitle"),
                artworkUrl = artwork,
                duration = e.optString("duration"),
                isExplicit = e.optBoolean("isExplicit"),
                track = e.optJSONObject("play")?.let { p ->
                    Track(
                        id = p.getString("videoId"),
                        title = p.optString("title"),
                        artist = p.optString("artist"),
                        artworkUrl = p.str("artworkURL") ?: artwork,
                        durationMs = (p.optDouble("durationSeconds", 0.0) * 1000).toLong(),
                        streamUrl = "",
                        isExplicit = e.optBoolean("isExplicit"),
                        sourceID = p.str("sourceID"), // "spotify": the resolver finds the stream
                    )
                },
            )
        }
    }
}
