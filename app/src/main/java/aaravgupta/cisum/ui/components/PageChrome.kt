package aaravgupta.cisum.ui.components

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color

/**
 * The colour of the page on screen when it is not the app's own (a palette page or an open card).
 * iOS 26's glass and scroll edge effect take it from what is behind them; the shell reads it here.
 */
class PageChrome {
    /** Newest last: closing a card gives the page under it its colour back. */
    private val claims = androidx.compose.runtime.mutableStateListOf<Pair<Any, Color>>()
    val background: Color? get() = claims.lastOrNull()?.second

    fun claim(by: Any, color: Color) {
        val i = claims.indexOfFirst { it.first === by }
        if (i >= 0) claims[i] = by to color else claims += by to color
    }
    fun release(by: Any) { claims.removeAll { it.first === by } }
}

val LocalPageChrome = staticCompositionLocalOf { PageChrome() }

/** Whether glass over [this] is iOS's dark kind. */
val Color.isDarkPage get() = ImageColorExtractor.perceivedBrightness(this) <= 125

@Composable
fun PageBackground(color: Color?) {
    val chrome = LocalPageChrome.current
    val token = remember { Any() }
    // Kept apart, so a colour that changes under an open card does not move ahead of the card's.
    LaunchedEffect(color) { if (color != null) chrome.claim(token, color) else chrome.release(token) }
    DisposableEffect(Unit) { onDispose { chrome.release(token) } }
}
