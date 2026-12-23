package aaravgupta.cisum.ui.components

import aaravgupta.cisum.ui.theme.Cisum
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

/**
 * Where an open card draws its cover: over the tab content, under the tab bar and mini player
 * (iOS `universalOverlay(layer: .tab)`). cisumApp puts [CardOverlay] right after the NavHost.
 */
class CardOverlayHost {
    var content by mutableStateOf<(@Composable () -> Unit)?>(null)
    /** The card whose cover is up; it hides itself only then, so no frame shows neither. */
    var owner by mutableStateOf<Any?>(null)
}

val LocalCardOverlay = staticCompositionLocalOf { CardOverlayHost() }

@Composable
fun CardOverlay(host: CardOverlayHost) { host.content?.invoke() }

/** CardStyle.swift: the card dips to 0.95 while pressed, 0.15 s each way. */
@Composable
fun Modifier.cardPress(interaction: MutableInteractionSource): Modifier {
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.95f else 1f, IOSMotion.easeInOut(0.15), label = "cardPress")
    return graphicsLayer { scaleX = scale; scaleY = scale }
}

/**
 * Aesthetics/Cards/CardOpenTransition.swift. Tapping the card hides it and opens a full-screen
 * cover whose hero grows from the card's frame to the screen width × (width + 50), with the
 * content fading in under it (TransitionConfig: smooth 0.3). Dragging down from the top, or
 * right from the left 60 dp (× 1.2), shrinks it by up to 0.2; let go under 0.95 and it closes.
 * Back closes it too.
 *
 * ponytail: corner radius 0 both ends (the card's is 0; the screen's corners hide the other),
 * no `buttonScale` (cards here are never drawn inside a scaled container).
 */
@Composable
fun CardOpenTransition(
    modifier: Modifier = Modifier,
    backgroundColor: Color? = null,
    hero: @Composable (expanded: Boolean) -> Unit,
    content: @Composable (dismiss: () -> Unit) -> Unit,
) {
    val host = LocalCardOverlay.current
    var open by remember { mutableStateOf(false) }
    var source by remember { mutableStateOf(Rect.Zero) }
    val interaction = remember { MutableInteractionSource() }
    val token = remember { Any() }
    Box(
        modifier
            .onGloballyPositioned { source = it.boundsInRoot() }
            .cardPress(interaction)
            .clickable(interaction, null) { open = true },
    ) { if (!(open && host.owner === token)) hero(false) }

    if (open) {
        // Re-set each composition so the cover sees a palette that arrives after opening.
        SideEffect {
            host.content = { CardCover(source, backgroundColor, hero, content) { open = false } }
            host.owner = token
        }
        DisposableEffect(Unit) { onDispose { host.content = null; host.owner = null } }
    }
}

@Composable
private fun CardCover(
    source: Rect,
    backgroundColor: Color?,
    hero: @Composable (Boolean) -> Unit,
    content: @Composable (() -> Unit) -> Unit,
    onClosed: () -> Unit,
) {
    val spec = IOSMotion.smooth<Float>(0.3)
    val progress = remember { Animatable(0f) }
    val drag = remember { Animatable(1f) }
    var expanded by remember { mutableStateOf(false) }
    var dismissing by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val scroll = rememberScrollState()
    val bg = backgroundColor ?: Cisum.colors.bg

    fun dismiss() {
        if (dismissing) return
        dismissing = true
        expanded = false
        scope.launch {
            launch { drag.animateTo(1f, spec) }
            progress.animateTo(0f, spec)
            onClosed()
        }
    }

    PageBackground(if (dismissing) null else backgroundColor)
    LaunchedEffect(Unit) {
        expanded = true
        progress.animateTo(1f, spec)
    }
    BackHandler { dismiss() }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val density = LocalDensity.current
        val w = constraints.maxWidth.toFloat()
        val h = constraints.maxHeight.toFloat()
        val detailHeight = w + with(density) { 50.dp.toPx() }
        fun dragTo(translation: Float) = scope.launch { drag.snapTo(1f - (translation / detailHeight).coerceIn(0f, 1f) * 0.2f) }
        fun release() = if (drag.value < 0.95f) dismiss() else scope.launch { drag.animateTo(1f, spec) }.let {}

        // Pulling down at the top shrinks the cover instead of scrolling.
        val pull = remember {
            object : NestedScrollConnection {
                var pulled = 0f
                override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
                    if (pulled <= 0f || available.y >= 0f) return Offset.Zero
                    val used = maxOf(available.y, -pulled)
                    pulled += used
                    dragTo(pulled)
                    return Offset(0f, used)
                }
                override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
                    if (available.y <= 0f || source != NestedScrollSource.UserInput) return Offset.Zero
                    pulled += available.y
                    dragTo(pulled)
                    return Offset(0f, available.y)
                }
                override suspend fun onPreFling(available: Velocity): Velocity {
                    if (pulled <= 0f) return Velocity.Zero
                    pulled = 0f
                    release()
                    return available
                }
            }
        }

        val p = progress.value
        val heroW = source.width + (w - source.width) * p
        val heroH = source.height + (detailHeight - source.height) * p
        val heroX = source.left * (1 - p)
        val heroY = source.top * (1 - p)
        // Collapsed, the mask keeps a margin of 0.3 × the card's width: the playlist cover's fan
        // draws past the card, and a mask cut to the card clipped it mid-close.
        val bleed = source.width * 0.3f * (1 - p)
        val mask = Rect(
            (source.left - bleed) * (1 - p),
            (source.top - bleed) * (1 - p),
            source.right + bleed + (w - source.right - bleed) * p,
            source.bottom + bleed + (h - source.bottom - bleed) * p,
        )

        Box(
            Modifier
                .fillMaxSize()
                .graphicsLayer { scaleX = drag.value; scaleY = drag.value }
                .drawWithContent { clipRect(mask.left, mask.top, mask.right, mask.bottom) { this@drawWithContent.drawContent() } }
                .pointerInput(Unit) {
                    var edge = false
                    var tx = 0f
                    detectHorizontalDragGestures(
                        onDragStart = { edge = it.x < 60.dp.toPx(); tx = 0f },
                        onDragEnd = { if (edge) release() },
                        onDragCancel = { if (edge) release() },
                    ) { _, dx -> if (edge) { tx += dx * 1.2f; dragTo(tx) } }
                },
        ) {
            Box(Modifier.fillMaxSize().graphicsLayer { alpha = p }.background(bg))
            Column(Modifier.fillMaxSize().nestedScroll(pull).verticalScroll(scroll, flingBehavior = IOSFling)) {
                with(density) {
                    Box(Modifier.fillMaxWidth().height(heroH.toDp())) {
                        Box(
                            Modifier
                                .offset { IntOffset(heroX.roundToInt(), heroY.roundToInt()) }
                                .size(heroW.toDp(), heroH.toDp())
                                .graphicsLayer {
                                    // Collapsing, the hero holds its place on screen however far the page scrolled;
                                    // open, it scrolls away and stays just above once fully out (visualEffect).
                                    translationY = if (!expanded) scroll.value.toFloat()
                                    else maxOf(0f, scroll.value - (heroH + 10.dp.toPx()))
                                },
                        ) { hero(expanded) }
                    }
                }
                Box(Modifier.graphicsLayer { alpha = p }) { content(::dismiss) }
            }
        }
    }
}
