package aaravgupta.cisum.ui.components

import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import kotlin.math.PI
import kotlin.math.pow

/**
 * SwiftUI's animation curves with the same numbers, so a port reads `iosSpring(0.6, 0.8)` where iOS
 * reads `.spring(response: 0.6, dampingFraction: 0.8)`.
 *
 * SwiftUI's spring: stiffness = (2π / response)², damping fraction = Compose's damping ratio (unit mass).
 */
object IOSMotion {
    fun <T> spring(response: Double, dampingFraction: Double): FiniteAnimationSpec<T> =
        spring(dampingRatio = dampingFraction.toFloat(), stiffness = (2 * PI / response).pow(2).toFloat())

    /** `.smooth(duration:extraBounce:)`: a spring whose response is the duration, damping 1 − bounce. */
    fun <T> smooth(duration: Double = 0.5, extraBounce: Double = 0.0) = spring<T>(duration, 1 - extraBounce)

    /** `.snappy`/`.bouncy(duration:)` are smooth with 0.15 / 0.3 bounce. */
    fun <T> bouncy(duration: Double = 0.5) = spring<T>(duration, 0.7)

    // SwiftUI's timing curves (CAMediaTimingFunction control points).
    private val easeOutCurve = CubicBezierEasing(0f, 0f, 0.58f, 1f)
    private val easeInOutCurve = CubicBezierEasing(0.42f, 0f, 0.58f, 1f)

    fun <T> easeOut(duration: Double, delay: Double = 0.0): FiniteAnimationSpec<T> =
        tween((duration * 1000).toInt(), (delay * 1000).toInt(), easeOutCurve)

    fun <T> easeInOut(duration: Double, delay: Double = 0.0): FiniteAnimationSpec<T> =
        tween((duration * 1000).toInt(), (delay * 1000).toInt(), easeInOutCurve)

    fun <T> linear(duration: Double, delay: Double = 0.0): androidx.compose.animation.core.TweenSpec<T> =
        tween((duration * 1000).toInt(), (delay * 1000).toInt(), LinearEasing)
}

/**
 * CisumGlassButtonStyle: a 0.96 dip while pressed, on a critically damped spring (0.3, 1).
 * Pass the same interaction source to `clickable`. ponytail: no 4 % brightness lift; Compose has
 * no brightness modifier and the shape-aware overlay isn't worth it at 4 %.
 */
@Composable
fun Modifier.glassPress(interaction: InteractionSource): Modifier {
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.96f else 1f, IOSMotion.spring(0.3, 1.0), label = "press")
    return graphicsLayer { scaleX = scale; scaleY = scale }
}
