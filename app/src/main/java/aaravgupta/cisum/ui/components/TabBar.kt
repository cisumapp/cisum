package aaravgupta.cisum.ui.components

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.service.PlaybackStateSnapshot
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.FastForward
import androidx.compose.material.icons.filled.FastRewind
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.max
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.roundToInt

class TabItem(val title: String, val icon: ImageVector)

/**
 * iOS's glass capsule for the bar, its circles and the mini player (see `Modifier.glass`).
 */
@Composable
fun BarSurface(modifier: Modifier = Modifier, shape: Shape = GlassCapsule, content: @Composable () -> Unit) {
    GlassSurface(modifier, shape, content = content)
}

/**
 * Aesthetics' `iOS26TabBar` with `iOSTabView`'s bottom accessory (the mini player) above it.
 *
 * Three states, as iOS draws them: the tab pill and the round Search button; in Search, the pill
 * collapses to a circle holding the last tab and the button opens into the field; with the keyboard
 * up the circle goes and a close button takes the right. The lens behind the selected tab can be
 * dragged across the pill. ponytail: no velocity squash on the lens.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun TabBar(
    tabs: List<TabItem>,
    selected: Int,
    lastSelected: Int,
    searching: Boolean,
    query: String,
    onQueryChange: (String) -> Unit,
    onSubmit: () -> Unit,
    onSelect: (Int) -> Unit,
    onSearch: () -> Unit,
    onCloseSearch: () -> Unit,
    accessory: (@Composable () -> Unit)?,
    modifier: Modifier = Modifier,
    /** iOSTabView's `tabBarVisibility`: scrolling down hides the bar; the accessory stays. */
    barVisible: Boolean = true,
) {
    val c = Cisum.colors
    val s = layoutScale()
    val keyboard = searching && WindowInsets.isImeVisible
    val navBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    val spring = tabSpring<androidx.compose.ui.unit.Dp>()

    Column(modifier.fillMaxWidth().windowInsetsPadding(WindowInsets.ime)) {
        // ResponsiveLayout.AccessoryOffsets: 48 tall, 21 in from the sides (28 in Search), 8 above
        // the bar (18 over Search's shorter field); hidden while typing.
        AnimatedVisibility(
            accessory != null && !keyboard,
            enter = fadeIn() + slideInVertically { it / 2 },
            exit = fadeOut() + slideOutVertically { it / 2 },
        ) {
            val inset by animateDpAsState(if (searching) 28.dp else 21.dp, spring, label = "accessoryInset")
            val gap by animateDpAsState(if (searching) 18.dp else 8.dp, spring, label = "accessoryGap")
            // With the bar hidden the accessory drops to the screen's edge (AccessoryOffsets' hidden state).
            val drop by animateDpAsState(
                if (barVisible || searching) 0.dp else max(21.dp, navBottom + 8.dp),
                spring(dampingRatio = 0.78f, stiffness = 273f), label = "accessoryDrop",
            )
            Box(Modifier.padding(horizontal = inset).padding(bottom = gap + drop).height(48.dp)) { accessory?.invoke() }
        }

        // `.move(edge: .bottom).combined(with: .opacity)` on `.spring(response: 0.4, dampingFraction: 0.82)`.
        val barSpring = spring<IntSize>(dampingRatio = 0.82f, stiffness = 247f)
        AnimatedVisibility(
            barVisible || searching,
            enter = expandVertically(barSpring, Alignment.Top) + slideInVertically(spring(dampingRatio = 0.82f, stiffness = 247f)) { it } + fadeIn(spring(dampingRatio = 0.82f, stiffness = 247f)),
            exit = shrinkVertically(barSpring, Alignment.Top) + slideOutVertically(spring(dampingRatio = 0.82f, stiffness = 247f)) { it } + fadeOut(spring(dampingRatio = 0.82f, stiffness = 247f)),
        ) {
        BoxWithConstraints(
            Modifier
                .fillMaxWidth()
                // iOS sits the bar 21 pt off the screen's edge; Android keeps it clear of the nav bar.
                .padding(bottom = if (keyboard) 10.dp * s else max(21.dp, navBottom + 8.dp))
        ) {
            val hPad by animateDpAsState(
                when { keyboard -> 10.dp * s; searching -> 25.dp * s; else -> 21.dp * s }, spring, label = "hPad",
            )
            val width = maxWidth - hPad * 2
            val item = (width / tabs.size).coerceIn(60.dp * s, 90.dp * s)
            val full = 62.dp * s // 56 plus the 3 pt padding round the pill and the button
            val small = 45.dp * s
            val tabsW by animateDpAsState(
                when { keyboard -> 0.dp; searching -> small; else -> item * tabs.size + 6.dp * s }, spring, label = "tabsW",
            )
            val gap1 by animateDpAsState(if (keyboard) 0.dp else 12.dp, spring, label = "gap")
            val height by animateDpAsState(if (searching) small else full, spring, label = "height")
            val closeW by animateDpAsState(if (keyboard) small + 12.dp else 0.dp, spring, label = "closeW")
            val searchW by animateDpAsState(
                if (searching) width - tabsW - gap1 - closeW else full, spring, label = "searchW",
            )

            Row(Modifier.padding(horizontal = hPad).fillMaxWidth(), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.Bottom) {
                if (tabsW > 0.5.dp) {
                    val tabsAlpha by animateFloatAsState(if (keyboard) 0f else 1f, label = "tabsAlpha")
                    BarSurface(Modifier.width(tabsW).height(height).graphicsLayer { alpha = tabsAlpha }) {
                        Crossfade(searching, label = "tabsCollapse") { collapsed ->
                            if (collapsed) {
                                val tab = tabs[lastSelected]
                                Box(Modifier.fillMaxSize().clickable(onClick = onCloseSearch), contentAlignment = Alignment.Center) {
                                    Icon(tab.icon, tab.title, tint = c.textPrimary, modifier = Modifier.size(26.dp))
                                }
                            } else {
                                TabPill(tabs, selected, item, 56.dp * s, onSelect)
                            }
                        }
                    }
                }
                Spacer(Modifier.width(gap1))
                SearchField(searching, searchW, height, s, query, onQueryChange, onSubmit, onSearch)
                if (closeW > 0.5.dp) {
                    Spacer(Modifier.width(12.dp))
                    val focus = LocalFocusManager.current
                    BarSurface(Modifier.size(height).clickable { focus.clearFocus(); onCloseSearch() }) {
                        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                            Icon(Icons.Filled.Close, "Close", tint = c.textPrimary, modifier = Modifier.size(26.dp))
                        }
                    }
                }
            }
        }
        }
    }
}

