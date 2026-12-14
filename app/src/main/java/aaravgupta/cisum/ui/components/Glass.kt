package aaravgupta.cisum.ui.components

import aaravgupta.cisum.ui.theme.Cisum
import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawOutline
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.dp
import com.kyant.backdrop.backdrops.LayerBackdrop
import com.kyant.backdrop.drawBackdrop
import com.kyant.backdrop.effects.colorControls
import com.kyant.backdrop.effects.lens

/** The app's page layer, recorded once in `cisumApp` so every floating control can sample it. */
val LocalGlassBackdrop = staticCompositionLocalOf<LayerBackdrop?> { null }

/**
 * iOS 26's Liquid Glass for a floating control: the page behind, blurred, saturated and bent at
 * the edges (Kyant's backdrop library, Apache-2.0), under cisum's own surface and rim.
 *
 * Ideas taken from BitChord's Android glass pass (GPL, so no code): dark glass lifts what is
 * behind it with an additive white instead of greying it; saturate ~1.8×; replace the library's
 * diagonal highlight with an edge — a faint dark line just outside and a lit rim inside that takes
 * its colour from the page under it (colour dodge) rather than being flat white.
 *
 * The blur sits on its own layer under the content rather than in Kyant's effect chain.
 *
 * Falls back to the plain Material surface with no backdrop or below API 33.
 */
@Composable
fun GlassSurface(modifier: Modifier = Modifier, shape: Shape, content: @Composable () -> Unit) {
    val backdrop = LocalGlassBackdrop.current
    val dark = Cisum.colors.isDark
    // ponytail: API 31-32 fall back to the Material surface: on the API 31 emulator any blur over the
    // recorded page drew flat page colour, and the lens needs API 33 anyway.
    if (backdrop == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || !aaravgupta.cisum.perf.Perf.glassEnabled) {
        Box(modifier.shadow(8.dp, shape).background(if (dark) Color(0xFF26262C) else Cisum.colors.elevatedSurface, shape)) { content() }
        return
    }
    val veil = if (dark) Color.White.copy(alpha = 0.08f) else Cisum.colors.elevatedSurface.copy(alpha = 0.55f)
    Box(
        modifier
            .shadow(8.dp, shape, ambientColor = Color.Black.copy(alpha = 0.3f), spotColor = Color.Black.copy(alpha = 0.3f))
            .drawWithContent {
                drawContent()
                val outline = shape.createOutline(size, layoutDirection, this)
                val px = 1.dp.toPx()
                // Lit rim, coloured by what is under it.
                drawOutline(outline, Color.White.copy(alpha = if (dark) 0.45f else 0.7f), style = Stroke(px), blendMode = BlendMode.ColorDodge)
                // Hairline that separates it from light pages.
                drawOutline(outline, Color.Black.copy(alpha = if (dark) 0.25f else 0.08f), style = Stroke(px * 0.5f))
            }
    ) {
        Box(
            Modifier
                .matchParentSize()
                .graphicsLayer {
                    val r = 10.dp.toPx()
                    renderEffect = BlurEffect(r, r, TileMode.Clamp)
                }
                .drawBackdrop(
                    backdrop = backdrop,
                    shape = { shape },
                    effects = {
                        colorControls(brightness = 0f, contrast = 1f, saturation = 1.8f)
                        lens(refractionHeight = 14.dp.toPx(), refractionAmount = 18.dp.toPx(), depthEffect = true)
                    },
                    highlight = null,
                    shadow = null,
                    // Dark: additive lift keeps the hue under it. Light: milky veil.
                    onDrawSurface = { drawRect(veil, blendMode = if (dark) BlendMode.Plus else BlendMode.SrcOver) },
                )
        )
        content()
    }
}
