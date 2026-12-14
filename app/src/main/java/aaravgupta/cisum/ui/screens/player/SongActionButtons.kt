package aaravgupta.cisum.ui.screens.player

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.repository.LibraryPlaylist
import aaravgupta.cisum.ui.components.FormScreen
import aaravgupta.cisum.ui.components.FormSection
import aaravgupta.cisum.ui.components.FormRow
import aaravgupta.cisum.ui.components.ToolbarButton
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import android.content.Intent
import androidx.compose.animation.Crossfade
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.PlaylistAdd
import androidx.compose.material.icons.automirrored.filled.QueueMusic
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.MusicNote
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.StarOutline
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * SongActionButtons.swift: Save (star / star.fill, impact haptic), Add to Playlist (when
 * [showsPlaylistButton]) and the more menu (Share, Add to Playlist), shared by the player themes.
 * ponytail: the menu's playback-mode and Equalizer items are not here (the transport row has the
 * mode; Equalizer lives in Settings).
 */
/** What the song actions read and do, from PlayerViewModel. */
class SongActions(
    val isSaved: Boolean = false,
    val localPlaylists: List<LibraryPlaylist> = emptyList(),
    val onToggleSaved: () -> Unit = {},
    val onAddToPlaylist: (playlistID: String) -> Unit = {},
    val onCreateAndAdd: (name: String) -> Unit = {},
)

@Composable
fun SongActionButtons(
    track: Track?,
    actions: SongActions,
    spacing: Dp,
    showsPlaylistButton: Boolean = false,
    tint: Color = Color.White,
) {
    val isSaved = actions.isSaved
    val haptics = LocalHapticFeedback.current
    val context = LocalContext.current
    var sheet by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    val enabled = track != null
    val alpha = if (enabled) 1f else 0.4f

    Crossfade(isSaved, label = "saved") { saved ->
        Icon(
            if (saved) Icons.Filled.Star else Icons.Outlined.StarOutline,
            if (saved) "Remove from Library" else "Save to Library",
            tint = tint.copy(alpha = alpha),
            modifier = Modifier.size(24.dp).clickable(enabled = enabled) {
                haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                actions.onToggleSaved()
            },
        )
    }
    if (showsPlaylistButton) {
        Spacer(Modifier.width(spacing))
        Icon(Icons.Filled.MusicNote, "Add to Playlist", tint = tint.copy(alpha = alpha), modifier = Modifier.size(24.dp).clickable(enabled = enabled) { sheet = true })
    }
    Spacer(Modifier.width(spacing))
    Box {
        Icon(Icons.Filled.MoreHoriz, "More", tint = tint, modifier = Modifier.size(24.dp).clickable { menu = true })
        DropdownMenu(menu, onDismissRequest = { menu = false }) {
            if (track != null) DropdownMenuItem(
                text = { Text("Share") }, leadingIcon = { Icon(Icons.Filled.Share, null) },
                onClick = {
                    menu = false
                    val url = "https://music.youtube.com/watch?v=${track.id}"
                    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, url), null))
                },
            )
            DropdownMenuItem(
                text = { Text("Add to Playlist") }, leadingIcon = { Icon(Icons.AutoMirrored.Filled.PlaylistAdd, null) },
                enabled = enabled, onClick = { menu = false; sheet = true },
            )
        }
    }
    if (sheet) AddToPlaylistSheet(actions.localPlaylists, onDismiss = { sheet = false }, onAdd = { actions.onAddToPlaylist(it); sheet = false }, onCreate = { actions.onCreateAndAdd(it); sheet = false })
}

/** AddToPlaylistSheet.swift: New Playlist, then the user's own playlists; medium detent. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AddToPlaylistSheet(playlists: List<LibraryPlaylist>, onDismiss: () -> Unit, onAdd: (String) -> Unit, onCreate: (String) -> Unit) {
    var creating by remember { mutableStateOf(false) }
    val c = Cisum.colors
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(), containerColor = c.surfaceBackground) {
        FormScreen("Add to Playlist", onBack = null, leading = { ToolbarButton("Close", onClick = onDismiss) }) {
            FormSection {
                FormRow(separator = false, onClick = { creating = true }) {
                    Icon(Icons.Filled.AddCircle, null, tint = c.textLink, modifier = Modifier.size(22.dp))
                    Spacer(Modifier.width(12.dp))
                    Text("New Playlist", style = IOSFont.body, color = c.textLink)
                }
            }
            if (playlists.isNotEmpty()) FormSection(header = "Your Playlists") {
                playlists.forEachIndexed { i, p ->
                    FormRow(separator = i > 0, onClick = { onAdd(p.id) }) {
                        Icon(Icons.AutoMirrored.Filled.QueueMusic, null, tint = c.textLink, modifier = Modifier.size(22.dp))
                        Spacer(Modifier.width(12.dp))
                        Text(p.title, style = IOSFont.body, color = c.textLink)
                    }
                }
            }
        }
    }
    if (creating) {
        var name by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { creating = false },
            title = { Text("New Playlist") },
            text = { TextField(name, { name = it }, placeholder = { Text("Name") }, singleLine = true) },
            confirmButton = { TextButton(onClick = { creating = false; if (name.isNotBlank()) onCreate(name.trim()) }) { Text("Create") } },
            dismissButton = { TextButton(onClick = { creating = false }) { Text("Cancel") } },
        )
    }
}
