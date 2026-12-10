package aaravgupta.cisum.ui.components

import aaravgupta.cisum.ui.theme.Cisum
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** Skeleton/SkeletonBox.swift: a rounded placeholder in `fillSubtle` (on media: white 12 %). */
@Composable
fun SkeletonBox(modifier: Modifier = Modifier, cornerRadius: Dp = 8.dp, onMedia: Boolean = false) {
    Box(modifier.background(if (onMedia) Color.White.copy(alpha = 0.12f) else Cisum.colors.fillStrong, RoundedCornerShape(cornerRadius)))
}

/**
 * Skeleton/Shimmer.swift: a highlight band sweeping left to right, linear 1.15 s, forever.
 * Drawn over the content with SrcAtop so it only lights what the skeleton already painted.
 */
@Composable
fun Modifier.shimmering(): Modifier {
    val phase by rememberInfiniteTransition(label = "shimmer").animateFloat(
        initialValue = -0.9f, targetValue = 1.4f,
        animationSpec = infiniteRepeatable(IOSMotion.linear<Float>(1.15), RepeatMode.Restart),
        label = "phase",
    )
    return this
        .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
        .drawWithContent {
            drawContent()
            // The band's leading edge runs from -0.9w to 1.4w; the band is 0.6w wide.
            val x = size.width * phase
            drawRect(
                Brush.horizontalGradient(
                    listOf(Color.Transparent, Color.White.copy(alpha = 0.35f), Color.Transparent),
                    startX = x, endX = x + size.width * 0.6f,
                ),
                blendMode = BlendMode.SrcAtop,
            )
        }
}
