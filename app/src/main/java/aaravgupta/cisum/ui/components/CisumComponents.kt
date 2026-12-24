package aaravgupta.cisum.ui.components

import aaravgupta.cisum.R
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.statusBars
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.DpOffset
import com.kyant.backdrop.backdrops.LayerBackdrop
import com.kyant.backdrop.backdrops.layerBackdrop
import com.kyant.backdrop.backdrops.rememberLayerBackdrop
import com.kyant.backdrop.drawBackdrop
import com.kyant.backdrop.effects.blur
import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import aaravgupta.cisum.ui.theme.CisumIcons
import androidx.compose.material3.Icon
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage

/** ResponsiveLayout.scaleFactor: layout is drawn for a 390pt-wide phone and scaled to the screen. */
@Composable
fun layoutScale(): Float = LocalConfiguration.current.screenWidthDp / 390f

/** Kingfisher's ArtworkImage: the artwork, or the surface colour while it loads. */
@Composable
fun ArtworkImage(url: String?, modifier: Modifier = Modifier, shape: Shape = RoundedCornerShape(0.dp)) {
    Box(modifier.clip(shape).background(Cisum.colors.surface)) {
        if (url != null) {
            AsyncImage(model = url, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        }
    }
}

/** iOS's `profileImageURL` environment: the signed-in account's photo. */
val LocalProfileImageUrl = androidx.compose.runtime.compositionLocalOf<String?> { null }

/**
 * NavigationBarView: a large bold title and the profile button over scrolling content that blurs
 * under them. The page starts 160 below the top of the screen; the title shrinks 35 → 30 and rises
 * over the last 60 of the scroll that brings the page's top up to the status bar.
 */
@Composable
fun NavigationBarView(
    title: String,
    modifier: Modifier = Modifier,
    state: LazyListState = rememberLazyListState(),
    profileImageUrl: String? = LocalProfileImageUrl.current,
    onProfile: (ProfileMenuAction) -> Unit = {},
    customActions: List<Pair<String, () -> Unit>> = emptyList(),
    bottomPadding: Dp = 120.dp,
    content: LazyListScope.() -> Unit,
) {
    val c = Cisum.colors
    val density = LocalDensity.current
    val inset = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    // iOS places the header from the screen's edge; a status bar taller than its 47 pushes it down.
    val top = (inset - 47.dp).coerceAtLeast(0.dp)
    val start = 160.dp + top
    val offset by remember(start, inset) {
        // Where the page's top is, below the status bar: NavigationBarView's `scrollOffset`.
        derivedStateOf { if (state.firstVisibleItemIndex > 0) 0f else with(density) { (start - inset).value - state.firstVisibleItemScrollOffset.toDp().value } }
    }
    val rest by animateFloatAsState((offset / 60f).coerceIn(0f, 1f), IOSMotion.spring(0.5, 0.9), label = "navBar")
    val drop by animateFloatAsState((offset / 30f).coerceIn(0f, 1f), IOSMotion.spring(0.5, 0.9), label = "navBarDrop")
    // The bar's frame runs 130 → 200 from the screen's top with the title centred in it.
    val centre = top + (65f + 35f * rest + 10f * drop).dp
    var menuOpen by remember { mutableStateOf(false) }
    val page = rememberLayerBackdrop()
    Box(modifier.fillMaxSize().background(c.bg)) {
        LazyColumn(flingBehavior = IOSFling, 
            state = state, contentPadding = PaddingValues(bottom = bottomPadding),
            modifier = Modifier.fillMaxSize().layerBackdrop(page).background(c.bg),
        ) {
            item { Spacer(Modifier.height(start)) }
            content()
        }
        val scrolled by remember { derivedStateOf { rest < 1f } }
        if (scrolled) ProgressiveTopBlur(page, inset, 50.dp) { 1f - rest }
        Box(Modifier.fillMaxWidth().padding(start = 16.dp, top = centre - 21.dp).height(42.dp), contentAlignment = Alignment.CenterStart) {
            Text(title, fontSize = (30f + 5f * rest).sp, fontWeight = FontWeight.Bold, color = c.primaryText)
        }
        // iOS's 4000 pt catcher behind the menu: a tap anywhere else closes it.
        if (menuOpen) {
            Box(Modifier.fillMaxSize().clickable(remember { MutableInteractionSource() }, null) { menuOpen = false })
        }
        CompositionLocalProvider(LocalGlassBackdrop provides page) {
            ProfileButton(
                profileImageUrl, menuOpen, { menuOpen = it }, onProfile,
                Modifier
                    .align(Alignment.TopEnd)
                    // The title's box is its line plus 16 round it; the button hangs 6 below its top.
                    .padding(end = 16.dp, top = centre - 37.dp + 6.dp + (2.5f * (1f - rest)).dp)
                    .graphicsLayer { scaleX = 0.857f + 0.043f * rest; scaleY = scaleX },
                customActions,
            )
        }
    }
}

/** `variableBlur`: the page blurred 12 under the status bar, fading to sharp [fade] below it. */
@Composable
internal fun ProgressiveTopBlur(page: LayerBackdrop, inset: Dp, fade: Dp, tint: Color = Color.Transparent, alpha: () -> Float) {
    val c = Cisum.colors
    val solid = inset / (inset + fade)
    Box(
        Modifier
            .fillMaxWidth()
            .height(inset + fade)
            .graphicsLayer { this.alpha = alpha(); compositingStrategy = CompositingStrategy.Offscreen }
            .drawWithContent {
                drawContent()
                drawRect(Brush.verticalGradient(0f to Color.Black, solid to Color.Black, 1f to Color.Transparent), blendMode = BlendMode.DstIn)
            }
            .then(
                if (glassActive()) Modifier.drawBackdrop(page, shape = { RectangleShape }, effects = { blur(12.dp.toPx()) }, highlight = null, shadow = null, onDrawSurface = { drawRect(tint) })
                // API 31–32: no backdrop, so the page's colour stands in.
                else Modifier.background(c.bg.copy(alpha = 0.9f)),
            ),
    )
}

/**
 * TrackCard: a sleeve with its record rolling out from behind it as the card arrives, then title,
 * artist and duration. 174 wide in all: two cards and their spacing fit a phone's grid.
 */
@Composable
fun TrackCard(
    trackName: String,
    artistName: String,
    artworkUrl: String?,
    duration: String = "",
    isExplicit: Boolean = false,
    onClick: () -> Unit,
) {
    val s = layoutScale()
    val c = Cisum.colors
    val side = (138 * s).dp
    val peek = (28 * s).dp
    val out = remember { Animatable(0f) }
    LaunchedEffect(Unit) { out.animateTo(1f, IOSMotion.easeOut(0.6, delay = 0.1)) }
    Column(
        Modifier
            .clickable(remember { MutableInteractionSource() }, indication = null, onClick = onClick)
            .padding((4 * s).dp)
            .width(side + peek),
        verticalArrangement = Arrangement.spacedBy((6 * s).dp),
    ) {
        Box(Modifier.height(side)) {
            // One image baked from VinylDisk's layers (black, grooves at 0.8, gloss, label): four
            // ~1800 px textures a card made Home's scrolling drop frames.
            Image(
                painterResource(R.drawable.vinyl_card), null,
                Modifier.size(side).graphicsLayer {
                    translationX = peek.toPx() * out.value
                    // Rolling, not sliding: it turns by exactly the distance it travels.
                    rotationZ = (peek / (side * Math.PI.toFloat())) * 360f * out.value
                },
            )
            Box(
                Modifier.size(side).dropShadow(RectangleShape, Shadow(radius = 10.dp, color = Color.Black, offset = DpOffset(3.dp, 3.dp), alpha = 0.3f))
            ) { ArtworkImage(artworkUrl, Modifier.fillMaxSize()) }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(trackName, style = IOSFont.caption, fontWeight = FontWeight.SemiBold, color = c.primaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                    if (isExplicit) Icon(CisumIcons.Explicit, "Explicit", tint = c.secondaryText, modifier = Modifier.size(11.dp))
                    Text(artistName, fontSize = (10 * s).sp, fontWeight = FontWeight.SemiBold, color = c.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            if (duration.isNotEmpty()) {
                Text(duration, fontSize = (10 * s).sp, fontWeight = FontWeight.SemiBold, color = c.secondaryText, maxLines = 1, modifier = Modifier.padding(start = 8.dp, end = peek))
            }
        }
    }
}

/** HomeView's HorizontalTrackSection: a title2-bold header over a row of TrackCards. */
@Composable
fun HorizontalTrackSection(title: String, tracks: List<Track>, subtitle: (Track) -> String, onPlay: (Track) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(title, style = IOSFont.title2, fontWeight = FontWeight.Bold, color = Cisum.colors.primaryText, modifier = Modifier.padding(horizontal = 16.dp))
        LazyRow(flingBehavior = IOSFling, contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            items(tracks, key = { it.id }) { t ->
                TrackCard(t.title, subtitle(t), t.artworkUrl, isExplicit = t.isExplicit, onClick = { onPlay(t) })
            }
        }
    }
}

/** TrackListItem: 60pt rounded artwork, title, (E) artist, duration and an ellipsis in a 44 pt slot. */
@Composable
fun TrackListItem(
    trackName: String,
    artistName: String,
    artworkUrl: String?,
    modifier: Modifier = Modifier,
    duration: String = "",
    isExplicit: Boolean = false,
    /** What the "…" opens; null leaves it a plain glyph, as iOS rows without a menu have. */
    onMore: (() -> Unit)? = null,
    // legibleForeground: the page's ink, for rows drawn on a palette colour.
    primary: Color = Cisum.colors.primaryText,
    secondary: Color = Cisum.colors.secondaryText,
    /** Anchored to the "…". */
    menu: @Composable () -> Unit = {},
) {
    val s = layoutScale()
    Row(
        modifier.fillMaxWidth().height((86 * s).dp).padding((8 * s).dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        ArtworkImage(artworkUrl, Modifier.size((60 * s).dp), RoundedCornerShape(8.dp))
        Spacer(Modifier.width(8.dp))
        Column(Modifier.weight(1f)) {
            Text(trackName, style = IOSFont.subheadline, fontWeight = FontWeight.SemiBold, color = primary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                if (isExplicit) Icon(CisumIcons.Explicit, "Explicit", tint = secondary, modifier = Modifier.size((11 * s).dp))
                Text(artistName, style = IOSFont.caption2, fontWeight = FontWeight.SemiBold, color = secondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        Row(Modifier.padding(start = 8.dp, end = (10 * s).dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy((10 * s).dp)) {
            if (duration.isNotEmpty()) Text(duration, style = IOSFont.caption, fontWeight = FontWeight.SemiBold, color = secondary)
            if (onMore != null) {
                Box(Modifier.size(44.dp).clickable(remember { MutableInteractionSource() }, null, onClick = onMore), contentAlignment = Alignment.Center) {
                    Icon(CisumIcons.Ellipsis, "More", tint = secondary, modifier = Modifier.size(24.dp))
                    menu()
                }
            } else Icon(CisumIcons.Ellipsis, null, tint = secondary, modifier = Modifier.size(24.dp))
        }
    }
}

fun formatDuration(ms: Long): String {
    if (ms <= 0) return ""
    val total = ms / 1000
    return "%d:%02d".format(total / 60, total % 60)
}

/** `ProgressView("…")`: the system spinner over its label. */
@Composable
fun LoadingView(text: String, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        ActivityIndicator(color = Cisum.colors.primaryText)
        Text(text, style = IOSFont.body, color = Cisum.colors.systemSecondary)
    }
}

/** UIActivityIndicatorView (medium): eight spokes, the bright one stepping round once a second. */
@Composable
fun ActivityIndicator(color: Color, modifier: Modifier = Modifier, size: Dp = 20.dp) {
    val step by rememberInfiniteTransition(label = "spinner").animateFloat(0f, 8f, infiniteRepeatable(IOSMotion.linear<Float>(0.8)), label = "spinner")
    Canvas(modifier.size(size)) {
        val r = this.size.minDimension / 2
        repeat(8) { i ->
            val age = ((step.toInt() - i) % 8 + 8) % 8
            rotate(i * 45f) {
                drawLine(color.copy(alpha = color.alpha * (0.6f - age * 0.06f).coerceAtLeast(0.15f)), Offset(center.x, center.y - r * 0.92f), Offset(center.x, center.y - r * 0.5f), r * 0.22f, StrokeCap.Round)
            }
        }
    }
}

/** A quiet centred line, like Home's footer message. */
@Composable
fun StatusMessage(text: String) {
    Text(text, style = IOSFont.footnote, color = Cisum.colors.systemSecondary, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().padding(vertical = 6.dp, horizontal = 16.dp))
}

/**
 * ContentUnavailableView: a large secondary symbol, a bold title and an optional description,
 * then any actions.
 */
@Composable
fun ContentUnavailable(title: String, icon: ImageVector, description: String? = null, modifier: Modifier = Modifier.fillMaxSize(), actions: (@Composable () -> Unit)? = null) {
    val c = Cisum.colors
    Column(modifier.padding(horizontal = 24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Icon(icon, null, tint = c.secondaryText, modifier = Modifier.size(50.dp))
        Spacer(Modifier.height(18.dp))
        Text(title, style = IOSFont.title2, fontWeight = FontWeight.Bold, color = c.primaryText, textAlign = TextAlign.Center)
        description?.let {
            Spacer(Modifier.height(6.dp))
            Text(it, style = IOSFont.subheadline, color = c.systemSecondary, textAlign = TextAlign.Center)
        }
        if (actions != null) { Spacer(Modifier.height(24.dp)); actions() }
    }
}
