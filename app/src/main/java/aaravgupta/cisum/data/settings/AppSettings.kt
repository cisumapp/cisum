package aaravgupta.cisum.data.settings

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.doublePreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.flow.first

private val Context.settingsStore: DataStore<Preferences> by preferencesDataStore("cisum_settings")

/** PlayerThemes.swift `PlayerThemeID`. The raw values persist, so they never change. */
enum class PlayerThemeId(val raw: String, val displayName: String, val summary: String) {
    Vinyl("default", "Vinyl", "A spinning record with the queue either side."),
    AnimatedArtwork(
        "animatedArtwork", "Animated Artwork",
        // iOS also plays Spotify Canvas / Apple Music motion video; Android has the cover only so far.
        "The song's cover fills the screen behind the controls.",
    ),
}

/** PlayerThemeSettings.Appearance: what Player Appearance edits, as one value. */
data class Appearance(
    val theme: PlayerThemeId = PlayerThemeId.Vinyl,
    val asciiArtwork: Boolean = false,
    val asciiCellHeight: Double = 9.0,
    val coverGrain: Double = 0.04,
    val breatheSpeed: Double = 1.0,
) {
    companion object {
        val standard = Appearance()
        val asciiCellHeightRange = 6.0..18.0
        val coverGrainRange = 0.0..0.12
        val breatheSpeedRange = 0.25..3.0
    }
}

/** PrefetchSettings.swift `PrefetchModeOverride`. */
enum class PrefetchMode(val raw: String, val title: String) {
    Auto("auto", "Auto"), MetadataOnly("metadataOnly", "Metadata Only"), AggressiveWarmup("aggressiveWarmup", "Aggressive Warmup")
}

/** PlaybackControlSettings.TransitionMode. */
enum class TransitionMode(val raw: String, val title: String) { Off("off", "Off"), Crossfade("crossfade", "Crossfade"), AutoMix("autoMix", "AutoMix") }

/** EqualizerSettings.swift `EqualizerPreset`, ten bands at Equalizer.frequencies. */
enum class EqualizerPreset(val title: String, val gains: List<Float>) {
    Flat("Flat", listOf(0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f)),
    BassBoost("Bass Boost", listOf(6f, 5f, 4f, 2f, 0f, 0f, 0f, 0f, 0f, 0f)),
    Treble("Treble Boost", listOf(0f, 0f, 0f, 0f, 0f, 1f, 2f, 4f, 5f, 6f)),
    Vocal("Vocal", listOf(-2f, -2f, -1f, 0f, 2f, 4f, 4f, 2f, 0f, -1f)),
    Loudness("Loudness", listOf(5f, 4f, 2f, 0f, -1f, 0f, -1f, 1f, 4f, 5f)),
    Acoustic("Acoustic", listOf(4f, 4f, 3f, 1f, 2f, 2f, 3f, 3f, 3f, 2f)),
    Electronic("Electronic", listOf(4f, 4f, 1f, 0f, -2f, 1f, 0f, 1f, 4f, 5f));

    companion object {
        val frequencies = listOf(32.0, 64.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0)
        val gainRange = -12f..12f
        fun matching(gains: List<Float>) = entries.firstOrNull { it.gains == gains }
    }
}

/** An artist the user follows (`Artist.followedAt` on iOS). */
data class FollowedArtist(val name: String, val browseId: String?, val photoUrl: String?)

data class Settings(
    val appearance: Appearance = Appearance.standard,
    // PrefetchSettings defaults.
    val adaptivePrefetch: Boolean = true,
    val prefetchMode: PrefetchMode = PrefetchMode.Auto,
    val wifiPrefetchCount: Int = 6,
    val cellularPrefetchCount: Int = 2,
    val suggestionPipeline: Boolean = true,
    // PlaybackControlSettings defaults.
    val transitionMode: TransitionMode = TransitionMode.Off,
    val crossfadeSeconds: Double = 0.0,
    val spatializeStereo: Boolean = false,
    val volumeHoldSkips: Boolean = false,
    val volumeUpSkipsForward: Boolean = true,
    val volumeHoldLocksVolume: Boolean = true,
    /** Seconds. */
    val volumeHoldThreshold: Double = 0.6,
    val volumeHoldRepeat: Double = 0.5,
    val volumeHoldRelease: Double = 0.35,
    val equalizerEnabled: Boolean = false,
    val equalizerGains: List<Float> = EqualizerPreset.Flat.gains,
    /** Search history, newest first (SearchHistoryStore; recency only, no play-count ranking). */
    val recentSearches: List<String> = emptyList(),
    /** Discover's "Change Region"; empty follows the device. */
    val regionOverride: String = "",
    val followedArtists: List<FollowedArtist> = emptyList(),
) {
    /** iOS's `resolvedMusicRegionCode()`. */
    val regionCode get() = regionOverride.ifEmpty { java.util.Locale.getDefault().country.takeIf { it.length == 2 } ?: "ZZ" }
}

