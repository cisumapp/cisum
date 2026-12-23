package aaravgupta.cisum.ui.navigation

import aaravgupta.cisum.R
import androidx.annotation.StringRes
import aaravgupta.cisum.ui.theme.CisumIcons
import androidx.compose.ui.graphics.vector.ImageVector

sealed class cisumDestination(
    val route: String,
    @field:StringRes val labelRes: Int,
    val icon: ImageVector
) {
    data object Home : cisumDestination(
        route = "home",
        labelRes = R.string.tab_home,
        icon = CisumIcons.House
    )

    data object Search : cisumDestination(
        route = "search",
        labelRes = R.string.tab_search,
        icon = CisumIcons.Search
    )

    data object Discover : cisumDestination(
        route = "discover",
        labelRes = R.string.tab_discover,
        icon = CisumIcons.Star
    )

    data object Library : cisumDestination(
        route = "library",
        labelRes = R.string.tab_library,
        icon = CisumIcons.NoteList
    )

    data object Profile : cisumDestination(
        route = "profile",
        labelRes = R.string.tab_profile,
        icon = CisumIcons.Person
    )

    data object Player : cisumDestination(
        route = "player",
        labelRes = R.string.tab_now_playing,
        icon = CisumIcons.Play
    )
}

val topLevelDestinations = listOf(
    cisumDestination.Home,
    cisumDestination.Search,
    cisumDestination.Discover,
    cisumDestination.Library,
    cisumDestination.Profile
)
