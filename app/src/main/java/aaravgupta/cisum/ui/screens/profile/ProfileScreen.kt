package aaravgupta.cisum.ui.screens.profile

import aaravgupta.cisum.data.remote.account.CisumUser
import aaravgupta.cisum.ui.components.ActivityIndicator
import aaravgupta.cisum.ui.components.CisumAlert
import aaravgupta.cisum.ui.components.FormChevron
import aaravgupta.cisum.ui.components.FormLabeled
import aaravgupta.cisum.ui.components.NameAlert
import aaravgupta.cisum.ui.theme.sf
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.layout.ContentScale
import coil.compose.AsyncImage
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
import aaravgupta.cisum.ui.theme.CisumIcons
import androidx.compose.material3.Icon
import aaravgupta.cisum.ui.theme.Text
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
 * Profile/ProfileView.swift, plus what iOS lacks: changing the photo and the username.
 * ponytail: no Apple/Google linking rows, no Spotify toggles yet (anonymous mode, sync, writes).
 */
@Composable
fun ProfileScreen(
    onBack: () -> Unit,
    onLogin: () -> Unit,
    onYouTubeLogin: () -> Unit,
    onSpotifyLogin: () -> Unit,
    viewModel: ProfileViewModel = hiltViewModel(),
) {
    val user by viewModel.user.collectAsStateWithLifecycle()
    val busy by viewModel.busy.collectAsStateWithLifecycle()
    val error by viewModel.error.collectAsStateWithLifecycle()
    var renaming by remember { mutableStateOf(false) }
    val pickPhoto = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { it?.let(viewModel::setPhoto) }
    val youtubeConnected by viewModel.youtubeConnected.collectAsStateWithLifecycle()
    val spotifyAccount by viewModel.spotifyAccount.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    FormScreen("Profile", onBack) {
        Header(user, busy == ProfileViewModel.Busy.Photo, onLogin) {
            pickPhoto.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
        }
        CompositionLocalProvider(LocalFormRowColor provides Cisum.colors.surfaceRaised) {
            user?.let { me ->
                FormSection("Account") {
                    if (me.fullName.isNotEmpty()) FormLabeled("Name", me.fullName, separator = false)
                    FormRow(separator = me.fullName.isNotEmpty(), onClick = { renaming = true }) {
                        Text("Username", style = IOSFont.body, color = Cisum.colors.textPrimary, modifier = Modifier.weight(1f))
                        if (busy == ProfileViewModel.Busy.Username) ActivityIndicator(Cisum.colors.systemSecondary)
                        else Text(me.username?.let { "@$it" } ?: "Add", style = IOSFont.body, color = Cisum.colors.systemSecondary)
                        FormChevron()
                    }
                    FormRow(onClick = viewModel::signOut) {
                        Text("Sign Out", style = IOSFont.body, color = Cisum.colors.textDestructive, modifier = Modifier.weight(1f))
                        if (busy == ProfileViewModel.Busy.SignOut) ActivityIndicator(Cisum.colors.systemSecondary)
                    }
                }
            }
            FormSection(
                "Connected services",
                footer = "Signed out, cisum still finds every artist, album and playlist through YouTube Music and Apple's catalogue.",
            ) {
                ServiceRow("YouTube", if (youtubeConnected) "Connected" else "Personalised search", separator = false, tile = {
                    IconTile(CisumIcons.PlayRectangle, Color(0xFFFF383C), size = 30.dp, radius = 7.dp, gradient = false, symbol = 17.dp)
                }) {
                    if (youtubeConnected) CisumButton("Disconnect", viewModel::disconnectYouTube, prominent = false, small = true, destructive = true)
                    else CisumButton("Connect", onYouTubeLogin, prominent = false, small = true)
                }
                ServiceRow("Spotify", spotifyAccount ?: "Your playlists and liked songs", tile = {
                    IconTile(CisumIcons.Note, Color(0xFF34C759), size = 30.dp, radius = 7.dp, gradient = false, symbol = 17.dp)
                }) {
                    if (spotifyAccount != null) CisumButton("Disconnect", viewModel::disconnectSpotify, prominent = false, small = true, destructive = true)
                    else CisumButton("Connect", onSpotifyLogin, prominent = false, small = true)
                }
            }
            FormSection {
                ServiceRow("Share diagnostics", "Recent app logs, for bug reports", separator = false, onClick = {
                    scope.launch { shareDiagnostics(context) }
                }, tile = {
                    IconTile(CisumIcons.DocSearch, Color(0xFF8E8E93), size = 30.dp, radius = 7.dp, gradient = false, symbol = 17.dp)
                }) {
                    Icon(CisumIcons.Share, "Share", tint = Cisum.colors.textSecondary, modifier = Modifier.size(22.dp))
                }
            }
        }
    }
    if (renaming) UsernameAlert(user?.username.orEmpty(), { renaming = false }) { renaming = false; viewModel.setUsername(it) }
    error?.let { CisumAlert("That didn't work", { viewModel.error.value = null }, message = it, cancel = null) }
}

@Composable
private fun UsernameAlert(current: String, onDismiss: () -> Unit, onSave: (String) -> Unit) =
    NameAlert("Username", "Save", current, onDismiss) { if (it.removePrefix("@") != current) onSave(it) else onDismiss() }

/** The one large thing on the page: who this is. Signed in, a tap on the photo changes it. */
@Composable
private fun Header(user: CisumUser?, uploading: Boolean, onLogin: () -> Unit, onPhoto: () -> Unit) = Column(
    Modifier.fillMaxWidth().padding(vertical = 24.dp),
    horizontalAlignment = Alignment.CenterHorizontally,
    verticalArrangement = Arrangement.spacedBy(14.dp),
) {
    val c = Cisum.colors
    Box(
        Modifier.size(96.dp).clip(CircleShape).background(c.surfaceRaised)
            .then(if (user != null) Modifier.clickable(enabled = !uploading, onClickLabel = "Change photo", onClick = onPhoto) else Modifier),
        contentAlignment = Alignment.Center,
    ) {
        when {
            user == null -> Icon(CisumIcons.Person, null, tint = c.textSecondary, modifier = Modifier.size(43.dp))
            user.imageUrl != null -> AsyncImage(user.imageUrl, "Profile photo", contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            else -> Text(user.initials, style = sf(38f, FontWeight.SemiBold), color = c.textPrimary)
        }
        if (uploading) Box(Modifier.fillMaxSize().background(c.surfaceRaised.copy(alpha = 0.7f)), contentAlignment = Alignment.Center) {
            ActivityIndicator(c.textPrimary, size = 24.dp)
        }
    }
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(user?.displayName ?: "Guest", style = IOSFont.title2, fontWeight = FontWeight.Bold, color = c.textPrimary)
        Text(
            if (user != null) user.email ?: "Signed in" else "Sign in to sync your library and link your services",
            style = IOSFont.subheadline, color = c.systemSecondary, textAlign = TextAlign.Center,
        )
    }
    if (user == null) CisumButton("Sign In", onLogin, Modifier.padding(top = 4.dp))
    else CisumButton(if (user.imageUrl == null) "Add Photo" else "Change Photo", onPhoto, prominent = false, small = true, enabled = !uploading)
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
) = FormRow(separator = separator, onClick = onClick, separatorInset = 60.dp, minHeight = 72.dp) {
    tile()
    Column(Modifier.padding(start = 6.dp, top = 2.dp, bottom = 2.dp).weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(title, style = IOSFont.body, color = Cisum.colors.textPrimary)
        Text(status, style = IOSFont.footnote, color = Cisum.colors.systemSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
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
