package aaravgupta.cisum.ui.components

import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.util.lerp
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

/**
 * The player's open and close, as iOS 26's `.navigationTransition(.zoom(sourceID: miniPlayer))`
 * on a full-screen cover draws it (PlayerZoomTransition.swift / RootView).
 *
 * `progress` runs 0 (the mini player) to 1 (full screen). The mini player reads it to hide while
 * the cover is up, and reports its frame as `source`.
 */
class PlayerZoomState {
    val progress = Animatable(0f)
    var source by mutableStateOf<Rect?>(null)
}

/**
 * Measured off the iOS 27 simulator: a rounded card grows out of the pill's frame to the screen,
 * corners tightening as it lands, the player sharpening out of a blur while the pill's own content
 * fades; the page behind dims and stays put. Dragging down shrinks the card under the finger; let
 * go past a fifth of the screen (or flick) and it zooms back into the pill.
 * Spring measured at about half a second with no overshoot both ways.
 */
@Composable
fun PlayerZoomCover(
    state: PlayerZoomState,
    expanded: Boolean,
    onDismiss: () -> Unit,
    mini: @Composable () -> Unit,
    content: @Composable () -> Unit,
) {
    val drag = remember { Animatable(0f) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(expanded) {
        if (expanded) {
            drag.snapTo(0f)
            state.progress.animateTo(1f, IOSMotion.spring(0.5, 0.9))
        } else {
            launch { drag.animateTo(0f, IOSMotion.spring(0.5, 0.9)) }
            state.progress.animateTo(0f, IOSMotion.spring(0.5, 0.9))
        }
    }
    val p = state.progress.value
    if (p <= 0f && !expanded) return

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val density = LocalDensity.current
        val w = constraints.maxWidth.toFloat()
        val h = constraints.maxHeight.toFloat()
        // Before the pill has been measured (a song tapped with nothing playing), its usual place.
        val src = state.source ?: with(density) {
            Rect(21.dp.toPx(), h - 139.dp.toPx(), w - 21.dp.toPx(), h - 91.dp.toPx())
        }
        // The full-screen frame, shrunk and lowered by the drag.
        val d = drag.value
        val dragScale = (1f - d / h * 0.5f).coerceIn(0.6f, 1f)
        val target = Rect(
            offset = Offset((w - w * dragScale) / 2, d * 0.5f),
            size = Size(w * dragScale, h * dragScale),
        )
        val rect = Rect(
            lerp(src.left, target.left, p), lerp(src.top, target.top, p),
            lerp(src.right, target.right, p), lerp(src.bottom, target.bottom, p),
        )
        val pill = src.height / 2
        val screenCorner = with(density) { 48.dp.toPx() }
        val radius = if (p >= 1f && d == 0f) 0f else lerp(pill, screenCorner, p.coerceIn(0f, 1f))

        // The page behind dims as the card covers it.
        Box(Modifier.fillMaxSize().graphicsLayer { alpha = p.coerceIn(0f, 1f) }.background(Color.Black.copy(alpha = 0.22f)))

        val velocity = remember { VelocityTracker() }
        // The player at full size, scaled by width into the card and clipped to its height.
        Box(
            Modifier
                .fillMaxSize()
                .graphicsLayer {
                    val s = rect.width / w
                    transformOrigin = TransformOrigin(0f, 0f)
                    scaleX = s; scaleY = s
                    translationX = rect.left; translationY = rect.top
                    clip = true
                    shape = CardShape(rect.height / s, radius / s)
                    val blur = (1f - p).coerceIn(0f, 1f) * 24.dp.toPx()
                    renderEffect = if (blur > 0.5f) BlurEffect(blur, blur, TileMode.Clamp) else null
                }
                .pointerInput(Unit) {
                    detectVerticalDragGestures(
                        onDragStart = { velocity.resetTracking() },
                        onVerticalDrag = { change, dy ->
                            velocity.addPosition(change.uptimeMillis, change.position)
                            scope.launch { drag.snapTo((drag.value + dy).coerceAtLeast(0f)) }
                        },
                        onDragEnd = {
                            val flick = velocity.calculateVelocity().y > 1500f
                            if (flick || drag.value > h * 0.2f) onDismiss()
                            else scope.launch { drag.animateTo(0f, IOSMotion.spring(0.5, 0.9)) }
                        },
                        onDragCancel = { scope.launch { drag.animateTo(0f) } },
                    )
                }
        ) { content() }

        // The pill's own face, riding the card's top edge and fading as it grows.
        val miniAlpha = (1f - p / 0.35f).coerceIn(0f, 1f)
        if (miniAlpha > 0f) {
            with(density) {
                Box(
                    Modifier
                        .offset { IntOffset(rect.left.roundToInt(), rect.top.roundToInt()) }
                        .size(rect.width.toDp(), src.height.toDp())
                        .graphicsLayer { alpha = miniAlpha }
                ) { mini() }
            }
        }
    }
}

/** A rounded rectangle the card's height, at the top of the full-size player. */
private class CardShape(private val height: Float, private val radius: Float) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density) =
        Outline.Rounded(RoundRect(0f, 0f, size.width, height.coerceAtMost(size.height), CornerRadius(radius)))
}
