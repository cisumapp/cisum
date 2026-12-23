package aaravgupta.cisum.ui.components

import androidx.compose.runtime.setValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.fadeOut
import androidx.compose.animation.fadeIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.runtime.remember
import androidx.compose.runtime.getValue
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.foundation.LocalOverscrollFactory
import androidx.compose.foundation.OverscrollFactory
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.dp

/** `.sheet` around a NavigationStack: a full height sheet with an inline title and its buttons. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CisumSheet(
    title: String,
    onDismiss: () -> Unit,
    leading: (@Composable () -> Unit)? = null,
    trailing: (@Composable () -> Unit)? = null,
    /** A shorter detent; the default fills the screen. */
    height: androidx.compose.ui.unit.Dp = androidx.compose.ui.unit.Dp.Unspecified,
    content: @Composable ColumnScope.() -> Unit,
) {
    val c = Cisum.colors
    ModalBottomSheet(
        onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        shape = RoundedCornerShape(topStart = 38.dp, topEnd = 38.dp), containerColor = c.surfaceBackground, dragHandle = null,
    ) {
        // The sheet's own colour is what its glass lies on, not the page of the window below.
        GlassOn(c.surfaceBackground) { CompositionLocalProvider(LocalPageBackdrop provides null) {
        Box(Modifier.fillMaxWidth().height(70.dp).padding(horizontal = 16.dp)) {
            Box(Modifier.align(Alignment.CenterStart)) { leading?.invoke() }
            Text(title, style = IOSFont.headline, color = c.textPrimary, modifier = Modifier.align(Alignment.Center))
            Box(Modifier.align(Alignment.CenterEnd)) { trailing?.invoke() }
        }
        Column(
            Modifier.then(if (height == androidx.compose.ui.unit.Dp.Unspecified) Modifier.fillMaxSize() else Modifier.fillMaxWidth().height(height - 70.dp)).verticalScroll(rememberScrollState(), flingBehavior = IOSFling).padding(horizontal = 16.dp).padding(top = 16.dp, bottom = 40.dp),
            verticalArrangement = Arrangement.spacedBy(26.dp), content = content,
        )
        } }
    }
}

/**
 * PullToRefresh.swift: pulled 100 past the top it thumps, and refreshes once it springs back under
 * that; the page sits 40 lower, with the spinner in the gap, until it is done.
 */
@Composable
fun Refreshable(isRefreshing: Boolean, onRefresh: () -> Unit, content: @Composable () -> Unit) {
    val haptics = LocalHapticFeedback.current
    val threshold = with(LocalDensity.current) { 100.dp.toPx() }
    val refresh by rememberUpdatedState(onRefresh)
    // Only a pull shows it: the page also reloads on its own.
    var pulled by remember { mutableStateOf(false) }
    LaunchedEffect(isRefreshing) { if (!isRefreshing) pulled = false }
    val factory = remember(threshold) {
        var reached = false
        val onPull = { y: Float ->
            if (y > threshold && !reached) {
                reached = true
                haptics.performHapticFeedback(HapticFeedbackType.LongPress)
            } else if (y < threshold && reached) {
                reached = false
                pulled = true
                refresh()
            }
        }
        object : OverscrollFactory {
            override fun createOverscrollEffect() = RubberBand(onPull)
            override fun equals(other: Any?) = other === this
            override fun hashCode() = 2
        }
    }
    val drop by animateDpAsState(if (pulled && isRefreshing) 40.dp else 0.dp, IOSMotion.smooth(0.5), label = "refresh")
    Box(Modifier.fillMaxSize()) {
        Box(Modifier.graphicsLayer { translationY = drop.toPx() }) {
            CompositionLocalProvider(LocalOverscrollFactory provides factory, content = content)
        }
        AnimatedVisibility(pulled && isRefreshing, Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(top = 16.dp), enter = fadeIn(), exit = fadeOut(IOSMotion.smooth(0.5))) {
            ActivityIndicator(Cisum.colors.textPrimary, size = 24.dp)
        }
    }
}
