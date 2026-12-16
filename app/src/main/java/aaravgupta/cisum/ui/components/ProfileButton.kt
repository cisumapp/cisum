package aaravgupta.cisum.ui.components

import aaravgupta.cisum.ui.theme.Cisum
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibilityScope
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.animation.SharedTransitionScope
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage

/** `ProfileMenuAction`. */
enum class ProfileMenuAction { Profile, Settings, Plugins }

/**
 * Aesthetics `ProfileButton` (iOS): a 60 dp glass circle with a 50 dp avatar that opens, on a
 * `.smooth(duration: 0.3)`, into a 175 dp menu (Profile + avatar, Settings, Plugins, Support). One
 * glass surface in both states: only its size and radii animate (30 → 40 top, 35 bottom), the rows
 * cross-fade inside it, and the avatar travels between the two places.
 *
 * The caller owns [expanded] so it can lay the tap-anywhere-to-close catcher over the whole screen.
 */
@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
fun ProfileButton(
    imageUrl: String?,
    expanded: Boolean,
    onExpandedChange: (Boolean) -> Unit,
    onAction: (ProfileMenuAction) -> Unit,
    modifier: Modifier = Modifier,
    /** `customActions`: a page's own rows, under a divider (Library's New / Import Playlist). */
    customActions: List<Pair<String, () -> Unit>> = emptyList(),
) {
    val uri = LocalUriHandler.current
    val smooth = IOSMotion.smooth<Float>(0.3)
    val t by animateFloatAsState(if (expanded) 1f else 0f, smooth, label = "profileRadii")
    val top = (30 + 10 * t).dp
    val bottom = (30 + 5 * t).dp
    val shape = RoundedCornerShape(top, top, bottom, bottom)
    fun choose(action: ProfileMenuAction) { onExpandedChange(false); onAction(action) }

    SharedTransitionLayout(modifier) {
        GlassSurface(shape = shape) {
            AnimatedContent(
                targetState = expanded,
                transitionSpec = {
                    // The rows are laid out full size from the first frame; the clip reveals them.
                    (fadeIn(smooth) togetherWith fadeOut(smooth))
                        .using(SizeTransform(clip = false) { _, _ -> IOSMotion.smooth(0.3) })
                },
                contentAlignment = Alignment.TopEnd,
                modifier = Modifier
                    .clip(shape)
                    .clickable(remember { MutableInteractionSource() }, null) { onExpandedChange(!expanded) },
                label = "profileMenu",
            ) { open ->
                if (!open) {
                    Box(Modifier.size(60.dp), contentAlignment = Alignment.Center) {
                        Avatar(imageUrl, 50.dp, this@AnimatedContent)
                    }
                } else {
                    Column(
                        Modifier.width(175.dp).padding(bottom = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Row(
                            Modifier.padding(top = 10.dp, start = 10.dp, end = 10.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            MenuPill("Profile", Modifier.weight(1f)) { choose(ProfileMenuAction.Profile) }
                            Avatar(imageUrl, 50.dp, this@AnimatedContent)
                        }
                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            MenuPill("Settings", Modifier.padding(horizontal = 10.dp)) { choose(ProfileMenuAction.Settings) }
                            MenuPill("Plugins", Modifier.padding(horizontal = 10.dp)) { choose(ProfileMenuAction.Plugins) }
                            MenuPill("Support", Modifier.padding(horizontal = 10.dp)) {
                                onExpandedChange(false)
                                uri.openUri("https://discord.com/invite/Mb4F9Gmuex")
                            }
                            if (customActions.isNotEmpty()) {
                                Box(Modifier.padding(horizontal = 20.dp, vertical = 5.dp).fillMaxWidth().height(1.dp).background(Cisum.colors.chromeStrong))
                                customActions.forEach { (title, action) ->
                                    MenuPill(title, Modifier.padding(horizontal = 10.dp)) { onExpandedChange(false); action() }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/** The avatar, the one view matched between the two states (`matchedGeometryEffect(id: "PROFILE")`). */
@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
private fun SharedTransitionScope.Avatar(url: String?, size: Dp, scope: AnimatedVisibilityScope) {
    val placeholder = Modifier.background(Cisum.colors.chromeSubtle, CircleShape)
    Box(
        Modifier
            .sharedElement(rememberSharedContentState("PROFILE"), scope, boundsTransform = { _, _ -> IOSMotion.smooth(0.3) })
            .size(size)
            .clip(CircleShape)
            .then(placeholder),
    ) {
        if (url != null) AsyncImage(url, null, contentScale = ContentScale.Crop, modifier = Modifier.matchParentSize())
    }
}

/** `menuRow`: a 50 dp glass capsule with the title centred. */
@Composable
private fun MenuPill(title: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    GlassSurface(
        modifier.fillMaxWidth().height(50.dp).glassPress(interaction).clickable(interaction, null, onClick = onClick),
        RoundedCornerShape(50.dp),
    ) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Text(title, fontSize = 17.sp, color = Cisum.colors.primaryText, maxLines = 1)
        }
    }
}
