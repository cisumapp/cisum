package aaravgupta.cisum.ui.screens.player

import aaravgupta.cisum.ui.components.IOSMotion
import aaravgupta.cisum.ui.components.ImageColorExtractor
import aaravgupta.cisum.ui.components.rememberPalette
import android.provider.Settings
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage

/** The system's "Remove animations", Android's Reduce Motion. */
@Composable
fun reduceMotion(): Boolean {
    val context = LocalContext.current
    return remember { Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
}

/**
 * PlayerBackground.swift `CoverHero`: the cover filling the top 62 % of the player and fading into
 * its own edge colour, breathing (CoverMotion) and optionally drawn as ASCII. When a video takes
 * over, the cover softens and fades out (smooth 0.45); the backdrop colour eases in 0.5 s.
 */
@Composable
fun CoverHero(
    url: String?,
    showsCover: Boolean,
    ascii: Boolean,
    asciiCellHeight: Double,
    grain: Double,
    speed: Double,
    animates: Boolean,
    modifier: Modifier = Modifier,
) {
    val palette = rememberPalette(url)
    val edge = palette?.background
    val backdrop by animateColorAsState(edge ?: Color.Black, IOSMotion.easeInOut(0.5), label = "backdrop")
    // A light edge (a white cover) would sink the player's white text: dim it to stay readable.
    val dim = if (edge != null && ImageColorExtractor.perceivedBrightness(edge) > 125) 0.45f else 0f
    val shown by animateFloatAsState(if (showsCover) 1f else 0f, IOSMotion.smooth(0.45), label = "cover")
    val blur by animateDpAsState(if (showsCover) 0.dp else 24.dp, IOSMotion.smooth(0.45), label = "blur")
    val still = reduceMotion()

    BoxWithConstraints(modifier.fillMaxSize().background(backdrop).background(Color.Black.copy(alpha = dim))) {
        Box(
            Modifier
                .fillMaxWidth()
                .height(maxHeight * 0.62f)
                .align(Alignment.TopCenter)
                .graphicsLayer { alpha = shown; compositingStrategy = CompositingStrategy.Offscreen }
                .then(if (blur > 0.dp) Modifier.blur(blur) else Modifier)
                // The last 30 % fades into the backdrop.
                .drawWithContent {
                    drawContent()
                    drawRect(Brush.verticalGradient(0.7f to Color.Black, 1f to Color.Transparent), blendMode = BlendMode.DstIn)
                },
        ) {
            Box(
                Modifier.fillMaxSize().coverEffects(
                    motion = !still, paused = !animates || !showsCover, grain = grain, speed = speed,
                    ascii = ascii, asciiCell = DpSize((asciiCellHeight * 2 / 3).dp, asciiCellHeight.dp),
                ),
            ) {
                AsyncImage(url?.atArtworkSize(1024), null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            }
        }
    }
}
