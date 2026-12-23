package aaravgupta.cisum.ui.screens.player

import aaravgupta.cisum.ui.components.FeedbackOn
import aaravgupta.cisum.ui.components.SymbolReplace
import aaravgupta.cisum.service.PlaybackModeStyle
import aaravgupta.cisum.service.PlaybackMode
import aaravgupta.cisum.ui.components.NameAlert
import aaravgupta.cisum.ui.components.CisumSheet
import aaravgupta.cisum.ui.components.CisumMenuItem
import aaravgupta.cisum.ui.components.CisumMenu
import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.repository.LibraryPlaylist
import aaravgupta.cisum.ui.components.FormSection
import aaravgupta.cisum.ui.components.FormRow
import aaravgupta.cisum.ui.components.ToolbarButton
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import aaravgupta.cisum.service.toRef
import aaravgupta.cisum.ui.components.shareCisumLink
import kotlinx.coroutines.launch
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.animation.Crossfade
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import aaravgupta.cisum.ui.theme.CisumIcons
import androidx.compose.material3.Icon
import aaravgupta.cisum.ui.theme.Text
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
 * [showsPlaylistButton]) and the more menu (playback mode, Share, Add to Playlist, Equalizer).
 */
/** What the song actions read and do, from PlayerViewModel. */
class SongActions(
    val isSaved: Boolean = false,
    val localPlaylists: List<LibraryPlaylist> = emptyList(),
    val onToggleSaved: () -> Unit = {},
    val onAddToPlaylist: (playlistID: String) -> Unit = {},
    val onCreateAndAdd: (name: String) -> Unit = {},
    val mode: PlaybackMode = PlaybackMode.Off,
    val onCycleMode: () -> Unit = {},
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
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var sheet by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    var equalizer by remember { mutableStateOf(false) }
    val enabled = track != null
    val alpha = if (enabled) 1f else 0.4f

    FeedbackOn(isSaved, HapticFeedbackType.ContextClick)
    SymbolReplace(if (isSaved) CisumIcons.StarFill else CisumIcons.Star) { star ->
        Icon(
            star, if (isSaved) "Remove from Library" else "Save to Library",
            tint = tint.copy(alpha = alpha),
            modifier = Modifier.size(22.dp).clickable(enabled = enabled, onClick = actions.onToggleSaved),
        )
    }
    if (showsPlaylistButton) {
        Spacer(Modifier.width(spacing))
        Icon(CisumIcons.Note, "Add to Playlist", tint = tint.copy(alpha = alpha), modifier = Modifier.size(22.dp).clickable(enabled = enabled) { sheet = true })
    }
    Spacer(Modifier.width(spacing))
    Box {
        Icon(CisumIcons.Ellipsis, "More", tint = tint, modifier = Modifier.size(22.dp).clickable { menu = true })
        CisumMenu(menu, { menu = false }) {
            // Cycles off, shuffle, repeat queue, repeat one; the menu stays open to be tapped again.
            CisumMenuItem(PlaybackModeStyle.title(actions.mode), actions.mode.icon, onClick = actions.onCycleMode)
            if (track != null) {
                CisumMenuItem("Share", CisumIcons.Share) {
                    menu = false
                    scope.launch { shareCisumLink(context, "link.song", "ref" to track.toRef().toString()) }
                }
                CisumMenuItem("Add to Playlist", CisumIcons.ListPlus) { menu = false; sheet = true }
            }
            CisumMenuItem("Equalizer", CisumIcons.Sliders) { menu = false; equalizer = true }
        }
    }
    if (equalizer) CisumSheet("Equalizer", { equalizer = false }, height = 500.dp) { aaravgupta.cisum.ui.screens.settings.EqualizerControls() }
    if (sheet) AddToPlaylistSheet(actions.localPlaylists, onDismiss = { sheet = false }, onAdd = { actions.onAddToPlaylist(it); sheet = false }, onCreate = { actions.onCreateAndAdd(it); sheet = false })
}

/** `PlaybackModeStyle.icon`. */
private val PlaybackMode.icon
    get() = when (this) {
        PlaybackMode.Off -> CisumIcons.ArrowRight
        PlaybackMode.Shuffle -> CisumIcons.Shuffle
        PlaybackMode.RepeatAll -> CisumIcons.Repeat
        PlaybackMode.RepeatOne -> CisumIcons.RepeatOne
    }

/** AddToPlaylistSheet.swift: New Playlist, then the user's own playlists; medium detent. */
@Composable
internal fun AddToPlaylistSheet(playlists: List<LibraryPlaylist>, onDismiss: () -> Unit, onAdd: (String) -> Unit, onCreate: (String) -> Unit) {
    var creating by remember { mutableStateOf(false) }
    val c = Cisum.colors
    CisumSheet("Add to Playlist", onDismiss, leading = { ToolbarButton("Close", onClick = onDismiss) }, height = 420.dp) {
        FormSection {
            FormRow(separator = false, onClick = { creating = true }) {
                Icon(CisumIcons.PlusCircle, null, tint = c.textLink, modifier = Modifier.size(22.dp))
                Spacer(Modifier.width(12.dp))
                Text("New Playlist", style = IOSFont.body, color = c.textLink)
            }
        }
        if (playlists.isNotEmpty()) FormSection(header = "Your Playlists") {
            playlists.forEachIndexed { i, p ->
                FormRow(separator = i > 0, onClick = { onAdd(p.id) }) {
                    Icon(CisumIcons.NoteList, null, tint = c.textLink, modifier = Modifier.size(22.dp))
                    Spacer(Modifier.width(12.dp))
                    Text(p.title, style = IOSFont.body, color = c.textLink)
                }
            }
        }
    }
    if (creating) NameAlert("New Playlist", "Create", onDismiss = { creating = false }) { creating = false; onCreate(it) }
}
