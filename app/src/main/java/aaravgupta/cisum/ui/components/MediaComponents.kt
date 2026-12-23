package aaravgupta.cisum.ui.components

import androidx.compose.ui.draw.dropShadow
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.CisumIcons
import aaravgupta.cisum.ui.theme.IOSFont
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog

/** MediaPressStyle: dips to 0.97 while pressed. */
@OptIn(ExperimentalFoundationApi::class)
fun Modifier.mediaPress(enabled: Boolean = true, onLongClick: (() -> Unit)? = null, onClick: () -> Unit): Modifier = composed {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.97f else 1f, IOSMotion.spring(0.18, 1.0), label = "mediaPress")
    graphicsLayer { scaleX = scale; scaleY = scale }
        .combinedClickable(interaction, null, enabled = enabled, onLongClick = onLongClick, onClick = onClick)
}

/** MediaSectionHeader without an action. */
@Composable
fun MediaSectionHeader(title: String, modifier: Modifier = Modifier) =
    Text(title, fontSize = 18.sp, fontWeight = FontWeight.Bold, color = Cisum.colors.textPrimary.copy(alpha = 0.9f), modifier = modifier)

/** MediaTile: a 160 cover (8 corners, or round for artists) with its title and subtitle 7 under it. */
@Composable
fun MediaTile(
    url: String?,
    title: String,
    subtitle: String? = null,
    round: Boolean = false,
    primary: Color = Cisum.colors.primaryText,
    secondary: Color = Cisum.colors.secondaryText,
    onDelete: (() -> Unit)? = null,
    onClick: () -> Unit,
) {
    val side = (160 * layoutScale()).dp
    val shape = if (round) CircleShape else RoundedCornerShape(8.dp)
    var menu by remember { mutableStateOf(false) }
    Column(
        Modifier.width(side).mediaPress(onLongClick = onDelete?.let { { menu = true } }, onClick = onClick),
        horizontalAlignment = if (round) Alignment.CenterHorizontally else Alignment.Start,
    ) {
        ArtworkImage(url, Modifier.size(side).clip(shape).background(Cisum.colors.fillSubtle), shape)
        Spacer(Modifier.height(7.dp))
        val align = if (round) TextAlign.Center else TextAlign.Start
        Text(title, fontSize = 12.sp, fontWeight = FontWeight.Medium, color = primary, maxLines = if (round) 1 else 2, overflow = TextOverflow.Ellipsis, textAlign = align)
        if (!subtitle.isNullOrEmpty()) Text(subtitle, fontSize = 12.sp, fontWeight = FontWeight.Medium, color = secondary, maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = align)
        if (onDelete != null) CisumMenu(menu, { menu = false }) {
            CisumMenuItem("Delete", CisumIcons.Trash, destructive = true) { menu = false; onDelete() }
        }
    }
}

/** PlayShufflePill: "▶ Play | shuffle" in a 32 pt GlassPill, at its own width. */
@Composable
fun PlayShufflePill(enabled: Boolean, onPlay: () -> Unit, onShuffle: () -> Unit) {
    val c = Cisum.colors
    val dim = c.systemSecondary
    Row(
        Modifier
            .dropShadow(CircleShape, androidx.compose.ui.graphics.shadow.Shadow(radius = 5.dp, color = Color.Black.copy(alpha = 0.35f), offset = androidx.compose.ui.unit.DpOffset(0.dp, 3.dp)))
            .background(c.surface, CircleShape)
            .border(1.dp, c.chromeSubtle, CircleShape)
            .height(32.dp).padding(horizontal = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(Modifier.mediaPress(enabled, onClick = onPlay), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(CisumIcons.Play, null, tint = dim, modifier = Modifier.size(12.dp))
            Text("Play", fontSize = 11.sp, fontWeight = FontWeight.Medium, color = c.textPrimary.copy(alpha = 0.9f))
        }
        Box(Modifier.size(1.dp, 15.dp).background(c.chromeSubtle))
        Box(Modifier.size(20.dp, 16.dp).mediaPress(enabled, onClick = onShuffle), contentAlignment = Alignment.Center) {
            Icon(CisumIcons.Shuffle, "Shuffle", tint = dim, modifier = Modifier.size(15.dp))
        }
    }
}

// MARK: - Navigation bar

/** A toolbar button as iOS 26 draws it: the symbol on a 44 pt circle of glass. */
@Composable
fun GlassCircleButton(icon: ImageVector, label: String, size: Dp = 20.dp, onClick: () -> Unit) {
    GlassSurface(Modifier.size(44.dp), CircleShape) {
        Box(Modifier.fillMaxSize().clip(CircleShape).clickable(onClick = onClick), contentAlignment = Alignment.Center) {
            Icon(icon, label, tint = Cisum.colors.textPrimary, modifier = Modifier.size(size))
        }
    }
}

/** A button inside a shared toolbar capsule: [GlassCircleButton] without its own glass. */
@Composable
fun ToolbarButton(icon: ImageVector, label: String, onClick: () -> Unit) {
    Box(Modifier.size(44.dp).clip(CircleShape).clickable(onClick = onClick), contentAlignment = Alignment.Center) {
        Icon(icon, label, tint = Cisum.colors.textPrimary, modifier = Modifier.size(20.dp))
    }
}

/** An inline navigation bar: 54 pt under the status bar, the title centred between glass buttons. */
@Composable
fun BoxScope.InlineNavigationBar(title: String, onBack: (() -> Unit)?, trailing: @Composable RowScope.() -> Unit = {}) {
    Box(Modifier.align(Alignment.TopCenter).statusBarsPadding().fillMaxWidth().height(54.dp).padding(horizontal = 16.dp)) {
        if (onBack != null) GlassCircleButton(CisumIcons.ChevronLeft, "Back", onClick = onBack)
        if (title.isNotEmpty()) Text(
            title, style = IOSFont.headline, color = Cisum.colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis,
            modifier = Modifier.align(Alignment.TopCenter).height(44.dp).padding(horizontal = 60.dp).padding(top = 11.dp),
        )
        Row(Modifier.align(Alignment.TopEnd), content = trailing)
    }
}

/** `Menu("Sort") { Picker }` in a toolbar: the arrows on glass, the choices with a check. */
@Composable
fun SortButton(options: List<String>, selected: String, onSelect: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        GlassCircleButton(CisumIcons.Sort, "Sort", 22.dp) { open = true }
        CisumMenu(open, { open = false }) {
            options.forEach { o -> CisumMenuItem(o, if (o == selected) CisumIcons.Check else null) { open = false; onSelect(o) } }
        }
    }
}

