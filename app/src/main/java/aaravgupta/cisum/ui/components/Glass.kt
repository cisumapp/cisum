package aaravgupta.cisum.ui.components

import aaravgupta.cisum.ui.theme.Cisum
import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.addOutline
import androidx.compose.ui.graphics.drawOutline
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.unit.dp
import com.kyant.backdrop.backdrops.LayerBackdrop
import com.kyant.backdrop.drawBackdrop
import com.kyant.backdrop.effects.blur
import com.kyant.backdrop.effects.colorControls
import com.kyant.backdrop.effects.lens
import com.kyant.shapes.Capsule

/** The app's page layer, recorded once in `cisumApp` so every floating control can sample it. */
val LocalGlassBackdrop = staticCompositionLocalOf<LayerBackdrop?> { null }

/** Floating controls' shape: a capsule with continuous-curvature ends, not semicircles. */
val GlassCapsule: Shape = Capsule()

/**
 * Liquid Glass for a floating control, matched by eye to BitChord's Android glass (kushagrasinghx/
 * BitChord#1108). BitChord is GPL v3: this is written from that PR's description and screenshots,
 * none of its code. Backdrop sampling, blur and lens are Kyant's library (Apache-2.0).
 *
 * - Mostly clear: a light blur, colours saturated 1.8×, and a strong lens bending the page at the edges.
 * - Fill: dark glass adds a faint white to what is behind it (so it keeps the page's hue); light glass
 *   lays a milky veil.
 * - Edge: a dark line just outside the shape, heaviest round the curved ends; inside it a sharp rim and
 *   a softer glow that brighten whatever colour is beneath them (colour dodge ×2.4 and ×1.6: a dodge
 *   by grey g multiplies by 1 / (1 − g)), over a small white floor.
 * - All inside the library's own pass: no extra layer per control, which is what costs frames.
 *
 * API 31–32 keep the Material surface: on the API 31 emulator a blur over the recorded page drew flat
 * page colour, and the lens needs API 33. `--ez glass false` switches it off for A/B.
 */
@Composable
fun GlassSurface(modifier: Modifier = Modifier, shape: Shape = GlassCapsule, content: @Composable () -> Unit) {
    val backdrop = LocalGlassBackdrop.current
    val dark = Cisum.colors.isDark
    if (backdrop == null || !glassActive()) {
        Box(modifier.shadow(8.dp, shape).background(if (dark) Color(0xFF26262C) else Cisum.colors.elevatedSurface, shape)) { content() }
        return
    }
    Box(
        modifier
            .drawBehind { outerLine(shape.createOutline(size, layoutDirection, this), dark) }
            .drawBackdrop(
                backdrop = backdrop,
                shape = { shape },
                effects = {
                    colorControls(brightness = 0f, contrast = 1f, saturation = 1.8f)
                    blur(4.dp.toPx())
                    lens(refractionHeight = 12.dp.toPx(), refractionAmount = 16.dp.toPx(), depthEffect = true)
                },
                highlight = null,
                shadow = null,
                onDrawSurface = {
                    if (dark) drawRect(Color.White.copy(alpha = 0.08f), blendMode = BlendMode.Plus)
                    else drawRect(Color.White.copy(alpha = 0.45f))
                    innerRim(shape.createOutline(size, layoutDirection, this), dark)
                },
            )
    ) { content() }
}

/** Whether floating controls are drawing glass (not the Material fallback). */
@Composable
fun glassActive(): Boolean =
    LocalGlassBackdrop.current != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && aaravgupta.cisum.perf.Perf.glassEnabled

/**
 * Vibrant (plus-lighter) glyphs for secondary content on dark glass: white at [alpha] added onto the
 * glass, so a glyph over a blue page reads light blue. Apply to the glyph's layer with
 * `graphicsLayer { blendMode = BlendMode.Plus }`.
 */
fun vibrantInk(alpha: Float = 0.55f) = Color.White.copy(alpha = alpha)

/** Dark line just outside the shape: 0.35 alpha over the curved ends, easing to 0.1 along the flat run. */
private fun DrawScope.outerLine(outline: Outline, dark: Boolean) {
    val end = (size.height / size.width).coerceAtMost(0.5f) // fraction of the width each curved end takes
    val hi = Color.Black.copy(alpha = if (dark) 0.35f else 0.18f)
    val lo = Color.Black.copy(alpha = if (dark) 0.10f else 0.05f)
    val brush = Brush.horizontalGradient(0f to hi, end * 0.5f to hi, end to lo, 1f - end to lo, 1f - end * 0.5f to hi, 1f to hi)
    // Centred on the edge: the glass covers the inner half, so only the outer half shows.
    drawOutline(outline, brush, style = Stroke(1.5.dp.toPx()))
}

/** Rim and glow inside the edge, brightening the colour under them, then a faint white floor. */
private fun DrawScope.innerRim(outline: Outline, dark: Boolean) {
    clipPath(Path().apply { addOutline(outline) }) {
        // Strokes centred on the edge and clipped to the shape: half of each width lands inside.
        drawOutline(outline, Color(0.375f, 0.375f, 0.375f), style = Stroke(5.dp.toPx()), alpha = 0.3f, blendMode = BlendMode.ColorDodge)
        drawOutline(outline, Color(0.583f, 0.583f, 0.583f), style = Stroke(1.5.dp.toPx()), alpha = 0.8f, blendMode = BlendMode.ColorDodge)
        drawOutline(outline, Color.White.copy(alpha = if (dark) 0.06f else 0.3f), style = Stroke(1.5.dp.toPx()), blendMode = BlendMode.Plus)
    }
}
