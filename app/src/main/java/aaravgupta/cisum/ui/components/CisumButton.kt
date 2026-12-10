package aaravgupta.cisum.ui.components

import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp

/** DesignTokens.swift `CisumButtonStyle`: ink capsule (prominent) or fill capsule (secondary). */
@Composable
fun CisumButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    prominent: Boolean = true,
    small: Boolean = false,
    destructive: Boolean = false,
    enabled: Boolean = true,
) {
    val c = Cisum.colors
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.97f else 1f, IOSMotion.easeOut(0.15), label = "press")
    val alpha by animateFloatAsState(if (!enabled) 0.5f else if (pressed) 0.8f else 1f, IOSMotion.easeOut(0.15), label = "alpha")
    val fg = when {
        prominent -> c.surfaceBackground
        destructive -> c.textDestructive
        else -> c.textPrimary
    }
    Box(
        modifier
            .graphicsLayer { scaleX = scale; scaleY = scale; this.alpha = alpha }
            .clip(CircleShape)
            .background(if (prominent) c.textPrimary else c.fillStrong)
            .clickable(interaction, null, enabled = enabled, onClick = onClick)
            .padding(horizontal = if (small) 12.dp else 18.dp, vertical = if (small) 6.dp else 10.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(text, style = if (small) IOSFont.subheadline else IOSFont.body, fontWeight = FontWeight.SemiBold, color = fg)
    }
}
