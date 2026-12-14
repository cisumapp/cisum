package aaravgupta.cisum.ui.components

import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Shuffle
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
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
 * semibold, 10 × 12 padding, a capsule that dims to 0.88 while pressed. Material, not glass: the
 * capsule is the app's background at 0.85, and its ink follows the system scheme as on iOS.
 */
@Composable
fun DetailActionButton(icon: ImageVector, label: String?, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val c = Cisum.colors
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val alpha by animateFloatAsState(if (pressed) 0.88f else 1f, IOSMotion.easeOut(0.15), label = "detailAction")
    Row(
        modifier
            .graphicsLayer { this.alpha = alpha }
            .clip(CircleShape)
            .background(c.bg.copy(alpha = 0.85f))
            .clickable(interaction, null, onClick = onClick)
            .padding(horizontal = 8.dp)
            .padding(vertical = 10.dp, horizontal = if (label == null) 10.dp else 12.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, label, tint = c.primaryText, modifier = Modifier.size(18.dp))
        if (label != null) Text(label, style = IOSFont.subheadline, fontWeight = FontWeight.SemiBold, color = c.primaryText)
    }
}

/** DetailPage.swift `DetailPlayShuffleRow`: Play and Shuffle sharing the row, 12 apart. */
@Composable
fun DetailPlayShuffleRow(play: () -> Unit, shuffle: () -> Unit) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        DetailActionButton(Icons.Filled.PlayArrow, "Play", Modifier.weight(1f), play)
        DetailActionButton(Icons.Filled.Shuffle, "Shuffle", Modifier.weight(1f), shuffle)
    }
}
