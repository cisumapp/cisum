package aaravgupta.cisum.ui.screens.album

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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Explicit
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Shuffle
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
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
    /** Ids no service on Android can play directly (iTunes rows); resolved by search on tap. */
    private var unplayable = emptySet<String>()

    init {
        viewModelScope.launch {
            _tracks.value = runCatching {
                when {
                    playlistId.isNotEmpty() -> CatalogPages.playlistTracks(playlistId)
                    json.isNotEmpty() || browseId.isNotEmpty() -> {
                        val rows = CatalogPages.albumTracks(json.ifEmpty { CatalogPages.albumJson(title, browseId) })
                        unplayable = rows.filterNot { it.second }.map { it.first.id }.toSet()
                        // YouTube Music album rows carry no artist or artwork: the album's own fill them.
                        rows.map { (t, _) -> t.copy(artist = t.artist.ifEmpty { artist }, artworkUrl = t.artworkUrl ?: artworkUrl, album = t.album ?: title) }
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
        viewModelScope.launch {
            // ponytail: an iTunes row plays the first YouTube Music match for its title and artist;
            // PlaybackResolver replaces this in phase 5.
            val playable = list.map { t ->
                if (t.id !in unplayable) t
                else runCatching { SwiftCatalog.searchSongs("${t.title} ${t.artist}").firstOrNull() }.getOrNull()?.copy(album = t.album) ?: t
            }.filter { it.id !in unplayable }.ifEmpty { return@launch }
            val start = playable.getOrNull(index.coerceAtMost(playable.lastIndex)) ?: playable.first()
            val queue = if (shuffled) playable.shuffled() else playable
            playback.play(if (shuffled) queue.first() else start, queue)
        }
    }
}

internal fun String.albumKey() = replace(Regex("""\s*[(\[][^)\]]*[)\]]"""), "").trim().lowercase()

/** AlbumView.swift: palette page, cover hero, Play (160×48) and Shuffle (48) buttons, numbered rows. */
@Composable
fun AlbumScreen(onOpen: (String) -> Unit = {}, vm: AlbumViewModel = hiltViewModel()) {
    val tracks by vm.tracks.collectAsStateWithLifecycle()
    val palette = rememberPalette(vm.artworkUrl)
    val bg = palette?.background ?: Color.Black
    val title = palette?.title ?: Color.White
    val songs = palette?.songs ?: Color.White.copy(alpha = 0.7f)
    val ink = title.safeTextColor(bg)

    BoxWithConstraints {
        PaletteScrollView(palette, heroHeight = maxWidth, hero = { AlbumCover(vm.title, vm.artist, vm.artworkUrl, bg, title, songs) }) {
            Row(Modifier.fillMaxWidth().padding(vertical = 24.dp), horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally)) {
                Box(Modifier.size(160.dp, 48.dp).background(ink, CircleShape).clickable { vm.play(0) }, contentAlignment = Alignment.Center) {
                    Text("Play", style = IOSFont.body, fontWeight = FontWeight.Bold, color = bg)
                }
                Box(Modifier.size(48.dp).background(ink.copy(alpha = 0.15f), CircleShape).clickable { vm.play(0, shuffled = true) }, contentAlignment = Alignment.Center) {
                    Icon(Icons.Default.Shuffle, "Shuffle", tint = ink)
                }
            }
            val list = tracks
            if (list == null) repeat(6) {
                Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    SkeletonBox(Modifier.size(width = 220.dp, height = 18.dp), cornerRadius = 6.dp, onMedia = true)
                }
            } else if (list.isEmpty()) {
                Text("No songs found for this album.", style = IOSFont.subheadline, color = songs, modifier = Modifier.padding(16.dp))
            } else list.forEachIndexed { i, t ->
                AlbumTrackRow(i, t, title, songs) { vm.play(i) }
                HorizontalDivider(Modifier.padding(horizontal = 16.dp), color = songs.copy(alpha = 0.2f))
            }
        }
    }
}

/** AlbumCover.swift, expanded: cover 50 dp from the top, fades to the page colour at both ends, title and year bottom-left. */
@Composable
private fun AlbumCover(name: String, artist: String, art: String?, bg: Color, title: Color, sub: Color) {
    val fade = listOf(bg, bg.copy(alpha = 0.2f), Color.Transparent, Color.Transparent, Color.Transparent, Color.Transparent, Color.Transparent)
    Box(Modifier.fillMaxSize().background(bg)) {
        ArtworkImage(art?.replace(Regex("=w\\d+-h\\d+"), "=w800-h800"), Modifier.fillMaxSize().padding(top = 50.dp))
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(fade.reversed())))
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(fade)))
        Column(Modifier.align(Alignment.BottomStart).padding(16.dp)) {
            Text(name, style = IOSFont.title, fontWeight = FontWeight.Bold, color = title, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (artist.isNotEmpty()) Text(artist, style = IOSFont.body, fontWeight = FontWeight.SemiBold, color = sub)
        }
    }
}

@Composable
private fun AlbumTrackRow(index: Int, t: Track, primary: Color, secondary: Color, onPlay: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onPlay).padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
        Text("${index + 1}", style = IOSFont.caption, fontWeight = FontWeight.SemiBold, color = secondary, modifier = Modifier.width(24.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(t.title, style = IOSFont.body, fontWeight = FontWeight.SemiBold, color = primary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(t.artist, style = IOSFont.caption, fontWeight = FontWeight.SemiBold, color = secondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (t.isExplicit) Icon(Icons.Default.Explicit, "Explicit", tint = secondary, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(8.dp))
        // iOS's menu has one placeholder item ("Download") with no action; nothing to port yet.
        Icon(Icons.Default.MoreHoriz, null, tint = secondary, modifier = Modifier.size(20.dp))
    }
}
