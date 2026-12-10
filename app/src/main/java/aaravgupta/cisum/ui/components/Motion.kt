package aaravgupta.cisum.ui.components

import androidx.compose.animation.core.CubicBezierEasing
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