// MARK: - Alert and list pieces

/** An iOS 26 alert: a rounded panel, the title and message leading, capsule buttons sharing the foot. */
@Composable
fun CisumAlert(
    title: String,
    onDismiss: () -> Unit,
    message: String? = null,
    confirm: String = "OK",
    destructive: Boolean = false,
    /** Null leaves the one [confirm] button. */
    cancel: String? = "Cancel",
    confirmEnabled: Boolean = true,
    onConfirm: () -> Unit = onDismiss,
    content: (@Composable () -> Unit)? = null,
) {
    val c = Cisum.colors
    Dialog(onDismiss) {
        Column(Modifier.width(300.dp).background(c.surfaceElevated, RoundedCornerShape(34.dp)).padding(14.dp)) {
            Column(Modifier.padding(start = 10.dp, end = 10.dp, top = 10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(title, style = IOSFont.headline, color = c.textPrimary)
                if (message != null) Text(message, style = IOSFont.subheadline, color = c.textSecondary)
            }
            if (content != null) { Spacer(Modifier.height(16.dp)); content() }
            Spacer(Modifier.height(20.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (cancel != null) AlertButton(cancel, c.textPrimary, onClick = onDismiss)
                AlertButton(confirm, if (destructive) c.textDestructive else c.textPrimary, confirmEnabled, onConfirm)
            }
        }
    }
}

@Composable
private fun RowScope.AlertButton(text: String, ink: Color, enabled: Boolean = true, onClick: () -> Unit) {
    Box(
        Modifier.weight(1f).height(48.dp).clip(CircleShape).background(Cisum.colors.fillStrong).clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) { Text(text, style = IOSFont.body, fontWeight = FontWeight.Medium, color = ink.copy(alpha = if (enabled) 1f else 0.4f)) }
}

/** An alert with one "Name" field: New Playlist, Rename Playlist. */
@Composable
fun NameAlert(title: String, confirm: String, initial: String = "", onDismiss: () -> Unit, onConfirm: (String) -> Unit) {
    val c = Cisum.colors
    var name by remember { mutableStateOf(initial) }
    val focus = remember { FocusRequester() }
    CisumAlert(title, onDismiss, confirm = confirm, onConfirm = { if (name.isNotBlank()) onConfirm(name.trim()) else onDismiss() }) {
        Box(Modifier.fillMaxWidth().height(48.dp).background(c.fillSubtle, CircleShape).padding(horizontal = 18.dp), contentAlignment = Alignment.CenterStart) {
            if (name.isEmpty()) Text("Name", style = IOSFont.body, color = c.systemTertiary)
            BasicTextField(name, { name = it }, singleLine = true, textStyle = IOSFont.body.copy(color = c.textPrimary), cursorBrush = SolidColor(c.textLink), modifier = Modifier.fillMaxWidth().focusRequester(focus))
        }
    }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
}

/** `.swipeActions` with a destructive Delete, by a full swipe left. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SwipeToDelete(onDelete: () -> Unit, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val state = rememberSwipeToDismissBoxState(confirmValueChange = { if (it == SwipeToDismissBoxValue.EndToStart) { onDelete(); true } else false })
    SwipeToDismissBox(
        state, enableDismissFromStartToEnd = false, modifier = modifier,
        backgroundContent = {
            Box(Modifier.fillMaxSize().background(Color(0xFFFF3B30)), contentAlignment = Alignment.CenterEnd) {
                Text("Delete", style = IOSFont.body, color = Color.White, modifier = Modifier.padding(end = 20.dp))
            }
        },
    ) { Box(Modifier.fillMaxWidth().background(Cisum.colors.bg)) { content() } }
}
