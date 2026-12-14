package aaravgupta.cisum

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.service.PlaybackStateSnapshot
import aaravgupta.cisum.ui.navigation.cisumDestination
import aaravgupta.cisum.ui.screens.discover.DiscoverScreen
import aaravgupta.cisum.ui.screens.home.HomeScreen
import aaravgupta.cisum.ui.screens.library.LibraryScreen
import aaravgupta.cisum.ui.screens.player.PlayerScreen
import aaravgupta.cisum.ui.screens.profile.ProfileScreen
import aaravgupta.cisum.ui.screens.search.SearchScreen
import aaravgupta.cisum.ui.screens.search.SearchViewModel
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.QueueMusic
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.FastForward
import androidx.compose.material.icons.filled.FastRewind
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Language
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import aaravgupta.cisum.ui.components.glassPress
import androidx.compose.material3.IconButton
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Surface
import androidx.compose.foundation.BorderStroke
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import kotlin.math.roundToInt

private data class TabSpec(val destination: cisumDestination, val title: String, val icon: ImageVector)

/** RootView's iOS 26 TabView: three tabs in the pill, Search as its own round button (role: .search). */
private val pillTabs = listOf(
    TabSpec(cisumDestination.Home, "Home", Icons.Filled.Home),
    TabSpec(cisumDestination.Discover, "Discover", Icons.Filled.Language),
    TabSpec(cisumDestination.Library, "Library", Icons.AutoMirrored.Filled.QueueMusic),
)

