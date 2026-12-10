package aaravgupta.cisum.ui.components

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
 *
 * ponytail: no pull-down stretch. Compose's verticalScroll has no overscroll offset to read;
 * Android's stretch overscroll covers it. Add with a nested-scroll connection if wanted.
 */
@Composable
fun PaletteScrollView(
    palette: ImageColorPalette?,
    heroHeight: Dp,
    hero: @Composable () -> Unit,
    content: @Composable ColumnScope.() -> Unit,
) {
    val background by animateColorAsState(palette?.background ?: Cisum.colors.bg, IOSMotion.easeOut(0.35), label = "page")
    val scroll = rememberScrollState()
    val heroPx = with(LocalDensity.current) { heroHeight.toPx() }
    Box(Modifier.fillMaxSize().background(background)) {
        Column(Modifier.fillMaxSize().verticalScroll(scroll).padding(bottom = 140.dp)) {
            Box(
                Modifier.fillMaxWidth().height(heroHeight).graphicsLayer {
                    // Move back down by as much as it scrolled, so it stays put.
                    translationY = scroll.value.toFloat()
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
    }
}
