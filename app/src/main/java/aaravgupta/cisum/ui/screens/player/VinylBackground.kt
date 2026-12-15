package aaravgupta.cisum.ui.screens.player

import aaravgupta.cisum.R
import aaravgupta.cisum.data.model.Track
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import coil.request.ImageRequest
import kotlinx.coroutines.delay
import kotlin.math.abs
import kotlin.math.exp

/**
 * The Vinyl theme's background: `PlayerBackground.swift` (expanded, `showsMotionArtwork == false`)
 * over Aesthetics `Vinyl.swift` and `ResponsiveLayout.VinylSizes`.
 *
 * iOS stacks material and an accent wash under the record, but `Vinyl` paints an opaque #101010,
 * so only the record, its shade and the two dims show. Those are what's drawn here.
 *
 * The accent is SwiftUI's `Color.gray`: `NowPlaying.accentColor` defaults to `.gray` and nothing
 * on iOS assigns it, so every song's record wears the same grey shade.
 */
@Composable
fun VinylPlayerBackground(
    artworkUrl: String?,
    isPlaying: Boolean,
    previous: Track?,
    next: Track?,
) {
    val accent = Color(0xFF808080)
    val rotation = rememberVinylSpin(isPlaying)

    BoxWithConstraints(Modifier.fillMaxSize().background(Color(0xFF101010))) {
        val w = maxWidth
        val h = maxHeight
        // ResponsiveLayout.VinylSizes(screenWidth:)
        val hero = w * 2.75f
        val side = w * 0.5f
        val slotWidth = w * 0.45f
        val labelInset = w * 0.04f
        val labelTop = w * 0.1f

        // Each slot is 0.45w wide; its ZStack is the 0.5w disc, centred in the slot, so it hangs
        // 0.025w over each side before the disc's own ±0.15w offset.
        val overhang = (side - slotWidth) / 2
        Box(Modifier.fillMaxWidth().offset(y = w * 0.09f)) {
            SideDisc(previous?.artworkUrl, side, Modifier.offset(x = -overhang - w * 0.15f))
            SideLabel(previous, Alignment.Start, Modifier.offset(x = -overhang + labelInset, y = labelTop))
            Box(Modifier.offset(x = w - slotWidth - overhang + w * 0.15f)) { SideDisc(next?.artworkUrl, side) }
            SideLabel(
                next, Alignment.End,
                Modifier.align(Alignment.TopEnd).offset(x = overhang - labelInset, y = labelTop),
            )
        }

        // The hero disc and its shade, centred at heroCenterY. The shade covers the disc's square
        // frame, not the circle: on iOS it is an unclipped overlay.
        val centerY = h * heroCenterRatio(h)
        Box(
            Modifier
                // Placed by hand: the disc is far bigger than the screen, and a constrained child
                // would be re-centred inside the screen instead of around heroCenterY.
                .layout { measurable, constraints ->
                    val side = hero.roundToPx()
                    val placeable = measurable.measure(Constraints.fixed(side, side))
                    layout(constraints.maxWidth, constraints.maxHeight) {
                        placeable.place((constraints.maxWidth - side) / 2, centerY.roundToPx() - side / 2)
                    }
                }
                .drawWithContent {
                    drawContent()
                    drawRect(
                        Brush.verticalGradient(
                            0f to Color.Transparent,
                            0.2f to Color.Transparent,
                            0.4f to accent.copy(alpha = 0.42f),
                            0.6f to accent.copy(alpha = 0.68f),
                            0.8f to accent.copy(alpha = 0.92f),
                            1f to Color.Black,
                        ),
                    )
                },
        ) {
            VinylDisk(size = hero, rotationDegrees = rotation, artworkUrl = artworkUrl)
        }

        // dimsBackdrop: black 0.1 (blurred past the edges, so even) and black 0.35.
        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.1f)))
        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.35f)))
    }
}

/** `Vinyl.heroCenterY(for:)`: 0.77 of the height up to 850 pt, 0.75 from 930 pt, linear between. */
private fun heroCenterRatio(height: Dp): Float {
    val v = height.value
    return when {
        v <= 850f -> 0.77f
        v >= 930f -> 0.75f
        else -> 0.77f - 0.02f * ((v - 850f) / 80f)
    }
}

/** A static side record holding the neighbouring track's cover, blurred to a colour (radius 100). */
@Composable
private fun SideDisc(url: String?, size: Dp, modifier: Modifier = Modifier) {
    Box(modifier) {
        VinylDiskFrame(size = size, rotationDegrees = { 0f }) {
            if (url != null) {
                AsyncImage(
                    model = ImageRequest.Builder(LocalContext.current).data(url).size(256).build(),
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize().blur(100.dp),
                )
            }
        }
    }
}

