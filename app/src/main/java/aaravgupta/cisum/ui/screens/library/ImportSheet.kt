package aaravgupta.cisum.ui.screens.library

import aaravgupta.cisum.data.remote.spotify.SpotifySession
import aaravgupta.cisum.data.repository.LibraryRepository
import aaravgupta.cisum.di.ApplicationScope
import aaravgupta.cisum.ui.components.ArtworkImage
import aaravgupta.cisum.ui.components.FormRow
import aaravgupta.cisum.ui.components.FormScreen
import aaravgupta.cisum.ui.components.FormSection
import aaravgupta.cisum.ui.components.ToolbarButton
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.MusicNote
import androidx.compose.material.icons.outlined.Circle
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import javax.inject.Inject

/**
 * ImportServiceSheet.swift: pick a source, multi-select its playlists, confirm. The sheet closes at
 * once and the import runs in the background (the app's scope), then the Library refreshes.
 * ponytail: Spotify only; YouTube links and local files come when their bridges do.
 */
@HiltViewModel
class ImportViewModel @Inject constructor(
    private val spotify: SpotifySession,
    private val library: LibraryRepository,
    @ApplicationScope private val appScope: CoroutineScope,
) : ViewModel() {
    data class State(
        val browsing: Boolean = false,
        val loading: Boolean = false,
        val playlists: List<SpotifySession.Playlist> = emptyList(),
        val selected: Set<String> = emptySet(),
        val error: String? = null,
    )

    private val mutable = MutableStateFlow(State())
    val state = mutable.asStateFlow()

    fun startSpotify() {
        mutable.update { it.copy(browsing = true, loading = true) }
        viewModelScope.launch {
            if (spotify.account.value == null) runCatching { spotify.refresh() }
            if (spotify.account.value == null) {
                return@launch mutable.update { it.copy(browsing = false, loading = false, error = "Connect Spotify in Profile before importing.") }
            }
            runCatching { spotify.playlists() }
                .onSuccess { list -> mutable.update { it.copy(loading = false, playlists = list) } }
                .onFailure { e -> mutable.update { it.copy(loading = false, error = e.message ?: "Couldn't load your playlists.") } }
        }
    }

    fun toggle(id: String) = mutable.update { it.copy(selected = if (id in it.selected) it.selected - id else it.selected + id) }
    fun dismissError() = mutable.update { it.copy(error = null) }

    fun importSelected() {
        val picks = state.value.playlists.filter { it.id in state.value.selected }
        appScope.launch {
            picks.forEach { p -> runCatching { spotify.importPlaylist(p) }.onFailure { android.util.Log.e("cisum", "import ${p.title} failed", it) } }
            library.refresh()
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ImportSheet(onDismiss: () -> Unit, vm: ImportViewModel = hiltViewModel()) {
    val state by vm.state.collectAsStateWithLifecycle()
    val c = Cisum.colors
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = c.surfaceBackground) {
        FormScreen(
            if (state.browsing) "Spotify" else "Import",
            onBack = null,
            leading = { ToolbarButton("Cancel", onClick = onDismiss) },
            trailing = if (state.browsing) ({
                ToolbarButton("Import ${state.selected.size}", enabled = state.selected.isNotEmpty(), bold = true) { vm.importSelected(); onDismiss() }
            }) else null,
        ) {
            if (!state.browsing) FormSection(header = "Choose a source") {
                FormRow(separator = false, onClick = vm::startSpotify) {
                    Icon(Icons.Filled.MusicNote, null, tint = c.textLink, modifier = Modifier.size(22.dp))
                    Spacer(Modifier.width(12.dp))
                    Text("Spotify", style = IOSFont.body, color = c.textLink)
                }
            } else if (state.loading) Box(Modifier.fillMaxWidth().padding(40.dp), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = c.textLink)
            } else if (state.playlists.isEmpty()) {
                Text("No playlists", style = IOSFont.body, color = c.textSecondary, modifier = Modifier.fillMaxWidth().padding(40.dp))
            } else FormSection {
                state.playlists.forEachIndexed { i, p ->
                    val on = p.id in state.selected
                    FormRow(separator = i > 0, onClick = { vm.toggle(p.id) }, separatorInset = 76.dp) {
                        if (p.artworkUrl != null) ArtworkImage(p.artworkUrl, Modifier.size(48.dp), RoundedCornerShape(6.dp))
                        else Box(Modifier.size(48.dp).background(c.chromeStrong, RoundedCornerShape(6.dp)), contentAlignment = Alignment.Center) {
                            Icon(if (p.id == "spotify:collection:tracks") Icons.Filled.Favorite else Icons.Filled.MusicNote, null, tint = c.textSecondary)
                        }
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(p.title, style = IOSFont.body, color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            p.owner?.let { Text(it, style = IOSFont.caption, color = c.textSecondary, maxLines = 1) }
                        }
                        p.trackCount?.let { Text("$it", style = IOSFont.caption, color = c.textSecondary, modifier = Modifier.padding(horizontal = 8.dp)) }
                        Icon(if (on) Icons.Filled.CheckCircle else Icons.Outlined.Circle, null, tint = if (on) c.textLink else c.textTertiary, modifier = Modifier.size(22.dp))
                    }
                }
            }
        }
    }
    state.error?.let { msg ->
        AlertDialog(
            onDismissRequest = vm::dismissError,
            confirmButton = { TextButton(onClick = vm::dismissError) { Text("OK") } },
            title = { Text("Import") },
            text = { Text(msg) },
        )
    }
}
