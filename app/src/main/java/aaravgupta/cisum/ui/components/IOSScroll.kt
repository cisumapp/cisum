package aaravgupta.cisum.ui.components

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.AnimationState
import androidx.compose.animation.core.DecayAnimationSpec
import androidx.compose.animation.core.VectorConverter
import androidx.compose.animation.core.animateDecay
import androidx.compose.animation.core.exponentialDecay
import androidx.compose.animation.core.spring
import androidx.compose.foundation.OverscrollEffect
import androidx.compose.foundation.OverscrollFactory
import androidx.compose.foundation.gestures.FlingBehavior
import androidx.compose.foundation.gestures.ScrollScope
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.node.DelegatableNode
import androidx.compose.ui.node.LayoutModifierNode
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Velocity
import kotlin.math.abs
import kotlin.math.sign
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch

/** UIScrollView's deceleration: `.normal` keeps 0.998 of the speed each millisecond. */
object IOSFling : FlingBehavior {
    // Compose's exponential friction is 4.2 per second; ln(0.998) × 1000 is 2.002.
    private val decay: DecayAnimationSpec<Float> = exponentialDecay(frictionMultiplier = 2.002f / 4.2f, absVelocityThreshold = 20f)

    override suspend fun ScrollScope.performFling(initialVelocity: Float): Float {
        var left = initialVelocity
        var last = 0f
        AnimationState(0f, initialVelocity).animateDecay(decay) {
            val delta = value - last
            val consumed = scrollBy(delta)
            last = value
            left = velocity
            if (abs(delta - consumed) > 0.5f) cancelAnimation()
        }
        return left
    }
}

/**
 * UIScrollView's edges, in place of Android's stretch: the content follows the finger past the end
 * with growing resistance, and springs back when let go or when a fling runs into the edge.
 * [onPull] hears how far the content is pulled down, in pixels.
 */
class RubberBand(private val onPull: ((Float) -> Unit)? = null) : OverscrollEffect {
    /** The finger's travel past the edge; [shown] is what the resistance leaves of it. */
    private var pulled = Offset.Zero
    private var shown by mutableStateOf(Offset.Zero)
    private var size = Size.Zero
    private var bounce: Job? = null

    /** The pull as drawn, for a header that stretches with it. */
    val offset: Offset get() = shown

    override val isInProgress get() = shown != Offset.Zero

    override fun applyToScroll(delta: Offset, source: NestedScrollSource, performScroll: (Offset) -> Offset): Offset {
        if (source != NestedScrollSource.UserInput) return performScroll(delta)
        bounce?.let {
            it.cancel()
            bounce = null
            pulled = Offset(unband(shown.x, size.width), unband(shown.y, size.height))
        }
        // Back towards the edge first, and only then the list moves again.
        val back = Offset(relax(pulled.x, delta.x), relax(pulled.y, delta.y))
        pulled += back
        val left = delta - back
        val over = left - performScroll(left)
        pulled += over
        show(Offset(band(pulled.x, size.width), band(pulled.y, size.height)))
        return delta
    }

    override suspend fun applyToFling(velocity: Velocity, performFling: suspend (Velocity) -> Velocity) {
        val speed = if (shown == Offset.Zero) velocity - performFling(velocity) else Velocity.Zero
        if (shown == Offset.Zero && abs(speed.x) + abs(speed.y) < 50f) return
        pulled = Offset.Zero
        coroutineScope {
            bounce = launch {
                Animatable(shown, Offset.VectorConverter).animateTo(
                    Offset.Zero, spring(dampingRatio = 1f, stiffness = 100f, visibilityThreshold = Offset(0.5f, 0.5f)), Offset(speed.x, speed.y),
                ) { show(value) }
                bounce = null
            }
        }
    }

    private fun show(value: Offset) {
        shown = value
        onPull?.invoke(value.y)
    }

    private fun relax(pull: Float, delta: Float) =
        if (pull == 0f || delta == 0f || pull.sign == delta.sign) 0f else if (abs(delta) > abs(pull)) -pull else delta

    // UIKit's curve: (1 − 1 / (x · 0.55 / d + 1)) · d.
    private fun band(x: Float, d: Float) = if (d <= 0f) 0f else x.sign * (1 - 1 / (abs(x) * 0.55f / d + 1)) * d
    private fun unband(y: Float, d: Float) = if (d <= 0f) 0f else y.sign * (1 / (1 - (abs(y) / d).coerceAtMost(0.95f)) - 1) * d / 0.55f

    override val node: DelegatableNode = object : Modifier.Node(), LayoutModifierNode {
        override fun MeasureScope.measure(measurable: Measurable, constraints: Constraints): MeasureResult {
            val placeable = measurable.measure(constraints)
            size = Size(placeable.width.toFloat(), placeable.height.toFloat())
            return layout(placeable.width, placeable.height) {
                placeable.placeWithLayer(0, 0) { translationX = shown.x; translationY = shown.y }
            }
        }
    }
}

object RubberBandFactory : OverscrollFactory {
    override fun createOverscrollEffect(): OverscrollEffect = RubberBand()
    override fun equals(other: Any?) = other === this
    override fun hashCode() = 1
}
