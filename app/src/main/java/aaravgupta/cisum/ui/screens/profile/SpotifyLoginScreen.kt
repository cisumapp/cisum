package aaravgupta.cisum.ui.screens.profile

import aaravgupta.cisum.ui.components.ActivityIndicator
import aaravgupta.cisum.data.remote.spotify.SpotifySession
import aaravgupta.cisum.ui.components.ToolbarButton
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import android.app.Activity
import android.content.Intent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.platform.LocalContext
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject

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
 * Profile/SpotifyLoginView.swift: Spotify's own login page ([SpotifyLoginActivity]); signing in
 * is done when Spotify sets the durable `sp_dc` cookie. iOS's SpotifyTokenExtractorView also mints
 * tokens in the page; here Swift mints them from the cookie (`spotify.session.signIn`).
 */
@Composable
fun SpotifyLoginScreen(onDone: () -> Unit, viewModel: SpotifyLoginViewModel = hiltViewModel()) {
    val phase by viewModel.phase.collectAsStateWithLifecycle()
    val c = Cisum.colors
    val login = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val cookies = result.data?.getStringExtra(SpotifyLoginActivity.EXTRA_COOKIES)
        if (result.resultCode == Activity.RESULT_OK && cookies != null) viewModel.cookies(cookies) else onDone()
    }
    val context = LocalContext.current
    LaunchedEffect(phase) {
        when (phase) {
            SpotifyLoginViewModel.Phase.Done -> onDone()
            SpotifyLoginViewModel.Phase.Browsing -> login.launch(Intent(context, SpotifyLoginActivity::class.java))
            else -> Unit
        }
    }

    Column(Modifier.fillMaxSize().background(c.bg).statusBarsPadding()) {
        Box(Modifier.fillMaxWidth().height(54.dp).padding(horizontal = 16.dp), contentAlignment = Alignment.CenterStart) {
            ToolbarButton("Cancel", onClick = onDone)
        }
        Box(Modifier.fillMaxSize()) {
            when (val p = phase) {
                is SpotifyLoginViewModel.Phase.Failed -> Column(
                    Modifier.align(Alignment.Center).padding(32.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(16.dp),
                ) {
                    Text(p.message, style = IOSFont.body, color = c.textSecondary, textAlign = TextAlign.Center)
                    ToolbarButton("Try Again", onClick = viewModel::retry)
                }
                else -> Column(
                    Modifier.align(Alignment.Center),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(16.dp),
                ) {
                    ActivityIndicator(Color(0xFF1ED760))
                    Text("Preparing Spotify session…", style = IOSFont.body, color = c.textSecondary)
                }
            }
        }
    }
}