/** RootView.swift (iOS branch). */
@Composable
fun cisumApp(modifier: Modifier = Modifier, shell: ShellViewModel = hiltViewModel()) {
    val nav = rememberNavController()
    val backStack by nav.currentBackStackEntryAsState()
    val route = backStack?.destination?.route ?: cisumDestination.Home.route
    val nowPlaying by shell.nowPlaying.collectAsStateWithLifecycle()
    val playback by shell.playbackState.collectAsStateWithLifecycle()
    val searchViewModel: SearchViewModel = hiltViewModel()
    var lastPillTab by rememberSaveable { mutableStateOf(cisumDestination.Home.route) }

    var isPlayerExpanded by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(Unit) { shell.expandRequests.collect { isPlayerExpanded = true } }
    // Frame stats are bucketed by what is on screen.
    LaunchedEffect(route, isPlayerExpanded) { aaravgupta.cisum.perf.Perf.screen = if (isPlayerExpanded) "player" else route }
    LaunchedEffect(Unit) { aaravgupta.cisum.perf.Perf.mark("first composition") }

    // The tab content recedes behind the player like a sheet presentation.
    val overlayProgress by animateFloatAsState(
        if (isPlayerExpanded) 1f else 0f,
        spring(dampingRatio = 0.82f, stiffness = Spring.StiffnessMediumLow),
        label = "overlayProgress",
    )
    val c = Cisum.colors
    val cardOverlay = remember { aaravgupta.cisum.ui.components.CardOverlayHost() }

    fun go(destination: cisumDestination) {
        if (destination != cisumDestination.Search && destination != cisumDestination.Profile) lastPillTab = destination.route
        nav.navigate(destination.route) {
            popUpTo(nav.graph.findStartDestination().id) { saveState = true }
            launchSingleTop = true
            restoreState = true
        }
    }
    val openProfile = { go(cisumDestination.Profile) }

    Box(modifier.fillMaxSize().background(Color.Black)) {
        Box(
            Modifier
                .fillMaxSize()
                .graphicsLayer {
                    val s = 1f - 0.06f * overlayProgress
                    scaleX = s; scaleY = s
                    transformOrigin = TransformOrigin(0.5f, 0f)
                }
                .clip(RoundedCornerShape((32f * overlayProgress.coerceIn(0f, 1f)).dp))
                .background(c.bg)
        ) {
            androidx.compose.runtime.CompositionLocalProvider(aaravgupta.cisum.ui.components.LocalCardOverlay provides cardOverlay) {
            NavHost(nav, startDestination = cisumDestination.Home.route, modifier = Modifier.fillMaxSize()) {
                composable(cisumDestination.Home.route) { HomeScreen(onProfile = openProfile, onOpen = { nav.navigate(it) }) }
                composable(cisumDestination.Discover.route) { DiscoverScreen(onProfile = openProfile) }
                composable(cisumDestination.Library.route) { LibraryScreen(onProfile = openProfile, onOpen = { nav.navigate(it) }) }
                composable(aaravgupta.cisum.ui.screens.library.LibraryRoutes.SONGS) { aaravgupta.cisum.ui.screens.library.LibrarySongsPage(onBack = { nav.popBackStack() }) }
                composable(aaravgupta.cisum.ui.screens.library.LibraryRoutes.ALBUMS) { aaravgupta.cisum.ui.screens.library.LibraryAlbumsPage(onBack = { nav.popBackStack() }, onOpen = { nav.navigate(it) }) }
                composable(aaravgupta.cisum.ui.screens.library.LibraryRoutes.PLAYLISTS) { aaravgupta.cisum.ui.screens.library.LibraryPlaylistsPage(onBack = { nav.popBackStack() }, onOpen = { nav.navigate(it) }) }
                composable("library/album/{id}") { e -> aaravgupta.cisum.ui.screens.library.LibraryAlbumPage(e.arguments?.getString("id").orEmpty(), onBack = { nav.popBackStack() }) }
                composable("library/playlist/{id}") { e -> aaravgupta.cisum.ui.screens.library.PlaylistPage(e.arguments?.getString("id").orEmpty(), onBack = { nav.popBackStack() }) }
                composable(cisumDestination.Search.route) {
                    SearchScreen(searchViewModel, onOpen = { nav.navigate(it) })
                }
                composable(
                    aaravgupta.cisum.ui.screens.album.CatalogRoutes.ALBUM,
                    arguments = listOf("title", "artist", "art", "id", "json", "playlist").map { androidx.navigation.navArgument(it) { defaultValue = "" } },
                ) { aaravgupta.cisum.ui.screens.album.AlbumScreen(onOpen = { nav.navigate(it) }) }
                composable(
                    aaravgupta.cisum.ui.screens.album.CatalogRoutes.ARTIST,
                    arguments = listOf("name", "id").map { androidx.navigation.navArgument(it) { defaultValue = "" } },
                ) { aaravgupta.cisum.ui.screens.artist.ArtistScreen(onOpen = { nav.navigate(it) }) }
                composable(cisumDestination.Profile.route) { ProfileScreen(onSettings = { nav.navigate("settings") }) }
                composable("settings") {
                    aaravgupta.cisum.ui.screens.settings.SettingsScreen(
                        onBack = { nav.popBackStack() },
                        onAppearance = { nav.navigate("settings/appearance") },
                        onEqualizer = { nav.navigate("settings/equalizer") },
                    )
                }
                composable("settings/appearance") { aaravgupta.cisum.ui.screens.settings.PlayerAppearanceScreen(onDone = { nav.popBackStack() }) }
                composable("settings/equalizer") { aaravgupta.cisum.ui.screens.settings.EqualizerScreen(onBack = { nav.popBackStack() }) }
            }
            // An open card's cover: over the pages, under the tab bar and mini player.
            aaravgupta.cisum.ui.components.CardOverlay(cardOverlay)
            }
        }

        AnimatedVisibility(
            visible = !isPlayerExpanded,
            modifier = Modifier.align(Alignment.BottomCenter),
            enter = fadeIn() + slideInVertically { it / 2 },
            exit = fadeOut() + slideOutVertically { it / 2 },
        ) {
            Column(
                Modifier.fillMaxWidth().navigationBarsPadding().imePadding().padding(horizontal = 20.dp).padding(bottom = 6.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                nowPlaying?.let { track ->
                    MiniPlayer(track, playback, shell, onExpand = { isPlayerExpanded = true })
                }
                AnimatedContent(
                    targetState = route == cisumDestination.Search.route,
                    transitionSpec = { (fadeIn() + scaleIn(initialScale = 0.92f)) togetherWith (fadeOut() + scaleOut(targetScale = 0.92f)) },
                    label = "bottomBar",
                ) { searching ->
                    if (searching) {
                        SearchBottomBar(
                            searchViewModel,
                            onLibrary = { go(cisumDestination.Library) },
                            onClose = { searchViewModel.clear(); go(pillTabs.first { it.destination.route == lastPillTab }.destination) },
                        )
                    } else {
                        TabBar(route, onSelect = ::go, onSearch = { go(cisumDestination.Search) })
                    }
                }
            }
        }

        // After NavHost: the last back callback registered wins, and NavHost's would pop the page under the player.
        BackHandler(enabled = isPlayerExpanded) { isPlayerExpanded = false }
        PlayerOverlay(isPlayerExpanded) { isPlayerExpanded = false }
    }
}

/**
 * The floating bars are Material 3 surfaces dressed as iOS's: capsule shapes, the system
 * material's colour, a soft shadow and a hairline edge. No backdrop blur or refraction on Android.
 */
@Composable
private fun BarSurface(
    modifier: Modifier = Modifier,
    shape: Shape = CircleShape,
    onClick: (() -> Unit)? = null,
    content: @Composable () -> Unit,
) {
    val c = Cisum.colors
    val color = if (c.isDark) Color(0xFF26262C) else c.elevatedSurface
    val border = BorderStroke(0.5.dp, c.separatorLine)
    if (onClick == null) {
        Surface(modifier, shape = shape, color = color, shadowElevation = 8.dp, border = border, content = content)
    } else {
        val press = remember { MutableInteractionSource() }
        Surface(
            onClick, modifier.glassPress(press), shape = shape, color = color, shadowElevation = 8.dp,
            border = border, interactionSource = press, content = content,
        )
    }
}

@Composable
private fun TabBar(route: String, onSelect: (cisumDestination) -> Unit, onSearch: () -> Unit) {
    val c = Cisum.colors
    val barHeight = 62.dp
    val selected = pillTabs.indexOfFirst { it.destination.route == route }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        BarSurface(Modifier.weight(1f).height(barHeight)) {
            Row(Modifier.fillMaxSize().padding(horizontal = 4.dp)) {
                pillTabs.forEachIndexed { i, tab ->
                    // iOS tab bar: the selected tab takes the accent, the rest stay primary; Material's
                    // indicator pill stands in for iOS 26's selection thumb.
                    NavigationBarItem(
                        selected = i == selected,
                        onClick = { onSelect(tab.destination) },
                        icon = { Icon(tab.icon, null, modifier = Modifier.size(26.dp)) },
                        label = { Text(tab.title, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 1) },
                        colors = NavigationBarItemDefaults.colors(
                            selectedIconColor = c.yellow, selectedTextColor = c.yellow,
                            unselectedIconColor = c.primaryText, unselectedTextColor = c.primaryText,
                            indicatorColor = c.primaryText.copy(alpha = 0.07f),
                        ),
                    )
                }
            }
        }
        BarCircle(Icons.Filled.Search, barHeight, onSearch)
    }
}

