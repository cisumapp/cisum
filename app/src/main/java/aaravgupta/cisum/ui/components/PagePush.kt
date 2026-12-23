package aaravgupta.cisum.ui.components

import androidx.compose.animation.AnimatedContentTransitionScope
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.navigation.NavBackStackEntry

/**
 * UINavigationController's push and pop, measured off the iOS 26 simulator: the page slides the
 * full width on a critically damped 0.3 spring, the one under it moves 30 % and dims by 12 %.
 * A tab change ([slides] false) cross-fades in 0.13 s instead.
 */
class PageTransitions(private val slides: (top: NavBackStackEntry) -> Boolean) {
    private val move = IOSMotion.smooth<IntOffset>(0.3)
    private val fadeIn = fadeIn(IOSMotion.easeOut(0.13))
    private val fadeOut = fadeOut(IOSMotion.easeOut(0.13))

    val enter: AnimatedContentTransitionScope<NavBackStackEntry>.() -> EnterTransition =
        { if (slides(targetState)) slideInHorizontally(move) { it } else fadeIn }
    val exit: AnimatedContentTransitionScope<NavBackStackEntry>.() -> ExitTransition =
        { if (slides(targetState)) slideOutHorizontally(move) { -(it * UNDER).toInt() } else fadeOut }
    val popEnter: AnimatedContentTransitionScope<NavBackStackEntry>.() -> EnterTransition =
        { if (slides(initialState)) slideInHorizontally(move) { -(it * UNDER).toInt() } else fadeIn }
    val popExit: AnimatedContentTransitionScope<NavBackStackEntry>.() -> ExitTransition =
        { if (slides(initialState)) slideOutHorizontally(move) { it } else fadeOut }

    private companion object { const val UNDER = 0.3f }
}

/** A page on the stack: opaque, with the screen's round corners and the dimmed page beside it while it slides. */
@Composable
fun PushedPage(background: Color, content: @Composable () -> Unit) {
    var x by remember { mutableFloatStateOf(0f) }
    Box(
        Modifier.fillMaxSize()
            .onGloballyPositioned { x = it.positionInRoot().x }
            .drawBehind {
                // Only the page on top is ever right of the edge, so what is left of it is the page under it.
                if (x > 0f) drawRect(Color.Black.copy(alpha = 0.12f * (1 - x / size.width).coerceIn(0f, 1f)), Offset(-x, 0f), Size(x + 48.dp.toPx(), size.height))
            }
            .graphicsLayer {
                clip = x > 0f
                shape = RoundedCornerShape(48.dp)
            }
            .background(background),
    ) { content() }
}