/** iOS26TabBar's `bouncyAnimation` before iOS 26: `.smooth(duration: 0.35, extraBounce: 0.185)`. */
internal fun <T> tabSpring() = IOSMotion.smooth<T>(0.35, 0.185)

/**
 * iOS26TabBar's tabs over the selection lens. The lens follows the finger from the first pixel;
 * pressed it lifts 1.2× into clear glass and squashes with the finger's speed (stretch 1 + 0.2 ×
 * min(|v| / 1200, 1), on a 0.3 / 0.55 spring); the tab under it magnifies 1.15×. Let go and it
 * springs to the tab it is over. At rest it is a faint capsule: white 10% dark, black 7.5% light.
 */
@Composable
private fun TabPill(tabs: List<TabItem>, selected: Int, item: androidx.compose.ui.unit.Dp, itemH: androidx.compose.ui.unit.Dp, onSelect: (Int) -> Unit) {
    val c = Cisum.colors
    val density = LocalDensity.current
    val px = with(density) { item.toPx() }
    val lens = remember { Animatable(selected.coerceAtLeast(0) * px) }
    val squash = remember { Animatable(0f) }
    var active by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(selected, px) { if (selected >= 0 && !active) lens.animateTo(selected * px, tabSpring()) }
    val lift by animateFloatAsState(if (active) 1.2f else 1f, tabSpring(), label = "lift")
    val pressed by animateFloatAsState(if (active) 1f else 0f, tabSpring(), label = "pressed")
    val lensIndex = (lens.value / px).roundToInt()

    Box(
        Modifier
            .padding(3.dp)
            .pointerInput(tabs.size, px) {
                awaitEachGesture {
                    val down = awaitFirstDown()
                    active = true
                    val start = lens.value
                    val velocity = androidx.compose.ui.input.pointer.util.VelocityTracker()
                    velocity.addPosition(down.uptimeMillis, down.position)
                    var moved = 0f
                    var pointer = down
                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (!change.pressed) { pointer = change; break }
                        velocity.addPosition(change.uptimeMillis, change.position)
                        moved = change.position.x - down.position.x
                        if (abs(moved) > viewConfiguration.touchSlop) change.consume()
                        // The lens is the finger: snapped, never animated, while it is down.
                        val vx = with(density) { velocity.calculateVelocity().x.toDp().value }
                        scope.launch { lens.snapTo((start + moved).coerceIn(0f, (tabs.size - 1) * px)) }
                        scope.launch { squash.animateTo(kotlin.math.min(abs(vx) / 1200f, 1f), spring(dampingRatio = 0.55f, stiffness = 438f)) }
                        pointer = change
                    }
                    active = false
                    scope.launch { squash.animateTo(0f, spring(dampingRatio = 0.55f, stiffness = 438f)) }
                    // A tap picks the tab under the finger; a scrub picks where the lens landed.
                    val landing = if (abs(moved) <= viewConfiguration.touchSlop) (pointer.position.x / px).toInt()
                    else (lens.value / px).roundToInt()
                    val index = landing.coerceIn(0, tabs.size - 1)
                    scope.launch { lens.animateTo(index * px, tabSpring()) }
                    onSelect(index)
                }
            }
    ) {
        Box(
            Modifier
                .offset { IntOffset(lens.value.roundToInt(), 0) }
                .size(item, itemH)
                .graphicsLayer {
                    val stretch = 1f + 0.2f * squash.value
                    scaleX = lift * stretch
                    scaleY = lift / stretch
                    alpha = if (selected < 0 && !active) 0f else 1f
                }
        ) {
            Box(
                Modifier.fillMaxSize().graphicsLayer { alpha = 1f - pressed }
                    .background(if (c.isDark) Color.White.copy(alpha = 0.10f) else Color.Black.copy(alpha = 0.075f), GlassCapsule)
            )
            if (pressed > 0f) {
                GlassSurface(Modifier.fillMaxSize().graphicsLayer { alpha = pressed }, GlassCapsule, clear = true) {}
            }
        }
        Row {
            tabs.forEachIndexed { i, tab ->
                val magnify by animateFloatAsState(if (active && lensIndex == i) 1.15f else 1f, tabSpring(), label = "magnify")
                Column(
                    Modifier.size(item, itemH).graphicsLayer { scaleX = magnify; scaleY = magnify },
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterVertically),
                ) {
                    // Tokens, as Aesthetics: the selection is marked by the lens, not an accent.
                    val tint = if (i == selected) c.textPrimary else c.textSecondary
                    Icon(tab.icon, null, tint = tint, modifier = Modifier.size(24.dp))
                    Text(tab.title, style = IOSFont.caption2, color = tint, maxLines = 1)
                }
            }
        }
    }
}