@Composable
private fun BarCircle(icon: ImageVector, size: Dp, onClick: () -> Unit) {
    BarSurface(Modifier.size(size), onClick = onClick) {
        Box(contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = Cisum.colors.primaryText, modifier = Modifier.size(28.dp))
        }
    }
}

/** The Search tab's bottom accessory: library shortcut, the search field, close. */
@Composable
private fun SearchBottomBar(vm: SearchViewModel, onLibrary: () -> Unit, onClose: () -> Unit) {
    val c = Cisum.colors
    val query by vm.query.collectAsStateWithLifecycle()
    val focus = remember { FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current
    LaunchedEffect(Unit) { focus.requestFocus() }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        BarCircle(Icons.AutoMirrored.Filled.QueueMusic, 56.dp, onLibrary)
        BarSurface(Modifier.weight(1f).height(56.dp)) {
            Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Search, null, tint = c.secondaryText, modifier = Modifier.size(22.dp))
                Spacer(Modifier.width(10.dp))
                Box(Modifier.weight(1f)) {
                    if (query.isEmpty()) Text("Search music", style = IOSFont.body, color = c.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    BasicTextField(
                        value = query,
                        onValueChange = vm::onQueryChange,
                        singleLine = true,
                        textStyle = TextStyle(fontSize = 19.sp, color = c.primaryText),
                        cursorBrush = SolidColor(c.yellow),
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                        keyboardActions = KeyboardActions(onSearch = { vm.submit(); keyboard?.hide() }),
                        modifier = Modifier.fillMaxWidth().focusRequester(focus),
                    )
                }
                if (query.isNotEmpty()) {
                    Icon(Icons.Filled.Cancel, null, tint = c.secondaryText, modifier = Modifier.size(22.dp).clickable { vm.clear() })
                }
            }
        }
        BarCircle(Icons.Filled.Close, 56.dp, onClose)
    }
}

