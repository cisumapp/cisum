package aaravgupta.cisum.ui.screens.album

import androidx.compose.runtime.setValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.mutableStateOf
import androidx.compose.foundation.interaction.MutableInteractionSource
import aaravgupta.cisum.ui.components.TrackListSkeleton
import aaravgupta.cisum.ui.components.PageInk
import aaravgupta.cisum.ui.components.LocalPlaybackCommands
import aaravgupta.cisum.ui.components.DetailPlayShuffleRow
import aaravgupta.cisum.ui.components.CisumMenuItem
import aaravgupta.cisum.ui.components.CisumMenu
import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.remote.swift.SwiftCatalog
import aaravgupta.cisum.data.remote.swift.CatalogPages
import aaravgupta.cisum.playback.PlaybackCoordinator
import aaravgupta.cisum.ui.components.ArtworkImage
import aaravgupta.cisum.ui.components.PaletteScrollView
import aaravgupta.cisum.ui.components.SkeletonBox
import aaravgupta.cisum.ui.components.rememberPalette
import aaravgupta.cisum.ui.components.safeTextColor
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import aaravgupta.cisum.ui.theme.CisumIcons
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject

/**
 * AlbumViewModel.swift. iOS reads the album's songs from SwiftData by albumID; Android has no
 * library store, so it asks YouTube Music for "<album> <artist>" and keeps the songs whose album
 * is this one. ponytail: search order, not track number. `catalog.albumTracks` fixes both.
 */
/** Routes to the catalog pages (AppRoute .album / .artist / .playlist). */
object CatalogRoutes {
    private fun e(v: String?) = android.net.Uri.encode(v.orEmpty())
    const val ALBUM = "album?title={title}&artist={artist}&art={art}&id={id}&json={json}&playlist={playlist}"
    const val ARTIST = "artist?name={name}&id={id}"
    fun album(title: String?, artist: String?, art: String?, browseId: String? = null, json: String? = null) =
        "album?title=${e(title)}&artist=${e(artist)}&art=${e(art)}&id=${e(browseId)}&json=${e(json)}&playlist="
    fun playlist(title: String?, owner: String?, art: String?, browseId: String) =
        "album?title=${e(title)}&artist=${e(owner)}&art=${e(art)}&id=&json=&playlist=${e(browseId)}"
    fun artist(name: String, browseId: String?) = "artist?name=${e(name)}&id=${e(browseId)}"
}

/**
 * An album (RemoteAlbum) or a service playlist (RemotePlaylist): its tracks from iOS's Catalog.
 * An album known by name only (Go to Album on a song) falls back to a song search filtered to it.
 */
@HiltViewModel
class AlbumViewModel @Inject constructor(
    saved: SavedStateHandle,
    private val playback: PlaybackCoordinator,
) : ViewModel() {
    val title: String = saved["title"] ?: ""
    val artist: String = saved["artist"] ?: ""
    val artworkUrl: String? = saved.get<String>("art")?.ifEmpty { null }
    private val browseId: String = saved["id"] ?: ""
    private val json: String = saved["json"] ?: ""
    private val playlistId: String = saved["playlist"] ?: ""

    private val _tracks = MutableStateFlow<List<Track>?>(null)
    val tracks = _tracks.asStateFlow()

    init {
        viewModelScope.launch {
            _tracks.value = runCatching {
                when {
                    playlistId.isNotEmpty() -> CatalogPages.playlistTracks(playlistId)
                    json.isNotEmpty() || browseId.isNotEmpty() -> {
                        val rows = CatalogPages.albumTracks(json.ifEmpty { CatalogPages.albumJson(title, browseId) })
                        // YouTube Music album rows carry no artist or artwork: the album's own fill them.
                        rows.map { t -> t.copy(artist = t.artist.ifEmpty { artist }, artworkUrl = t.artworkUrl ?: artworkUrl, album = t.album ?: title) }
                    }
                    else -> {
                        val firstArtist = artist.substringBefore(',').substringBefore('&').trim()
                        val found = SwiftCatalog.searchSongs("$title $firstArtist")
                        // YouTube names one album several ways: "Half Girlfriend", "Half Girlfriend (Original
                        // Motion Picture Soundtrack)". Compare without bracketed suffixes or case.
                        val key = title.albumKey()
                        found.filter { it.album?.albumKey() == key }.distinctBy { it.id }
                    }
                }
            }.getOrDefault(emptyList())
        }
    }

    fun play(index: Int, shuffled: Boolean = false) {
        val list = _tracks.value.orEmpty().ifEmpty { return }
        val start = list.getOrNull(index.coerceAtMost(list.lastIndex)) ?: list.first()
        val queue = if (shuffled) list.shuffled() else list
        playback.play(if (shuffled) queue.first() else start, queue)
    }
}

