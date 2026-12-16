package aaravgupta.cisum.ui.screens.profile

import aaravgupta.cisum.data.remote.youtube.YouTubeOAuthClient
import aaravgupta.cisum.ui.components.ToolbarButton
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Explore
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject

sealed interface AuthPhase {
    data object Loading : AuthPhase
    data class CodeReceived(val code: YouTubeOAuthClient.DeviceCode) : AuthPhase
    data class Error(val message: String) : AuthPhase
    data object Done : AuthPhase
}

/** YouTubeOAuthDeviceFlowView's `runAuthFlow`: a code, then polling until it's entered. Leaving the screen cancels it. */
@HiltViewModel
class YouTubeLoginViewModel @Inject constructor(private val youtube: YouTubeOAuthClient) : ViewModel() {
    private val mutablePhase = MutableStateFlow<AuthPhase>(AuthPhase.Loading)
    val phase = mutablePhase.asStateFlow()

    init { run() }

    fun run() {
        mutablePhase.value = AuthPhase.Loading
        viewModelScope.launch {
            mutablePhase.value = try {
                val code = youtube.start()
                mutablePhase.value = AuthPhase.CodeReceived(code)
                youtube.poll(code)
                AuthPhase.Done
            } catch (e: Exception) {
                if (e is kotlinx.coroutines.CancellationException) throw e
                AuthPhase.Error(e.message ?: "Sign-in failed.")
            }
        }
    }
}

private val SystemBlue = Color(0xFF0088FF)
private val SystemRed = Color(0xFFFF383C)

/** YouTubeSDK's YouTubeOAuthDeviceFlowView: "Sign in to YouTube". */
@Composable
fun YouTubeLoginScreen(onDone: () -> Unit, vm: YouTubeLoginViewModel = hiltViewModel()) {
    val c = Cisum.colors
    val phase by vm.phase.collectAsStateWithLifecycle()
    if (phase == AuthPhase.Done) { androidx.compose.runtime.LaunchedEffect(Unit) { onDone() } }

    Column(Modifier.fillMaxSize().background(c.surfaceBackground).statusBarsPadding()) {
        Box(Modifier.fillMaxWidth().height(54.dp).padding(horizontal = 8.dp)) {
            Row(Modifier.align(Alignment.CenterStart)) { ToolbarButton("Cancel", onClick = onDone) }
            Text("Sign in to YouTube", style = IOSFont.headline, color = c.textPrimary, modifier = Modifier.align(Alignment.Center))
        }
        Box(Modifier.fillMaxSize().padding(bottom = 120.dp), contentAlignment = Alignment.Center) {
            when (val p = phase) {
                AuthPhase.Loading, AuthPhase.Done -> Column(Modifier.padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    CircularProgressIndicator(color = c.textSecondary, strokeWidth = 3.dp, modifier = Modifier.size(28.dp))
                    Text("Starting authentication...", style = IOSFont.body, color = c.textSecondary)
                }
                is AuthPhase.CodeReceived -> CodeReceived(p.code)
                is AuthPhase.Error -> Column(Modifier.padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    Icon(Icons.Outlined.WarningAmber, null, tint = SystemRed, modifier = Modifier.size(40.dp))
                    Text(p.message, style = IOSFont.callout, color = SystemRed, textAlign = TextAlign.Center)
                    Bordered("Try Again", onClick = vm::run)
                }
            }
        }
    }
}

@Composable
private fun CodeReceived(code: YouTubeOAuthClient.DeviceCode) {
    val c = Cisum.colors
    val context = LocalContext.current
    var copied by remember { mutableStateOf(false) }
    val copy = { context.copy(code.userCode); copied = true }
    Column(Modifier.padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(32.dp)) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("Enter this code:", style = IOSFont.headline, color = c.textSecondary)
            Text(
                code.userCode, fontSize = 36.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace, color = c.textPrimary,
                modifier = Modifier.clip(RoundedCornerShape(12.dp))
                    .background(if (c.isDark) Color(0xFF2C2C2E) else Color(0xFFE5E5EA))
                    .padding(horizontal = 24.dp, vertical = 16.dp),
            )
            Bordered(if (copied) "Copied" else "Copy code", if (copied) Icons.Filled.Check else Icons.Outlined.ContentCopy, onClick = copy)
            Text("Code expires in ${code.expiresIn / 60} minutes", style = IOSFont.caption, color = c.textTertiary)
        }
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(SystemBlue)
                    .clickable {
                        copy()
                        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.google.com/device")))
                    }
                    .padding(vertical = 14.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Outlined.Explore, null, tint = Color.White, modifier = Modifier.size(20.dp))
                Text("Open Google Sign-in Page", style = IOSFont.headline, color = Color.White)
            }
            Text("Or visit", style = IOSFont.caption, color = c.textTertiary)
            Text("google.com/device", style = IOSFont.body, fontFamily = FontFamily.Monospace, color = SystemBlue)
        }
        Row(Modifier.height(24.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            CircularProgressIndicator(color = c.textSecondary, strokeWidth = 2.dp, modifier = Modifier.size(16.dp))
            Text("Waiting for authorization...", style = IOSFont.subheadline, color = c.textSecondary)
        }
    }
}

/** `.buttonStyle(.bordered)`: tinted capsule, accent text. */
@Composable
private fun Bordered(text: String, icon: androidx.compose.ui.graphics.vector.ImageVector? = null, onClick: () -> Unit) {
    Row(
        Modifier.clip(CircleShape).background(SystemBlue.copy(alpha = 0.15f)).clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 7.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) Icon(icon, null, tint = SystemBlue, modifier = Modifier.size(17.dp))
        Text(text, style = IOSFont.body, color = SystemBlue)
    }
}

private fun Context.copy(text: String) =
    getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("YouTube code", text))
