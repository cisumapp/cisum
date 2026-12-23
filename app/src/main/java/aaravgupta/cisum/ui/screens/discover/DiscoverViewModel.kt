package aaravgupta.cisum.ui.screens.discover

import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import aaravgupta.cisum.data.remote.swift.ChartItem
import aaravgupta.cisum.data.remote.swift.toTrack
import aaravgupta.cisum.data.repository.CatalogRepository
import aaravgupta.cisum.playback.PlaybackCoordinator
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

data class DiscoverSection(val id: String, val title: String, val subtitle: String, val items: List<ChartItem>)

/** DiscoverView.loadDiscoverSections: the four YouTube charts, ten items each, for the chosen region. */
@HiltViewModel
class DiscoverViewModel @Inject constructor(
    private val catalog: CatalogRepository,
    private val playback: PlaybackCoordinator,
    private val settings: aaravgupta.cisum.data.settings.AppSettings,
) : ViewModel() {
    /** iOS plays a chart entry on its own: the queue becomes just that song. */
    fun play(item: ChartItem) = playback.play(item.toTrack())

    data class UiState(val sections: List<DiscoverSection> = emptyList(), val isLoading: Boolean = true, val errorMessage: String? = null)

    private val state = MutableStateFlow(UiState())
    val uiState: StateFlow<UiState> = state.asStateFlow()
    val regionOverride = settings.settings.map { it.regionOverride }
        .stateIn(viewModelScope, SharingStarted.Eagerly, settings.settings.value.regionOverride)
    val deviceRegion: String get() = settings.settings.value.regionCode
    private var job: Job? = null

    private val specs = listOf(
        Triple("topSongs", "Top Songs", "YouTube Music"),
        Triple("topVideos", "Top Videos", "YouTube"),
        Triple("topArtists", "Top Artists", "YouTube Music"),
        Triple("trending", "Trending", "YouTube"),
    )

    init {
        // The cached charts at once, refreshed behind them once they are half an hour old.
        job = viewModelScope.launch {
            val country = settings.settings.value.regionCode
            val cached = specs.map { it to catalog.cachedChart(it.first, country) }
            val sections = cached.mapNotNull { (s, c) -> c?.let { section(s, it.items) } }
            if (sections.isNotEmpty()) state.value = UiState(sections, isLoading = false)
            val age = System.currentTimeMillis() - (cached.mapNotNull { it.second?.fetchedAt }.minOrNull() ?: 0L)
            if (sections.isEmpty() || age > 30 * 60_000L) load()
        }
    }

    fun refresh() {
        job?.cancel()
        job = viewModelScope.launch { load() }
    }

    /** RegionPicker: Discover and Home both reload for the new region. */
    fun setRegion(code: String) {
        if (code == regionOverride.value) return
        viewModelScope.launch {
            // Where Swift's resolvedMusicRegionCode() looks on Android. Set first: Home reloads as soon
            // as the setting changes.
            android.system.Os.setenv("CISUM_DEVICE_REGION", settings.settings.value.copy(regionOverride = code).regionCode, true)
            settings.update { it.copy(regionOverride = code) }.join()
            settings.settings.first { it.regionOverride == code }
            state.value = UiState()
            refresh()
        }
    }

    private suspend fun load() = coroutineScope {
        state.value = state.value.copy(isLoading = true, errorMessage = null)
        val country = settings.settings.value.regionCode
        val results = specs.map { s -> async { runCatching { catalog.charts(s.first, country) }.map { section(s, it) } } }.awaitAll()
        val sections = results.mapNotNull { it.getOrNull() }
        state.value = when {
            sections.isNotEmpty() -> UiState(sections, isLoading = false)
            // A failed refresh keeps the charts already on screen.
            state.value.sections.isNotEmpty() -> state.value.copy(isLoading = false)
            else -> UiState(isLoading = false, errorMessage = results.firstNotNullOfOrNull { it.exceptionOrNull()?.message } ?: "No chart data was returned.")
        }
    }

    private fun section(spec: Triple<String, String, String>, items: List<ChartItem>) =
        items.take(10).takeIf { it.isNotEmpty() }?.let { DiscoverSection(spec.first, spec.second, spec.third, it) }
}
