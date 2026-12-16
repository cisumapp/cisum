package aaravgupta.cisum.ui.screens.profile

import aaravgupta.cisum.data.remote.spotify.SpotifySession
import aaravgupta.cisum.data.remote.youtube.YouTubeOAuthClient
import android.webkit.CookieManager
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.launch
import javax.inject.Inject

@HiltViewModel
class ProfileViewModel @Inject constructor(private val youtube: YouTubeOAuthClient, private val spotify: SpotifySession) : ViewModel() {
    val youtubeConnected = youtube.connected
    val spotifyAccount = spotify.account

    // `refreshSessionState()` on appear.
    init {
        viewModelScope.launch { runCatching { youtube.refresh() } }
        viewModelScope.launch { runCatching { spotify.refresh() } }
    }

    fun disconnectYouTube() { viewModelScope.launch { runCatching { youtube.signOut() } } }

    /** Also drops the login page's cookies, so the next Connect asks to sign in again. */
    fun disconnectSpotify() {
        CookieManager.getInstance().removeAllCookies(null)
        viewModelScope.launch { runCatching { spotify.signOut() } }
    }
}
