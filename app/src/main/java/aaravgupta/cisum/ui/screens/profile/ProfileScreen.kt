package aaravgupta.cisum.ui.screens.profile

import aaravgupta.cisum.ui.components.CisumButton
import aaravgupta.cisum.ui.components.FormRow
import aaravgupta.cisum.ui.components.FormScreen
import aaravgupta.cisum.ui.components.FormSection
import aaravgupta.cisum.ui.components.IconTile
import aaravgupta.cisum.ui.components.LocalFormRowColor
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import android.content.Context
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.MusicNote
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.SmartDisplay
import androidx.compose.material.icons.outlined.FindInPage
import androidx.compose.material.icons.outlined.IosShare
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Profile/ProfileView.swift, signed out (cisum accounts aren't on Android, so the Account section and
 * Apple/Google rows never show). ponytail: no Spotify toggles yet (anonymous mode, sync, writes).
 */
@Composable
fun ProfileScreen(
    onBack: () -> Unit,
    onYouTubeLogin: () -> Unit,
    onSpotifyLogin: () -> Unit,
    viewModel: ProfileViewModel = hiltViewModel(),
) {
    val youtubeConnected by viewModel.youtubeConnected.collectAsStateWithLifecycle()
    val spotifyAccount by viewModel.spotifyAccount.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    FormScreen("Profile", onBack) {
        Header()
        CompositionLocalProvider(LocalFormRowColor provides Cisum.colors.surfaceRaised) {
            FormSection(
                "Connected services",
                footer = "Signed out, cisum still finds every artist, album and playlist through YouTube Music and Apple's catalogue.",
            ) {
                ServiceRow("YouTube", if (youtubeConnected) "Connected" else "Personalised search", separator = false, tile = {
                    IconTile(Icons.Filled.SmartDisplay, Color(0xFFFF383C), size = 30.dp, radius = 7.dp, gradient = false, symbol = 17.dp)
                }) {
                    if (youtubeConnected) CisumButton("Disconnect", viewModel::disconnectYouTube, prominent = false, small = true, destructive = true)
                    else CisumButton("Connect", onYouTubeLogin, prominent = false, small = true)
                }
                ServiceRow("Spotify", spotifyAccount ?: "Your playlists and liked songs", tile = {
                    IconTile(Icons.Filled.MusicNote, Color(0xFF34C759), size = 30.dp, radius = 7.dp, gradient = false, symbol = 17.dp)
                }) {
                    if (spotifyAccount != null) CisumButton("Disconnect", viewModel::disconnectSpotify, prominent = false, small = true, destructive = true)
                    else CisumButton("Connect", onSpotifyLogin, prominent = false, small = true)
                }
            }
            FormSection {
                ServiceRow("Share diagnostics", "Recent app logs, for bug reports", separator = false, onClick = {
                    scope.launch { shareDiagnostics(context) }
                }, tile = {
                    IconTile(Icons.Outlined.FindInPage, Color(0xFF8E8E93), size = 30.dp, radius = 7.dp, gradient = false, symbol = 17.dp)
                }) {
                    Icon(Icons.Outlined.IosShare, "Share", tint = Cisum.colors.textSecondary, modifier = Modifier.size(22.dp))
                }
            }
        }
    }
}

/** The one large thing on the page: who this is. */
@Composable
private fun Header() = Column(
    Modifier.fillMaxWidth().padding(vertical = 24.dp),
    horizontalAlignment = Alignment.CenterHorizontally,
    verticalArrangement = Arrangement.spacedBy(14.dp),
) {
    val c = Cisum.colors
    Box(Modifier.size(96.dp).clip(CircleShape).background(c.surfaceRaised), contentAlignment = Alignment.Center) {
        Icon(Icons.Filled.Person, null, tint = c.textSecondary, modifier = Modifier.size(52.dp))
    }
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text("Guest", style = IOSFont.title2, fontWeight = FontWeight.Bold, color = c.textPrimary)
        Text("Sign in to sync your library and link your services", style = IOSFont.subheadline, color = c.textSecondary, textAlign = TextAlign.Center)
    }
    // ponytail: no Sign In button; cisum accounts (Clerk) aren't on Android yet.
}

/** `serviceRow`: a 30 tile, the name over a one-line status, the action at the end. */
@Composable
private fun ServiceRow(
    title: String,
    status: String,
    separator: Boolean = true,
    onClick: (() -> Unit)? = null,
    tile: @Composable () -> Unit,
    action: @Composable RowScope.() -> Unit,
) = FormRow(separator = separator, onClick = onClick, separatorInset = 60.dp) {
    tile()
    Column(Modifier.padding(start = 6.dp, top = 2.dp, bottom = 2.dp).weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(title, style = IOSFont.body, color = Cisum.colors.textPrimary)
        Text(status, style = IOSFont.footnote, color = Cisum.colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
    action()
}

/** DiagnosticsLog: this process's recent log, handed to the share sheet. */
private suspend fun shareDiagnostics(context: Context) {
    val log = withContext(Dispatchers.IO) {
        runCatching { Runtime.getRuntime().exec(arrayOf("logcat", "-d", "-t", "2000")).inputStream.bufferedReader().readText() }
            .getOrDefault("")
    }
    val send = Intent(Intent.ACTION_SEND).setType("text/plain")
        .putExtra(Intent.EXTRA_SUBJECT, "cisum diagnostics")
        .putExtra(Intent.EXTRA_TEXT, log.takeLast(200_000))
    context.startActivity(Intent.createChooser(send, "cisum diagnostics"))
}