/** Every setting iOS keeps in UserDefaults, in one DataStore. */
@Singleton
class AppSettings @Inject constructor(@ApplicationContext private val context: Context) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private object K {
        val theme = stringPreferencesKey("player.theme")
        val ascii = booleanPreferencesKey("player.ascii")
        val asciiCell = doublePreferencesKey("player.asciiCellHeight")
        val grain = doublePreferencesKey("player.coverGrain")
        val breathe = doublePreferencesKey("player.breatheSpeed")
        val adaptive = booleanPreferencesKey("prefetch.adaptive.enabled")
        val mode = stringPreferencesKey("prefetch.mode.override")
        val wifi = intPreferencesKey("prefetch.wifi.count")
        val cell = intPreferencesKey("prefetch.cellular.count")
        val suggestions = booleanPreferencesKey("prefetch.suggestions.pipeline.enabled")
        val transition = stringPreferencesKey("player.transitionMode")
        val crossfade = doublePreferencesKey("player.crossfadeSeconds")
        val spatial = booleanPreferencesKey("player.spatialStereo")
        val holdSkips = booleanPreferencesKey("player.volumeHold.skipEnabled")
        val holdUpForward = booleanPreferencesKey("player.volumeHold.upSkipsForward")
        val holdLocks = booleanPreferencesKey("player.volumeHold.restoreVolume")
        val holdThreshold = doublePreferencesKey("player.volumeHold.threshold")
        val holdRepeat = doublePreferencesKey("player.volumeHold.repeatInterval")
        val holdRelease = doublePreferencesKey("player.volumeHold.releaseTimeout")
        val eqOn = booleanPreferencesKey("player.equalizer.enabled")
        val eqGains = stringPreferencesKey("player.equalizer.gains")
        val region = stringPreferencesKey("musicRegionOverride")
        val followed = stringPreferencesKey("library.followedArtists")
        val recent = stringPreferencesKey("search.history")
    }

    private fun Preferences.toSettings() = Settings(
        appearance = Appearance(
            theme = PlayerThemeId.entries.firstOrNull { it.raw == this[K.theme] } ?: PlayerThemeId.Vinyl,
            asciiArtwork = this[K.ascii] ?: false,
            asciiCellHeight = (this[K.asciiCell] ?: 9.0).coerceIn(Appearance.asciiCellHeightRange),
            coverGrain = (this[K.grain] ?: 0.04).coerceIn(Appearance.coverGrainRange),
            breatheSpeed = (this[K.breathe] ?: 1.0).coerceIn(Appearance.breatheSpeedRange),
        ),
        adaptivePrefetch = this[K.adaptive] ?: true,
        prefetchMode = PrefetchMode.entries.firstOrNull { it.raw == this[K.mode] } ?: PrefetchMode.Auto,
        wifiPrefetchCount = this[K.wifi] ?: 6,
        cellularPrefetchCount = this[K.cell] ?: 2,
        suggestionPipeline = this[K.suggestions] ?: true,
        transitionMode = TransitionMode.entries.firstOrNull { it.raw == this[K.transition] }
            ?: if ((this[K.crossfade] ?: 0.0) > 0) TransitionMode.Crossfade else TransitionMode.Off,
        crossfadeSeconds = this[K.crossfade] ?: 0.0,
        spatializeStereo = this[K.spatial] ?: false,
        volumeHoldSkips = this[K.holdSkips] ?: false,
        volumeUpSkipsForward = this[K.holdUpForward] ?: true,
        volumeHoldLocksVolume = this[K.holdLocks] ?: true,
        volumeHoldThreshold = this[K.holdThreshold] ?: 0.6,
        volumeHoldRepeat = this[K.holdRepeat] ?: 0.5,
        volumeHoldRelease = this[K.holdRelease] ?: 0.35,
        equalizerEnabled = this[K.eqOn] ?: false,
        equalizerGains = this[K.eqGains]?.split(',')?.mapNotNull { it.toFloatOrNull() }?.takeIf { it.size == 10 }
            ?: EqualizerPreset.Flat.gains,
        regionOverride = this[K.region].orEmpty(),
        followedArtists = this[K.followed]?.let { org.json.JSONArray(it) }?.let { a ->
            (0 until a.length()).map { a.getJSONObject(it) }.map { FollowedArtist(it.getString("name"), it.optString("id").ifEmpty { null }, it.optString("photo").ifEmpty { null }) }
        }.orEmpty(),
        recentSearches = this[K.recent]?.split('')?.filter { it.isNotEmpty() }.orEmpty(),
    )

    // ponytail: first read blocks once at startup so screens never flash defaults; the file is tiny.
    val settings: StateFlow<Settings> = context.settingsStore.data.map { it.toSettings() }
        .stateIn(scope, SharingStarted.Eagerly, runBlocking { context.settingsStore.data.first().toSettings() })

    fun update(change: (Settings) -> Settings) = scope.launch {
        context.settingsStore.edit { p ->
            val s = change(p.toSettings())
            p[K.theme] = s.appearance.theme.raw
            p[K.ascii] = s.appearance.asciiArtwork
            p[K.asciiCell] = s.appearance.asciiCellHeight
            p[K.grain] = s.appearance.coverGrain
            p[K.breathe] = s.appearance.breatheSpeed
            p[K.adaptive] = s.adaptivePrefetch
            p[K.mode] = s.prefetchMode.raw
            p[K.wifi] = s.wifiPrefetchCount
            p[K.cell] = s.cellularPrefetchCount
            p[K.suggestions] = s.suggestionPipeline
            p[K.transition] = s.transitionMode.raw
            p[K.crossfade] = s.crossfadeSeconds
            p[K.spatial] = s.spatializeStereo
            p[K.holdSkips] = s.volumeHoldSkips
            p[K.holdUpForward] = s.volumeUpSkipsForward
            p[K.holdLocks] = s.volumeHoldLocksVolume
            p[K.holdThreshold] = s.volumeHoldThreshold
            p[K.holdRepeat] = s.volumeHoldRepeat
            p[K.holdRelease] = s.volumeHoldRelease
            p[K.eqOn] = s.equalizerEnabled
            p[K.eqGains] = s.equalizerGains.joinToString(",")
            p[K.region] = s.regionOverride
            p[K.followed] = org.json.JSONArray(s.followedArtists.map { org.json.JSONObject(mapOf("name" to it.name, "id" to it.browseId.orEmpty(), "photo" to it.photoUrl.orEmpty())) }).toString()
            p[K.recent] = s.recentSearches.joinToString("")
        }
    }
}
