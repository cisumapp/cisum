package aaravgupta.cisum.ui.components

import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.WindowInsets
import aaravgupta.cisum.ui.theme.Cisum
import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import com.kyant.backdrop.backdrops.layerBackdrop
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * Aesthetics/UI/Media/PaletteScrollView.swift: the hero holds still while the content slides up
 * over it, dimming to 0.3 as it is covered; the page is painted in the palette's background
 * (easeOut 0.35). The 48 dp fade above the content meets the hero without a seam.
 */
@Composable
fun PaletteScrollView(
    palette: ImageColorPalette?,
    heroHeight: Dp,
    onBack: (() -> Unit)? = null,
    /** Toolbar buttons once the page has scrolled [scrolledPast]. */
    scrolledPast: Dp = Dp.Infinity,
    actions: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit = {},
    hero: @Composable () -> Unit,
    content: @Composable ColumnScope.() -> Unit,
) {
    val background by animateColorAsState(palette?.background ?: Cisum.colors.bg, IOSMotion.easeOut(0.35), label = "page")
    val scroll = rememberScrollState()
    val band = remember { RubberBand() }
    val heroPx = with(LocalDensity.current) { heroHeight.toPx() }
    PageBackground(palette?.background)
    val page = com.kyant.backdrop.backdrops.rememberLayerBackdrop()
    val scrolledPx = if (scrolledPast == Dp.Infinity) Float.MAX_VALUE else with(LocalDensity.current) { scrolledPast.toPx() }
    Box(Modifier.fillMaxSize().background(background)) {
        Column(Modifier.fillMaxSize().layerBackdrop(page).background(background).verticalScroll(scroll, band, flingBehavior = IOSFling).padding(bottom = 140.dp)) {
            Box(
                Modifier.fillMaxWidth().height(heroHeight).graphicsLayer {
                    // Move back down by as much as it scrolled, so it stays put.
                    translationY = scroll.value.toFloat()
                    // Pulled down: grow from the bottom edge, which keeps the top at the top.
                    val stretch = 1f + maxOf(band.offset.y, 0f) / heroPx
                    scaleX = stretch; scaleY = stretch
                    transformOrigin = androidx.compose.ui.graphics.TransformOrigin(0.5f, 1f)
                    alpha = 1f - (scroll.value / heroPx).coerceIn(0f, 1f) * 0.7f
                    clip = true
                },
            ) { hero() }
            Column(
                Modifier.fillMaxWidth()
                    .drawBehind {
                        drawRect(Brush.verticalGradient(listOf(background.copy(alpha = 0f), background), startY = -48.dp.toPx(), endY = 0f), Offset(0f, -48.dp.toPx()), Size(size.width, 48.dp.toPx()))
                    }
                    .background(background),
                content = content,
            )
        }
        val past by remember(scrolledPast) { androidx.compose.runtime.derivedStateOf { scroll.value > scrolledPx } }
        // iOS 26's top scroll edge effect, over the hero as well.
        val inset = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
        if (glassActive()) ProgressiveTopBlur(page, inset, 70.dp, tint = background.copy(alpha = 0.75f * (scroll.value / heroPx).coerceIn(0f, 1f))) { 1f }
        run {
            androidx.compose.runtime.CompositionLocalProvider(LocalGlassBackdrop provides page) {
                InlineNavigationBar("", onBack) {
                    androidx.compose.animation.AnimatedVisibility(past, enter = androidx.compose.animation.fadeIn(IOSMotion.spring(0.5, 0.85)), exit = androidx.compose.animation.fadeOut(IOSMotion.spring(0.5, 0.85))) {
                        GlassSurface {
                            // iOS 26 gathers a toolbar group into one capsule.
                            androidx.compose.foundation.layout.Row(horizontalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(12.dp), content = actions)
                        }
                    }
                }
            }
        }
    }
}
