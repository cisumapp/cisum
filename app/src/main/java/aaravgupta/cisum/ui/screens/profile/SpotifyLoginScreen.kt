package aaravgupta.cisum.ui.screens.profile

import aaravgupta.cisum.data.remote.spotify.SpotifySession
import aaravgupta.cisum.ui.components.ToolbarButton
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import android.annotation.SuppressLint
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject

private const val LOGIN_URL = "https://accounts.spotify.com/en/login?continue=https://open.spotify.com/"

@HiltViewModel
class SpotifyLoginViewModel @Inject constructor(private val spotify: SpotifySession) : ViewModel() {
    sealed interface Phase {
        data object Browsing : Phase
        data object Checking : Phase
        data class Failed(val message: String) : Phase
        data object Done : Phase
    }

    private val mutablePhase = MutableStateFlow<Phase>(Phase.Browsing)
    val phase = mutablePhase.asStateFlow()

    /** The page's cookies once Spotify set `sp_dc` (signed in); checked with Spotify before Done. */
    fun cookies(header: String?) {
        if (mutablePhase.value != Phase.Browsing) return
        val jar = header.orEmpty().split(";").mapNotNull { it.trim().split("=", limit = 2).takeIf { p -> p.size == 2 } }.associate { it[0] to it[1] }
        val spDc = jar["sp_dc"]?.takeIf { it.isNotEmpty() } ?: return
        mutablePhase.value = Phase.Checking
        viewModelScope.launch {
            mutablePhase.value = runCatching { spotify.signIn(spDc, jar["sp_key"], jar["sp_t"]) }
                .fold({ Phase.Done }, { Phase.Failed(it.message ?: "Spotify didn't accept the sign-in.") })
        }
    }

    fun retry() { mutablePhase.value = Phase.Browsing }
}

/**
 * Profile/SpotifyLoginView.swift: Spotify's own login page; signing in is done when Spotify sets
 * the durable `sp_dc` cookie. iOS's SpotifyTokenExtractorView also mints tokens in the page; here
 * Swift mints them from the cookie (`spotify.session.signIn`).
 */
@SuppressLint("SetJavaScriptEnabled")
@Composable
fun SpotifyLoginScreen(onDone: () -> Unit, viewModel: SpotifyLoginViewModel = hiltViewModel()) {
    val phase by viewModel.phase.collectAsStateWithLifecycle()
    val c = Cisum.colors
    LaunchedEffect(phase) { if (phase == SpotifyLoginViewModel.Phase.Done) onDone() }

    // Its own window: inside the app's glass backdrop layer a WebView's tiles never draw.
    Dialog(onDone, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
    Column(Modifier.fillMaxSize().background(c.bg).statusBarsPadding()) {
        Box(Modifier.fillMaxWidth().height(54.dp).padding(horizontal = 16.dp), contentAlignment = Alignment.CenterStart) {
            ToolbarButton("Cancel", onClick = onDone)
        }
        Box(Modifier.fillMaxSize()) {
            if (phase is SpotifyLoginViewModel.Phase.Browsing) AndroidView(
                modifier = Modifier.fillMaxSize(),
                factory = { context ->
                    WebView(context).apply {
                        settings.javaScriptEnabled = true
                        settings.domStorageEnabled = true
                        // Google refuses sign-in from an embedded browser: look like Chrome.
                        settings.userAgentString = settings.userAgentString.replace("; wv", "").replace(Regex("Version/\\S+ "), "")
                        CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
                        webViewClient = object : WebViewClient() {
                            override fun onPageFinished(view: WebView, url: String) {
                                viewModel.cookies(CookieManager.getInstance().getCookie("https://open.spotify.com"))
                            }
                        }
                        loadUrl(LOGIN_URL)
                    }
                },
            )
            when (val p = phase) {
                SpotifyLoginViewModel.Phase.Checking, SpotifyLoginViewModel.Phase.Done -> Column(
                    Modifier.align(Alignment.Center),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(16.dp),
                ) {
                    CircularProgressIndicator(color = Color(0xFF1ED760))
                    Text("Preparing Spotify session…", style = IOSFont.body, color = c.textSecondary)
                }
                is SpotifyLoginViewModel.Phase.Failed -> Column(
                    Modifier.align(Alignment.Center).padding(32.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(16.dp),
                ) {
                    Text(p.message, style = IOSFont.body, color = c.textSecondary, textAlign = TextAlign.Center)
                    ToolbarButton("Try Again", onClick = viewModel::retry)
                }
                SpotifyLoginViewModel.Phase.Browsing -> Unit
            }
        }
    }
    }
}
