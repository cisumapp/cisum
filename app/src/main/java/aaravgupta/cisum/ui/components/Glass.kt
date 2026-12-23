package aaravgupta.cisum.ui.components

import aaravgupta.cisum.ui.theme.Cisum
import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.shape.CornerBasedShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.GraphicsLayerScope
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.positionOnScreen
import androidx.compose.ui.unit.Density
import com.kyant.backdrop.Backdrop
import com.kyant.backdrop.backdrops.rememberCanvasBackdrop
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
import com.kyant.backdrop.highlight.Highlight
import com.kyant.backdrop.shadow.Shadow
import com.kyant.backdrop.drawBackdrop
import com.kyant.backdrop.effects.blur
import com.kyant.backdrop.effects.colorControls
import com.kyant.backdrop.effects.lens
import com.kyant.shapes.Capsule

/** What floating controls bend: the page layer under them, recorded once. */
val LocalGlassBackdrop = staticCompositionLocalOf<Backdrop?> { null }

/** The whole app's page layer, for menus and alerts opened from inside a page (which cannot float over itself). */
val LocalPageBackdrop = staticCompositionLocalOf<LayerBackdrop?> { null }

/**
 * Glass that scrolls with its page, or sits in a sheet: it lies on plain [color], so it needs no sample
 * of the screen, only the wash, rim and shadow over that colour.
 */
@Composable
fun GlassOn(color: Color, content: @Composable () -> Unit) {
    val plain = rememberCanvasBackdrop { drawRect(color) }
    CompositionLocalProvider(LocalGlassBackdrop provides plain, content = content)
}

/**
 * A page layer seen from another window (a menu or an alert). The library lines layers up by their place
 * in the window, so here it is by place on the screen, where every recorded page starts at the corner.
 */
private class WindowBackdrop(private val page: LayerBackdrop, private val base: Color) : Backdrop {
    override val isCoordinatesDependent = true

    override fun DrawScope.drawBackdrop(density: Density, coordinates: LayoutCoordinates?, layerBlock: (GraphicsLayerScope.() -> Unit)?) {
        drawRect(base)
        val at = coordinates?.takeIf { it.isAttached }?.positionOnScreen() ?: return
        translate(-at.x, -at.y) { drawLayer(page.graphicsLayer) }
    }
}

/**
 * The panel of a menu or an alert: iOS 26's frosted glass, thicker than a control's so its text always
 * reads. The Material panel where there is no glass.
 */
@Composable
fun Modifier.glassPanel(shape: CornerBasedShape): Modifier {
    val c = Cisum.colors
    val page = LocalGlassBackdrop.current as? LayerBackdrop ?: LocalPageBackdrop.current
    if (page == null || !glassActive()) return background(c.surfaceElevated, shape)
    val backdrop = remember(page, c.surfaceBackground) { WindowBackdrop(page, c.surfaceBackground) }
    val wash = c.surfaceElevated.copy(alpha = if (c.isDark) 0.62f else 0.72f)
    return drawBackdrop(
        backdrop = backdrop,
        shape = { shape },
        effects = {
            colorControls(saturation = 1.5f)
            blur(20.dp.toPx())
            lens(refractionHeight = 20.dp.toPx(), refractionAmount = 24.dp.toPx(), depthEffect = true)
        },
        highlight = { if (c.isDark) Highlight.Default else Highlight.Default.copy(alpha = 0.55f) },
        shadow = null,
        onDrawSurface = { drawRect(wash) },
    )
}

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
fun GlassSurface(
    modifier: Modifier = Modifier,
    shape: Shape = GlassCapsule,
    /** Over the glass in place of the white lift: the player's pills pass their own faint white. */
    tint: Color? = null,
    /** iOS's `.clear` variant: the lifted lens, no body tint, a stronger bend. */
    clear: Boolean = false,
    content: @Composable () -> Unit,
) {
    val dark = Cisum.colors.isDark
    val backdrop = LocalGlassBackdrop.current
    if (backdrop == null || !glassActive()) {
        Box(modifier.shadow(8.dp, shape).background(tint ?: if (dark) Color(0xFF26262C) else Cisum.colors.elevatedSurface, shape)) { content() }
        return
    }
    // The glass is a layer behind the content, not a clip around it, so a lens that lifts past
    // the bar's edge (the selection, pressed) still draws whole.
    Box(modifier) {
        Box(Modifier.matchParentSize().cisumGlass(backdrop, shape, dark, tint, clear))
        content()
    }
}

/**
 * cisum's glass: BitChord's body (8 dp blur, 1.5 saturation, 24 dp edge lens, a 40% #FAFAFA /
 * #121212 wash, default rim and shadow) with CisumGlass.swift's clear lens for the pressed
 * selection (lighter blur, a stronger bend, only a faint white over it).
 */
private fun Modifier.cisumGlass(backdrop: Backdrop, shape: Shape, dark: Boolean, tint: Color?, clear: Boolean): Modifier {
    // The lens only takes corner-based shapes; the continuous capsule becomes a 50% round rect.
    val glassShape = shape as? androidx.compose.foundation.shape.CornerBasedShape
        ?: androidx.compose.foundation.shape.RoundedCornerShape(percent = 50)
    val wash = tint ?: if (clear) Color.White.copy(alpha = 0.08f)
        else if (dark) Color(0xFF121212).copy(alpha = 0.4f) else Color(0xFFFFFEEA).copy(alpha = 0.62f)
    return drawBackdrop(
        backdrop = backdrop,
        shape = { glassShape },
        effects = {
            colorControls(saturation = 1.5f)
            blur((if (clear) 4 else 8).dp.toPx())
            lens(
                refractionHeight = (if (clear) 26 else 24).dp.toPx(),
                refractionAmount = 24.dp.toPx(),
                depthEffect = true,
            )
        },
        highlight = { if (dark) Highlight.Default else Highlight.Default.copy(alpha = 0.55f) },
        shadow = { if (dark) Shadow.Default else Shadow(radius = 28.dp, offset = androidx.compose.ui.unit.DpOffset(0.dp, 8.dp), color = Color.Black.copy(alpha = 0.09f)) },
        onDrawSurface = { drawRect(wash) },
    )
}

/** Whether floating controls are drawing glass (not the Material fallback). */
@Composable
fun glassActive(): Boolean =
    Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && aaravgupta.cisum.perf.Perf.glassEnabled

/**
 * Vibrant (plus-lighter) glyphs for secondary content on dark glass: white at [alpha] added onto the
 * glass, so a glyph over a blue page reads light blue. Apply to the glyph's layer with
 * `graphicsLayer { blendMode = BlendMode.Plus }`.
 */
fun vibrantInk(alpha: Float = 0.55f) = Color.White.copy(alpha = alpha)