/** `Vinyl.sideLabel`: 17 pt title, caption subtitle, semibold white, at most 140 pt wide. */
@Composable
private fun SideLabel(track: Track?, alignment: Alignment.Horizontal, modifier: Modifier) {
    val title = track?.title?.trim().orEmpty()
    if (title.isEmpty()) return
    val subtitle = track?.artist?.trim().orEmpty()
    val align = if (alignment == Alignment.End) TextAlign.End else TextAlign.Start
    Column(modifier.widthIn(max = 140.dp), horizontalAlignment = alignment) {
        Text(title, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = align)
        if (subtitle.isNotEmpty()) {
            Text(subtitle, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = align)
        }
    }
}

/** `VinylDisk` with the cover (or the not-playing art) on the label. */
@Composable
internal fun VinylDisk(size: Dp, rotationDegrees: () -> Float, artworkUrl: String?) {
    VinylDiskFrame(size, rotationDegrees) {
        AsyncImage(
            // The hero record is ~2.75x the screen width; decoding the cover at that size is a
            // huge bitmap rotated every frame. 1024 px is sharp at this scale.
            model = ImageRequest.Builder(LocalContext.current)
                .data(artworkUrl?.takeIf { it.isNotBlank() }?.atArtworkSize(1024) ?: R.drawable.not_playing).size(1024).build(),
            contentDescription = stringResource(R.string.player_artwork),
            placeholder = painterResource(R.drawable.not_playing),
            error = painterResource(R.drawable.not_playing),
            contentScale = ContentScale.Crop,
            modifier = Modifier.fillMaxSize(),
        )
    }
}

/**
 * Aesthetics `VinylDisk`: content clipped to a circle (1 pt in), grooves at 0.5 (5 pt in), the gloss
 * overlay, all turning together; the centre label stays still on top.
 */
@Composable
private fun VinylDiskFrame(size: Dp, rotationDegrees: () -> Float, content: @Composable () -> Unit) {
    Box(Modifier.size(size), contentAlignment = Alignment.Center) {
        Box(Modifier.fillMaxSize().graphicsLayer { rotationZ = rotationDegrees() }) {
            Box(Modifier.fillMaxSize().padding(1.dp).clip(CircleShape)) { content() }
            Image(painterResource(R.drawable.vinyl_grooves), null, Modifier.fillMaxSize().padding(5.dp), contentScale = ContentScale.Crop, alpha = 0.5f)
            Image(painterResource(R.drawable.vinyl_overlay), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        }
        Image(painterResource(R.drawable.vinyl_center), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
    }
}

/**
 * `VinylSpin`: 35°/s, spun up and coasted down exponentially (τ 0.6 s up, 0.67 s down), the angle
 * continuous across play/pause. The frame clock runs only while the record turns, and stops ~6τ
 * after a pause. The angle is read in the draw phase, so the spin never recomposes.
 */
@Composable
internal fun rememberVinylSpin(isPlaying: Boolean): () -> Float {
    val spin = remember { VinylSpin() }
    var now by remember { mutableLongStateOf(System.nanoTime()) }
    var turning by remember { mutableStateOf(false) }
    LaunchedEffect(isPlaying) {
        spin.sync(System.nanoTime(), isPlaying)
        if (isPlaying) {
            turning = true
        } else {
            delay((VinylSpin.TAU_STOP * 6 * 1000).toLong())
            turning = false
        }
    }
    LaunchedEffect(turning) {
        while (turning) withFrameNanos { now = it }
    }
    return { spin.rotation(if (turning) now else System.nanoTime()).toFloat() }
}

internal class VinylSpin {
    private var startAngle = 0.0
    private var startNanos: Long? = null
    private var startSpeed = 0.0
    private var targetSpeed = 0.0
    private var tau = TAU_STOP

    fun rotation(nanos: Long): Double {
        val t0 = startNanos ?: return startAngle
        val elapsed = maxOf((nanos - t0) / 1e9, 0.0)
        val delta = startSpeed - targetSpeed
        if (abs(delta) < 0.0001) return startAngle + targetSpeed * elapsed
        return startAngle + targetSpeed * elapsed + delta * tau * (1 - exp(-elapsed / tau))
    }

    private fun speed(nanos: Long): Double {
        val t0 = startNanos ?: return 0.0
        val elapsed = maxOf((nanos - t0) / 1e9, 0.0)
        val delta = startSpeed - targetSpeed
        if (abs(delta) < 0.0001) return targetSpeed
        return targetSpeed + delta * exp(-elapsed / tau)
    }

    fun sync(nanos: Long, isPlaying: Boolean) {
        val angle = rotation(nanos)
        val speed = speed(nanos)
        startAngle = angle
        startNanos = nanos
        startSpeed = speed
        targetSpeed = if (isPlaying) MAX_SPEED else 0.0
        tau = if (isPlaying) TAU_START else TAU_STOP
    }

    companion object {
        const val MAX_SPEED = 35.0
        const val TAU_START = 0.6
        const val TAU_STOP = 0.67
    }
}