/** The round Search button, which opens into the field while Search is the tab. */
@Composable
private fun SearchField(
    searching: Boolean,
    width: androidx.compose.ui.unit.Dp,
    height: androidx.compose.ui.unit.Dp,
    s: Float,
    query: String,
    onQueryChange: (String) -> Unit,
    onSubmit: () -> Unit,
    onSearch: () -> Unit,
) {
    val c = Cisum.colors
    val focus = remember { FocusRequester() }
    val focusManager = LocalFocusManager.current
    // Picking Search puts the cursor in the field, as iOS's search tab does.
    LaunchedEffect(searching) { if (searching) runCatching { focus.requestFocus() } }
    BarSurface(Modifier.width(width).height(height).then(if (searching) Modifier else Modifier.clickable(onClick = onSearch))) {
        Row(
            Modifier.fillMaxSize().padding(horizontal = if (searching) 15.dp * s else 0.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = if (searching) Arrangement.Start else Arrangement.Center,
        ) {
            Icon(
                Icons.Filled.Search, "Search",
                tint = if (searching) c.textTertiary else c.textPrimary,
                modifier = Modifier.size(if (searching) 20.dp else 26.dp),
            )
            if (searching) {
                Spacer(Modifier.width(12.dp))
                Box(Modifier.weight(1f)) {
                    if (query.isEmpty()) Text("Search music", style = IOSFont.body, color = c.textTertiary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    BasicTextField(
                        query, onQueryChange,
                        singleLine = true,
                        textStyle = IOSFont.body.copy(color = c.textPrimary),
                        cursorBrush = SolidColor(c.textPrimary),
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                        keyboardActions = KeyboardActions(onSearch = { onSubmit(); focusManager.clearFocus() }),
                        modifier = Modifier.fillMaxWidth().focusRequester(focus),
                    )
                }
                if (query.isNotEmpty()) {
                    Icon(Icons.Filled.Cancel, "Clear", tint = c.textTertiary, modifier = Modifier.size(20.dp).clickable { onQueryChange("") })
                }
            }
        }
    }
}

/**
 * DynamicPlayerIsland: round cover, title, back / play / forward. Tap or swipe up opens the player;
 * a sideways swipe past 50 skips.
 */
@Composable
fun MiniPlayer(
    track: Track, playback: PlaybackStateSnapshot, onPrevious: () -> Unit, onToggle: () -> Unit, onNext: () -> Unit, onExpand: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = Cisum.colors
    val threshold = with(LocalDensity.current) { 50.dp.toPx() }
    BarSurface(
        modifier
            .fillMaxSize()
            .clickable(remember { MutableInteractionSource() }, null, onClick = onExpand)
            .pointerInput(Unit) {
                var dx = 0f; var dy = 0f
                detectDragGestures(
                    onDragStart = { dx = 0f; dy = 0f },
                    onDrag = { _, d -> dx += d.x; dy += d.y },
                    onDragEnd = {
                        when {
                            abs(dx) < threshold && abs(dy) < threshold -> Unit
                            abs(dx) > abs(dy) * 1.2f -> if (dx > 0) onPrevious() else onNext()
                            dy < -threshold -> onExpand()
                        }
                    },
                )
            }
    ) {
        Row(Modifier.fillMaxSize().padding(start = 6.dp, end = 10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            ArtworkImage(track.artworkUrl, Modifier.size(38.dp), CircleShape)
            Text(track.title, style = IOSFont.body, fontWeight = FontWeight.SemiBold, color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                MiniButton(Icons.Filled.FastRewind, "Previous", playback.hasPrevious, onPrevious)
                MiniButton(if (playback.isPlaying) Icons.Filled.Pause else Icons.Filled.PlayArrow, if (playback.isPlaying) "Pause" else "Play", true, onToggle)
                MiniButton(Icons.Filled.FastForward, "Next", playback.hasNext, onNext)
            }
        }
    }
}

@Composable
private fun MiniButton(icon: ImageVector, label: String, enabled: Boolean, onClick: () -> Unit) {
    Box(
        Modifier.size(44.dp).graphicsLayer { alpha = if (enabled) 1f else 0.35f }
            .clickable(remember { MutableInteractionSource() }, null, enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, label, tint = Cisum.colors.textPrimary, modifier = Modifier.size(26.dp))
    }
}

/**
 * WindowScrollDirection.swift for Compose: every page's scroll passes through this, and 20 dp of
 * travel one way hides (towards the end) or shows (towards the start) the bar; reaching the top
 * always shows it.
 */
class TabBarScrollVisibility : androidx.compose.ui.input.nestedscroll.NestedScrollConnection {
    var visible by mutableStateOf(true)
    private var travel = 0f

    override fun onPostScroll(
        consumed: androidx.compose.ui.geometry.Offset,
        available: androidx.compose.ui.geometry.Offset,
        source: androidx.compose.ui.input.nestedscroll.NestedScrollSource,
    ): androidx.compose.ui.geometry.Offset {
        val dy = consumed.y
        if (dy == 0f) {
            // Content would not move further towards the start: we are at the top.
            if (available.y > 0f) visible = true
            return androidx.compose.ui.geometry.Offset.Zero
        }
        if ((dy < 0f) != (travel < 0f)) travel = 0f
        travel += dy
        if (travel < -THRESHOLD_PX) visible = false else if (travel > THRESHOLD_PX) visible = true
        return androidx.compose.ui.geometry.Offset.Zero
    }

    private companion object { const val THRESHOLD_PX = 60f } // ponytail: ~20 dp at 3× density
}
