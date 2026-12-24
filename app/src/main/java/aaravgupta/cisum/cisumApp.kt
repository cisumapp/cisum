package aaravgupta.cisum

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.service.PlaybackStateSnapshot
import aaravgupta.cisum.ui.navigation.cisumDestination
import aaravgupta.cisum.ui.screens.discover.DiscoverScreen
import aaravgupta.cisum.ui.screens.home.HomeScreen
import aaravgupta.cisum.ui.components.isDarkPage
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
import aaravgupta.cisum.ui.theme.CisumIcons
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.material3.Icon
import aaravgupta.cisum.ui.theme.Text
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
import androidx.compose.ui.layout.onGloballyPositioned
import com.kyant.backdrop.backdrops.layerBackdrop
import androidx.compose.ui.layout.boundsInRoot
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

private data class TabSpec(val destination: cisumDestination, val title: String, val icon: ImageVector, val size: Dp = 27.dp)

/** RootView's iOS 26 TabView: three tabs in the pill, Search as its own round button (role: .search). */
private val pillTabs = listOf(
    TabSpec(cisumDestination.Home, "Home", CisumIcons.House, 29.dp),
    TabSpec(cisumDestination.Discover, "Discover", CisumIcons.Globe),
    TabSpec(cisumDestination.Library, "Library", CisumIcons.NoteList),
)

private const val LOGIN = "login"

