package aaravgupta.cisum.ui.components

import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import aaravgupta.cisum.ui.theme.CisumIcons
import androidx.compose.material3.Icon
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp

/** DetailPage.swift `DetailHeroBlends`: the hero's dim, top wash and bottom fade into the page colour. */
@Composable
fun DetailHeroBlends(canvas: Color, washesTop: Boolean = true) {
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val h = maxHeight
        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.3f)))
        if (washesTop) Box(Modifier.align(Alignment.TopCenter).fillMaxWidth().height(h * 0.75f).background(Brush.verticalGradient(listOf(canvas.copy(alpha = 0.4f), Color.Transparent))))
        Box(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(h * 0.62f).background(
                Brush.verticalGradient(0f to Color.Transparent, 0.5f to canvas.copy(alpha = 0.3f), 0.82f to canvas.copy(alpha = 0.88f), 1f to canvas),
            ),
        )
        Box(Modifier.align(Alignment.TopCenter).fillMaxWidth().height(h * 0.14f).background(Brush.verticalGradient(listOf(canvas.copy(alpha = 0.4f), Color.Transparent))))
    }
}

/**
 * DetailPage.swift `DetailActionButton` in `cardGlassButtonStyle`: icon and label in subheadline
 * semibold on a 52 pt capsule of glass that takes [page]'s colour, dimming to 0.88 while pressed.
 * ponytail: drawn, not sampled; the buttons scroll with the page the glass would sample.
 */
@Composable
fun DetailActionButton(icon: ImageVector, label: String?, page: Color, modifier: Modifier = Modifier, onClick: () -> Unit) {
    // The glass takes the system's scheme, not the page's palette, as iOS's does.
    val dark = Cisum.colors.isDark
    val ink = if (dark) Color(0xFFF7F4EC) else Color(0xFF151515)
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val alpha by animateFloatAsState(if (pressed) 0.88f else 1f, IOSMotion.easeOut(0.15), label = "detailAction")
    Row(
        modifier
            .graphicsLayer { this.alpha = alpha }
            .height(52.dp)
            .background(androidx.compose.ui.graphics.lerp(page, if (dark) Color.Black else Color.White, if (dark) 0.2f else 0.6f), CircleShape)
            .border(1.dp, Color.White.copy(alpha = if (dark) 0.14f else 0.5f), CircleShape)
            .clip(CircleShape)
            .clickable(interaction, null, onClick = onClick)
            .padding(horizontal = if (label == null) 24.dp else 22.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, label ?: "Shuffle", tint = ink, modifier = Modifier.size(18.dp))
        if (label != null) Text(label, style = IOSFont.subheadline, fontWeight = FontWeight.SemiBold, color = ink)
    }
}

/** DetailPage.swift `DetailPlayShuffleRow`: Play and Shuffle sharing the row, 12 apart. */
@Composable
fun DetailPlayShuffleRow(page: Color, modifier: Modifier = Modifier, play: () -> Unit, shuffle: () -> Unit) {
    Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        DetailActionButton(CisumIcons.Play, "Play", page, Modifier.weight(1f), play)
        DetailActionButton(CisumIcons.Shuffle, "Shuffle", page, Modifier.weight(1f), shuffle)
    }
}
