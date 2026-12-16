package aaravgupta.cisum.ui.screens.profile

import aaravgupta.cisum.data.remote.youtube.YouTubeOAuthClient
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.launch
import javax.inject.Inject

@HiltViewModel
class ProfileViewModel @Inject constructor(private val youtube: YouTubeOAuthClient) : ViewModel() {
    val youtubeConnected = youtube.connected

    // `refreshSessionState()` on appear.
    init { viewModelScope.launch { runCatching { youtube.refresh() } } }

    fun disconnectYouTube() { viewModelScope.launch { runCatching { youtube.signOut() } } }
}