/** MiniPlayer: the title over two lines and rewind / play / fast-forward. */
@Composable
private fun MiniPlayer(track: Track, playback: PlaybackStateSnapshot, controller: ShellViewModel, onExpand: () -> Unit) {
    val c = Cisum.colors
    BarSurface(Modifier.fillMaxWidth().height(60.dp), onClick = onExpand) {
        Row(Modifier.padding(start = 22.dp, end = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(
                track.title,
                fontSize = 19.sp,
                lineHeight = 21.sp,
                fontWeight = FontWeight.SemiBold,
                color = c.primaryText,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
            MiniButton(Icons.Filled.FastRewind) { controller.skipToPrevious() }
            MiniButton(if (playback.isPlaying) Icons.Filled.Pause else Icons.Filled.PlayArrow) { controller.togglePlayPause() }
            MiniButton(Icons.Filled.FastForward) { controller.skipToNext() }
        }
    }
}

@Composable
private fun MiniButton(icon: ImageVector, onClick: () -> Unit) {
    IconButton(onClick, Modifier.size(46.dp)) {
        Icon(icon, null, tint = Cisum.colors.primaryText, modifier = Modifier.size(34.dp))
    }
}

/** The expanded player, dragged down to dismiss. */
@Composable
private fun PlayerOverlay(isExpanded: Boolean, onDismiss: () -> Unit) {
    var drag by remember { mutableFloatStateOf(0f) }
    var height by remember { mutableFloatStateOf(1f) }
    val animatedDrag by animateFloatAsState(drag, spring(dampingRatio = 0.8f, stiffness = Spring.StiffnessMediumLow), label = "drag")

    AnimatedVisibility(
        visible = isExpanded,
        enter = slideInVertically(spring(dampingRatio = 0.86f, stiffness = Spring.StiffnessMediumLow)) { it },
        exit = slideOutVertically(spring(dampingRatio = 0.9f, stiffness = Spring.StiffnessMediumLow)) { it },
    ) {
        Box(
            Modifier
                .fillMaxSize()
                .onSizeChanged { height = it.height.toFloat().coerceAtLeast(1f) }
                .offset { IntOffset(0, animatedDrag.roundToInt()) }
                .clip(RoundedCornerShape(topStart = 34.dp, topEnd = 34.dp))
                .pointerInput(Unit) {
                    detectVerticalDragGestures(
                        onVerticalDrag = { _, d -> drag = (drag + d).coerceAtLeast(0f) },
                        onDragEnd = { val dismiss = drag > height * 0.22f; drag = 0f; if (dismiss) onDismiss() },
                        onDragCancel = { drag = 0f },
                    )
                }
        ) {
            PlayerScreen(onDismiss = onDismiss)
        }
    }
}