/** RootView.swift (iOS branch). */
@Composable
fun cisumApp(modifier: Modifier = Modifier, shell: ShellViewModel = hiltViewModel()) {
    val nav = rememberNavController()
    val backStack by nav.currentBackStackEntryAsState()
    val route = backStack?.destination?.route ?: cisumDestination.Home.route
    val nowPlaying by shell.nowPlaying.collectAsStateWithLifecycle()
    val playback by shell.playbackState.collectAsStateWithLifecycle()
    val user by shell.user.collectAsStateWithLifecycle()
    val searchViewModel: SearchViewModel = hiltViewModel()
    var lastPillTab by rememberSaveable { mutableStateOf(cisumDestination.Home.route) }

    var isPlayerExpanded by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(Unit) { shell.expandRequests.collect { isPlayerExpanded = true } }
    // iOS hideKeyboard(): a focused search field mustn't pop the keyboard over the player.
    val focusManager = androidx.compose.ui.platform.LocalFocusManager.current
    LaunchedEffect(isPlayerExpanded) { if (isPlayerExpanded) focusManager.clearFocus(force = true) }
    // Frame stats are bucketed by what is on screen.
    LaunchedEffect(route, isPlayerExpanded) { aaravgupta.cisum.perf.Perf.screen = if (isPlayerExpanded) "player" else route }
    LaunchedEffect(Unit) { aaravgupta.cisum.perf.Perf.mark("first composition") }

    val zoom = remember { aaravgupta.cisum.ui.components.PlayerZoomState() }
    val c = Cisum.colors
    val chrome = remember { aaravgupta.cisum.ui.components.PageChrome() }
    val pageColor by androidx.compose.animation.animateColorAsState(chrome.background ?: c.bg, aaravgupta.cisum.ui.components.IOSMotion.easeOut(0.35), label = "pageColor")
    val pageDark = chrome.background?.let { it.isDarkPage } ?: c.isDark
    val view = androidx.compose.ui.platform.LocalView.current
    LaunchedEffect(pageDark, isPlayerExpanded) {
        (view.context as? android.app.Activity)?.window?.let {
            androidx.core.view.WindowCompat.getInsetsController(it, view).isAppearanceLightStatusBars = !pageDark && !isPlayerExpanded
        }
    }
    val cardOverlay = remember { aaravgupta.cisum.ui.components.CardOverlayHost() }

    // Set while a tab is being changed: that fades, everything else pushes and pops.
    val tabChange = remember { booleanArrayOf(false) }
    LaunchedEffect(backStack?.id) { tabChange[0] = false }
    val transitions = remember {
        val roots = pillTabs.map { it.destination.route } + cisumDestination.Search.route
        aaravgupta.cisum.ui.components.PageTransitions { top -> !tabChange[0] && top.destination.route !in roots }
    }

    fun go(destination: cisumDestination) {
        // The tab already in front, from one of its pages or from Search: back to its root.
        if ((destination.route == lastPillTab || destination == cisumDestination.Search) && nav.popBackStack(destination.route, inclusive = false)) return
        if (destination != cisumDestination.Search && destination != cisumDestination.Profile) lastPillTab = destination.route
        tabChange[0] = true
        nav.navigate(destination.route) {
            popUpTo(nav.graph.findStartDestination().id) { saveState = true }
            launchSingleTop = true
            restoreState = true
        }
    }
    LaunchedEffect(Unit) { shell.showLibrary.collect { go(cisumDestination.Library) } }
    val shared by shell.sharedPlaylist.collectAsStateWithLifecycle()
    shared?.let { p ->
        aaravgupta.cisum.ui.components.CisumAlert(
            if (p.failed) "Couldn't add “${p.title}”" else "Add “${p.title}” to your library?",
            onDismiss = { shell.sharedPlaylist.value = null },
            message = if (p.failed) "It may be private, or you may be offline." else p.message,
            confirm = if (p.failed) "Try Again" else "okayy", cancel = "nvm",
            onConfirm = { shell.importShared(p) },
        )
    }
    val linkFailed by shell.linkFailed.collectAsStateWithLifecycle()
    if (linkFailed) aaravgupta.cisum.ui.components.CisumAlert(
        "Couldn't open that link",
        onDismiss = { shell.linkFailed.value = false },
        message = "cisum opens songs, albums and playlists from Spotify, YouTube and Apple Music.",
        confirm = "OK", cancel = null,
        onConfirm = { shell.linkFailed.value = false },
    )
    // A playlist's link pasted into search.
    LaunchedEffect(Unit) { searchViewModel.playlistLink.collect(shell::openLink) }
    val openProfile: (aaravgupta.cisum.ui.components.ProfileMenuAction) -> Unit = {
        when (it) {
            aaravgupta.cisum.ui.components.ProfileMenuAction.Profile -> nav.navigate(cisumDestination.Profile.route)
            aaravgupta.cisum.ui.components.ProfileMenuAction.Settings -> nav.navigate("settings")
            // ponytail: Android has no plugin host yet; the row is there for parity and does nothing.
            aaravgupta.cisum.ui.components.ProfileMenuAction.Plugins -> Unit
        }
    }

    // The pages are recorded into this layer, and the floating controls drawn over them sample it.
    val glassBackdrop = checkNotNull(aaravgupta.cisum.ui.components.LocalPageBackdrop.current)
    val barScroll = remember { aaravgupta.cisum.ui.components.TabBarScrollVisibility() }
    // iOS shows the bar again on every tab change.
    LaunchedEffect(route) { barScroll.visible = true }
    Box(modifier.fillMaxSize().background(Color.Black)) {
        Box(
            Modifier
                .fillMaxSize()
                // Its own layer: without one, glass blurred over this page kept showing its first frame.
                .graphicsLayer()
                .background(c.bg)
                .layerBackdrop(glassBackdrop)
                // Every page's scroll passes here, so the bar hides on all of them.
                .nestedScroll(barScroll)
        ) {
            androidx.compose.runtime.CompositionLocalProvider(aaravgupta.cisum.ui.components.LocalPageChrome provides chrome, aaravgupta.cisum.ui.components.LocalCardOverlay provides cardOverlay, aaravgupta.cisum.ui.components.LocalPlaybackCommands provides shell.commands, aaravgupta.cisum.ui.components.LocalProfileImageUrl provides user?.imageUrl) {
            NavHost(
                nav, startDestination = cisumDestination.Home.route, modifier = Modifier.fillMaxSize(),
                enterTransition = transitions.enter, exitTransition = transitions.exit,
                popEnterTransition = transitions.popEnter, popExitTransition = transitions.popExit,
            ) {
                page(cisumDestination.Home.route) { HomeScreen(onProfile = openProfile, onOpen = { nav.navigate(it) }) }
                page(cisumDestination.Discover.route) { DiscoverScreen(onProfile = openProfile, onOpen = { nav.navigate(it) }) }
                page(cisumDestination.Library.route) { LibraryScreen(onProfile = openProfile, onOpen = { nav.navigate(it) }) }
                page(aaravgupta.cisum.ui.screens.library.LibraryRoutes.SONGS) { aaravgupta.cisum.ui.screens.library.LibrarySongsPage(onBack = { nav.popBackStack() }) }
                page(aaravgupta.cisum.ui.screens.library.LibraryRoutes.ALBUMS) { aaravgupta.cisum.ui.screens.library.LibraryAlbumsPage(onBack = { nav.popBackStack() }, onOpen = { nav.navigate(it) }) }
                page(aaravgupta.cisum.ui.screens.library.LibraryRoutes.PLAYLISTS) { aaravgupta.cisum.ui.screens.library.LibraryPlaylistsPage(onBack = { nav.popBackStack() }, onOpen = { nav.navigate(it) }) }
                page(aaravgupta.cisum.ui.screens.library.LibraryRoutes.ARTISTS) { aaravgupta.cisum.ui.screens.library.LibraryArtistsPage(onBack = { nav.popBackStack() }, onOpen = { nav.navigate(it) }) }
                page("library/artist/{id}") { e -> aaravgupta.cisum.ui.screens.library.LibraryArtistPage(e.arguments?.getString("id").orEmpty(), onBack = { nav.popBackStack() }, onOpen = { nav.navigate(it) }) }
                page("library/album/{id}") { e -> aaravgupta.cisum.ui.screens.library.LibraryAlbumPage(e.arguments?.getString("id").orEmpty(), onBack = { nav.popBackStack() }) }
                page("library/playlist/{id}") { e -> aaravgupta.cisum.ui.screens.library.PlaylistPage(e.arguments?.getString("id").orEmpty(), onBack = { nav.popBackStack() }) }
                page(cisumDestination.Search.route) {
                    SearchScreen(searchViewModel, onOpen = { nav.navigate(it) })
                }
                page(
                    aaravgupta.cisum.ui.screens.album.CatalogRoutes.ALBUM,
                    arguments = listOf("title", "artist", "art", "id", "json", "playlist").map { androidx.navigation.navArgument(it) { defaultValue = "" } },
                ) { aaravgupta.cisum.ui.screens.album.AlbumScreen(onBack = { nav.popBackStack() }) }
                page(
                    aaravgupta.cisum.ui.screens.album.CatalogRoutes.ARTIST,
                    arguments = listOf("name", "id").map { androidx.navigation.navArgument(it) { defaultValue = "" } },
                ) { aaravgupta.cisum.ui.screens.artist.ArtistScreen(onBack = { nav.popBackStack() }, onOpen = { nav.navigate(it) }) }
                page(cisumDestination.Profile.route) { ProfileScreen(onBack = { nav.popBackStack() }, onLogin = { nav.navigate(LOGIN) }, onYouTubeLogin = { nav.navigate("youtube-login") }, onSpotifyLogin = { nav.navigate("spotify-login") }) }
                page(LOGIN) { aaravgupta.cisum.ui.screens.profile.LoginScreen(onDone = { nav.popBackStack(LOGIN, inclusive = true) }) }
                page("spotify-login") { aaravgupta.cisum.ui.screens.profile.SpotifyLoginScreen(onDone = { nav.popBackStack("spotify-login", inclusive = true) }) }
                page("youtube-login") { aaravgupta.cisum.ui.screens.profile.YouTubeLoginScreen(onDone = { nav.popBackStack() }) }
                page("settings") {
                    aaravgupta.cisum.ui.screens.settings.SettingsScreen(
                        onBack = { nav.popBackStack() },
                        onAppearance = { nav.navigate("settings/appearance") },
                        onPage = { nav.navigate("settings/page/${it.name}") },
                    )
                }
                page("settings/page/{page}") { entry ->
                    aaravgupta.cisum.ui.screens.settings.SettingsPageScreen(
                        page = aaravgupta.cisum.ui.screens.settings.SettingsPage.valueOf(entry.arguments?.getString("page") ?: "Playback"),
                        onBack = { nav.popBackStack() },
                        onEqualizer = { nav.navigate("settings/equalizer") },
                    )
                }
                page("settings/appearance") { aaravgupta.cisum.ui.screens.settings.PlayerAppearanceScreen(onDone = { nav.popBackStack() }) }
                page("settings/equalizer") { aaravgupta.cisum.ui.screens.settings.EqualizerScreen(onBack = { nav.popBackStack() }) }
            }
            // An open card's cover: over the pages, under the tab bar and mini player.
            aaravgupta.cisum.ui.components.CardOverlay(cardOverlay)
            }
            // iOS 26's bottom scroll edge effect: the page dissolves into its colour behind the bars.
            val bg = pageColor
            if (route != LOGIN) Box(
                Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(180.dp).background(
                    androidx.compose.ui.graphics.Brush.verticalGradient(
                        0f to bg.copy(alpha = 0f), 0.3f to bg.copy(alpha = 0.3f), 0.55f to bg.copy(alpha = 0.55f), 1f to bg.copy(alpha = 0.7f),
                    ),
                ),
            )
        }

        // LoginView hides the tab bar: over the keyboard it would cover the fields.
        androidx.compose.animation.AnimatedVisibility(
            route != LOGIN, Modifier.align(Alignment.BottomCenter),
            enter = androidx.compose.animation.slideInVertically { it } + androidx.compose.animation.fadeIn(),
            exit = androidx.compose.animation.slideOutVertically { it } + androidx.compose.animation.fadeOut(),
        ) {
          androidx.compose.runtime.CompositionLocalProvider(aaravgupta.cisum.ui.components.LocalGlassBackdrop provides glassBackdrop) {
          aaravgupta.cisum.ui.theme.cisumTheme(c.isDark) {
            val query by searchViewModel.query.collectAsStateWithLifecycle()
            val searching = route == cisumDestination.Search.route
            val inSearch = remember(route) { runCatching { nav.getBackStackEntry(cisumDestination.Search.route) }.isSuccess }
            aaravgupta.cisum.ui.components.TabBar(
                tabs = pillTabs.map { aaravgupta.cisum.ui.components.TabItem(it.title, it.icon, it.size) },
                // A page pushed onto a tab leaves that tab selected; from Search, none of the pill's.
                selected = if (inSearch) -1 else pillTabs.indexOfFirst { it.destination.route == lastPillTab },
                lastSelected = pillTabs.indexOfFirst { it.destination.route == lastPillTab }.coerceAtLeast(0),
                searching = searching,
                query = query,
                onQueryChange = searchViewModel::onQueryChange,
                onSubmit = searchViewModel::submit,
                onSelect = { go(pillTabs[it].destination) },
                onSearch = { go(cisumDestination.Search) },
                onCloseSearch = { searchViewModel.clear(); go(pillTabs.first { it.destination.route == lastPillTab }.destination) },
                barVisible = barScroll.visible,
                accessory = {
                        aaravgupta.cisum.ui.components.MiniPlayer(
                            nowPlaying, playback, shell::skipToPrevious, shell::togglePlayPause, shell::skipToNext,
                            onExpand = { isPlayerExpanded = true },
                            // The zoom's source: hidden while the cover is up, as iOS hides it.
                            modifier = Modifier
                                .onGloballyPositioned { zoom.source = it.boundsInRoot() }
                                .graphicsLayer { alpha = if (zoom.progress.value > 0f) 0f else 1f },
                        )
                },
            )
          }
          }
        }

        // After NavHost: the last back callback registered wins, and NavHost's would pop the page under the player.
        BackHandler(enabled = isPlayerExpanded) { isPlayerExpanded = false }
        aaravgupta.cisum.ui.components.PlayerZoomCover(
            zoom, isPlayerExpanded, onDismiss = { isPlayerExpanded = false },
            mini = {
                aaravgupta.cisum.ui.components.MiniPlayer(nowPlaying, playback, {}, {}, {}, onExpand = {})
            },
        ) { PlayerScreen(
            onDismiss = { isPlayerExpanded = false },
            onOpenArtist = { isPlayerExpanded = false; nav.navigate(aaravgupta.cisum.ui.screens.album.CatalogRoutes.artist(it, null)) },
        ) }
    }
}

/** `composable`, as a [PushedPage]. */
private fun androidx.navigation.NavGraphBuilder.page(
    route: String,
    arguments: List<androidx.navigation.NamedNavArgument> = emptyList(),
    content: @Composable (androidx.navigation.NavBackStackEntry) -> Unit,
) = composable(route, arguments) { entry ->
    aaravgupta.cisum.ui.components.PushedPage(Cisum.colors.bg) { content(entry) }
}
