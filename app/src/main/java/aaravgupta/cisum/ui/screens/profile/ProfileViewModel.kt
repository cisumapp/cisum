package aaravgupta.cisum.ui.screens.profile

import aaravgupta.cisum.data.remote.account.CisumAccount
import aaravgupta.cisum.data.remote.spotify.SpotifySession
import aaravgupta.cisum.data.remote.youtube.YouTubeOAuthClient
import android.net.Uri
import android.webkit.CookieManager
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject

@HiltViewModel
class ProfileViewModel @Inject constructor(
    private val youtube: YouTubeOAuthClient,
    private val spotify: SpotifySession,
    private val account: CisumAccount,
) : ViewModel() {
    val user = account.user
    /** What the account is busy with: its row or photo spins. */
    enum class Busy { SignOut, Username, Photo }
    val busy = MutableStateFlow<Busy?>(null)
    val error = MutableStateFlow<String?>(null)

    fun signOut() = run(Busy.SignOut) { account.signOut() }
    fun setUsername(name: String) = run(Busy.Username) { account.setUsername(name.trim().removePrefix("@")) }
    fun setPhoto(uri: Uri) = run(Busy.Photo) { account.setPhoto(uri) }

    private fun run(what: Busy, action: suspend () -> String?) {
        if (busy.value != null) return
        busy.value = what
        viewModelScope.launch {
            try { error.value = action() } finally { busy.value = null }
        }
    }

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
