package aaravgupta.cisum.ui.components

import aaravgupta.cisum.ui.theme.Cisum
import androidx.compose.foundation.combinedClickable
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.IndicationNodeFactory
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.toRect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.node.DelegatableNode
import androidx.compose.ui.node.DrawModifierNode
import kotlinx.coroutines.launch

/** What a plain `clickable` does on touch, in place of Material's ripple. CisumPlainButtonStyle: 0.6 while pressed. */
object PlainPress : IndicationNodeFactory {
    override fun create(interactionSource: InteractionSource): DelegatableNode = PressNode(interactionSource, null)
    override fun equals(other: Any?) = other === this
    override fun hashCode() = 1
}

/** A List or menu row: a grey fill behind it at once, fading as it is let go. */
data class RowPress(private val color: Color) : IndicationNodeFactory {
    override fun create(interactionSource: InteractionSource): DelegatableNode = PressNode(interactionSource, color)
}

private class PressNode(private val source: InteractionSource, private val fill: Color?) : Modifier.Node(), DrawModifierNode {
    private val pressed = Animatable(0f)

    override fun onAttach() {
        coroutineScope.launch {
            source.interactions.collect {
                when (it) {
                    is PressInteraction.Press -> launch { pressed.snapTo(1f) }
                    is PressInteraction.Release, is PressInteraction.Cancel ->
                        launch { if (fill == null) pressed.snapTo(0f) else pressed.animateTo(0f, IOSMotion.easeInOut(0.35)) }
                }
            }
        }
    }

    override fun ContentDrawScope.draw() {
        val p = pressed.value
        when {
            p == 0f -> drawContent()
            fill != null -> { drawRect(fill, alpha = p); drawContent() }
            else -> drawIntoCanvas { canvas ->
                canvas.saveLayer(size.toRect(), Paint().apply { alpha = 0.6f })
                drawContent()
                canvas.restore()
            }
        }
    }
}

/** `.contentTransition(.symbolEffect(.replace))`: the old symbol shrinks away, then the new one grows in. */
@Composable
fun SymbolReplace(symbol: ImageVector, modifier: Modifier = Modifier, content: @Composable (ImageVector) -> Unit) = AnimatedContent(
    symbol, modifier,
    transitionSpec = {
        (scaleIn(IOSMotion.spring(0.3, 0.8), 0.5f) + fadeIn(IOSMotion.easeOut(0.15, 0.08))) togetherWith
            (scaleOut(IOSMotion.easeOut(0.15), 0.5f) + fadeOut(IOSMotion.easeOut(0.12))) using null
    },
    contentAlignment = Alignment.Center, label = "symbol",
) { content(it) }

/** `clickable` for a List or menu row: [RowPress] in place of the dim. */
@Composable
fun Modifier.rowClickable(enabled: Boolean = true, onLongClick: (() -> Unit)? = null, onClick: () -> Unit) =
    combinedClickable(null, RowPress(Cisum.colors.fillStrong), enabled = enabled, onLongClick = onLongClick, onClick = onClick)

/** `.sensoryFeedback(_, trigger:)`: [type] each time [trigger] changes, not when it first shows. */
@Composable
fun FeedbackOn(trigger: Any?, type: HapticFeedbackType) {
    val haptics = LocalHapticFeedback.current
    val last = remember { arrayOf(trigger) }
    LaunchedEffect(trigger) {
        if (last[0] != trigger) haptics.performHapticFeedback(type)
        last[0] = trigger
    }
}