internal fun String.albumKey() = replace(Regex("""\s*[(\[][^)\]]*[)\]]"""), "").trim().lowercase()

/** AlbumView.swift: the cover as the hero, Play and Shuffle, then numbered rows. */
@Composable
fun AlbumScreen(onBack: () -> Unit, vm: AlbumViewModel = hiltViewModel()) {
    val tracks by vm.tracks.collectAsStateWithLifecycle()
    val palette = rememberPalette(vm.artworkUrl)
    val bg = palette?.background ?: Color.Black
    val ink = PageInk(bg, palette)

    BoxWithConstraints {
        PaletteScrollView(palette, heroHeight = maxWidth, onBack = onBack, hero = { AlbumCover(true, vm.title, null, vm.artworkUrl, bg, ink) }) {
            DetailPlayShuffleRow(bg, Modifier.padding(24.dp), play = { vm.play(0) }, shuffle = { vm.play(0, shuffled = true) })
            val list = tracks
            if (list == null) TrackListSkeleton(8, Modifier.padding(horizontal = 16.dp))
            else if (list.isEmpty()) Text("No tracks found", style = IOSFont.body, color = ink.secondary, modifier = Modifier.padding(32.dp))
            else list.forEachIndexed { i, t ->
                AlbumTrackRow(i, t, ink) { vm.play(i) }
                HorizontalDivider(Modifier.padding(horizontal = 16.dp), 0.5.dp, ink.primary.copy(alpha = 0.1f))
            }
        }
    }
}

@Composable
private fun AlbumTrackRow(index: Int, t: Track, ink: PageInk, onPlay: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    val commands = LocalPlaybackCommands.current
    Row(Modifier.fillMaxWidth().clickable(remember { MutableInteractionSource() }, null, onClick = onPlay).padding(16.dp).height(44.dp), verticalAlignment = Alignment.CenterVertically) {
        Text("${index + 1}", style = IOSFont.caption, fontWeight = FontWeight.SemiBold, color = ink.secondary, modifier = Modifier.width(24.dp))
        Spacer(Modifier.width(8.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(t.title, style = IOSFont.body, fontWeight = FontWeight.SemiBold, color = ink.primary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(t.artist, style = IOSFont.caption, fontWeight = FontWeight.SemiBold, color = ink.secondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (t.isExplicit) Icon(CisumIcons.Explicit, "Explicit", tint = ink.secondary, modifier = Modifier.padding(start = 8.dp).size(20.dp))
        // iOS's menu here is a placeholder ("Download", no action); this one is the other rows' menu.
        Box(Modifier.size(44.dp).clickable(remember { MutableInteractionSource() }, null) { menu = true }, contentAlignment = Alignment.Center) {
            Icon(CisumIcons.Ellipsis, "More", tint = ink.secondary, modifier = Modifier.size(24.dp))
            CisumMenu(menu, { menu = false }) {
                CisumMenuItem("Play Next", CisumIcons.PlayNext) { menu = false; commands?.playNext(t) }
                CisumMenuItem("Add to Queue", CisumIcons.PlayLast) { menu = false; commands?.addToQueue(t) }
            }
        }
    }
}
