package aaravgupta.cisum.ui.screens.profile

import aaravgupta.cisum.R
import aaravgupta.cisum.data.remote.account.CisumAccount
import aaravgupta.cisum.ui.components.ActivityIndicator
import aaravgupta.cisum.ui.components.IOSMotion
import aaravgupta.cisum.ui.components.InlineNavigationBar
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.CisumIcons
import aaravgupta.cisum.ui.theme.IOSFont
import aaravgupta.cisum.ui.theme.Text
import aaravgupta.cisum.ui.theme.sf
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.clerk.api.sso.OAuthProvider
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.launch
import javax.inject.Inject

@HiltViewModel
class LoginViewModel @Inject constructor(private val account: CisumAccount) : ViewModel() {
    enum class Page { Email, Password, Profile, Verify }

    var page by mutableStateOf(Page.Email); private set
    var newUser by mutableStateOf(false); private set
    var busy by mutableStateOf(false); private set
    var error by mutableStateOf<String?>(null); private set
    var done by mutableStateOf(false); private set
    private var oauth = false
    /** Where the code page was reached from, for its back button. */
    private var beforeVerify = Page.Profile

    var email by mutableStateOf("")
    var password by mutableStateOf("")
    var first by mutableStateOf("")
    var last by mutableStateOf("")
    var username by mutableStateOf("")
    var code by mutableStateOf("")

    fun changeEmail(value: String) { email = value; newUser = false }

    val ready get() = !busy && when (page) {
        Page.Email -> email.isNotBlank()
        Page.Password -> password.isNotEmpty()
        // iOS lets an empty last name through, and Clerk then refuses it.
        Page.Profile -> first.isNotBlank() && last.isNotBlank() && username.isNotBlank()
        Page.Verify -> code.length >= 6
    }

    fun next() {
        if (!ready) return
        error = null
        when {
            page == Page.Email -> page = Page.Password
            page == Page.Password && newUser -> page = Page.Profile
            page == Page.Password -> attempt { account.signIn(email.trim(), password) }
            page == Page.Profile && oauth -> attempt { account.completeProfile(first.trim(), last.trim(), handle) }
            page == Page.Profile -> attempt { account.signUp(email.trim(), password, first.trim(), last.trim(), handle) }
            else -> attempt { account.verify(code) }
        }
    }

    fun signInWith(provider: OAuthProvider) {
        if (busy) return
        error = null
        attempt { account.signInWith(provider) }
    }

    fun back() {
        error = null
        when (page) {
            Page.Email -> Unit
            Page.Password -> { password = ""; page = Page.Email }
            Page.Profile -> { page = if (oauth) Page.Email else Page.Password; oauth = false }
            Page.Verify -> { code = ""; page = beforeVerify }
        }
    }

    /** The field's placeholder is "@username", so people type the @. */
    private val handle get() = username.trim().removePrefix("@")

    private fun attempt(action: suspend () -> CisumAccount.Step) {
        busy = true
        viewModelScope.launch {
            try {
                when (val step = action()) {
                    CisumAccount.Step.Done -> done = true
                    CisumAccount.Step.NotFound -> { newUser = true; page = Page.Profile }
                    CisumAccount.Step.NeedsProfile -> { newUser = true; oauth = true; page = Page.Profile }
                    CisumAccount.Step.NeedsCode -> { beforeVerify = page; page = Page.Verify }
                    CisumAccount.Step.Cancelled -> Unit
                    is CisumAccount.Step.Failed -> error = step.message
                }
            } finally { busy = false }
        }
    }
}

/** Authentication/LoginView.swift, opened from Profile: bottom-anchored, one question at a time. */
@Composable
fun LoginScreen(onDone: () -> Unit, vm: LoginViewModel = hiltViewModel()) {
    val c = Cisum.colors
    val page = vm.page
    LaunchedEffect(vm.done) { if (vm.done) onDone() }
    BackHandler(page != LoginViewModel.Page.Email) { vm.back() }

    BoxWithConstraints(Modifier.fillMaxSize().background(c.surfaceBackground).navigationBarsPadding().imePadding()) {
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).heightIn(min = maxHeight).padding(horizontal = 24.dp)
                .padding(top = 120.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.Bottom),
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
                if (page != LoginViewModel.Page.Email) Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(44.dp).clip(CircleShape).clickable(onClickLabel = "Back") { vm.back() }, contentAlignment = Alignment.CenterStart) {
                        Icon(CisumIcons.ChevronLeft, "Back", tint = c.textPrimary, modifier = Modifier.size(20.dp))
                    }
                    Text(
                        when (page) {
                            LoginViewModel.Page.Email -> ""
                            LoginViewModel.Page.Password -> if (vm.newUser) "Create a password" else "Enter your password"
                            LoginViewModel.Page.Profile -> "Almost there"
                            LoginViewModel.Page.Verify -> "Check your email"
                        },
                        style = IOSFont.title2, fontWeight = FontWeight.Bold, color = c.textPrimary,
                    )
                }
                val spring = IOSMotion.spring<androidx.compose.ui.unit.IntOffset>(0.45, 0.85)
                AnimatedContent(
                    page, label = "loginPage",
                    transitionSpec = {
                        (slideInHorizontally(spring) { it } + fadeIn(IOSMotion.smooth(0.3))) togetherWith
                            (slideOutHorizontally(spring) { -it } + fadeOut(IOSMotion.smooth(0.3)))
                    },
                ) { Fields(vm, it) }
                AnimatedVisibility(vm.error != null, enter = fadeIn(), exit = fadeOut()) { ErrorBanner(vm.error.orEmpty()) }
                ActionButton(vm)
            }
            AnimatedVisibility(page == LoginViewModel.Page.Email, enter = fadeIn() + slideInVertically { it / 2 }, exit = fadeOut() + slideOutVertically { it / 2 }) { Social(vm) }
        }
        InlineNavigationBar("", onDone) {}
    }
}

@Composable
private fun Fields(vm: LoginViewModel, page: LoginViewModel.Page) = Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
    when (page) {
        LoginViewModel.Page.Email -> Field("Email", vm.email, vm::changeEmail, vm::next, type = KeyboardType.Email, autofill = ContentType.EmailAddress)
        LoginViewModel.Page.Password -> Field(
            "Password", vm.password, { vm.password = it }, vm::next, type = KeyboardType.Password, secret = true,
            autofill = if (vm.newUser) ContentType.NewPassword else ContentType.Password,
        )
        LoginViewModel.Page.Profile -> {
            Field("First Name", vm.first, { vm.first = it }, null, "First", words = true, autofill = ContentType.PersonFirstName)
            Field("Last Name", vm.last, { vm.last = it }, null, "Last", words = true, autofill = ContentType.PersonLastName)
            Field("Username", vm.username, { vm.username = it }, vm::next, "@username", autofill = ContentType.NewUsername)
        }
        LoginViewModel.Page.Verify -> Field(
            "Code", vm.code, { vm.code = it.filter(Char::isDigit).take(6) }, vm::next, type = KeyboardType.Number,
            note = if (vm.email.isNotBlank()) "Sent to ${vm.email.trim()}" else null, autofill = ContentType.SmsOtpCode,
        )
    }
}

@Composable
private fun Field(
    label: String, value: String, onChange: (String) -> Unit,
    /** The keyboard's Done; null moves to the next field. */
    onSubmit: (() -> Unit)?,
    placeholder: String = "", note: String? = null, type: KeyboardType = KeyboardType.Text, secret: Boolean = false, words: Boolean = false, autofill: ContentType,
) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    val c = Cisum.colors
    val focus = LocalFocusManager.current
    Text(label, style = IOSFont.title2, fontWeight = FontWeight.SemiBold, color = c.textPrimary)
    if (note != null) Text(note, style = IOSFont.footnote, color = c.systemSecondary)
    BasicTextField(
        value, onChange, singleLine = true,
        textStyle = IOSFont.body.copy(color = c.textPrimary), cursorBrush = SolidColor(c.textLink),
        visualTransformation = if (secret) PasswordVisualTransformation() else VisualTransformation.None,
        keyboardOptions = KeyboardOptions(
            capitalization = if (words) KeyboardCapitalization.Words else KeyboardCapitalization.None,
            autoCorrectEnabled = false, keyboardType = type, imeAction = if (onSubmit != null) ImeAction.Done else ImeAction.Next,
        ),
        keyboardActions = KeyboardActions(onDone = { onSubmit?.invoke() }, onNext = { focus.moveFocus(FocusDirection.Down) }),
        modifier = Modifier.fillMaxWidth().semantics { contentDescription = label; contentType = autofill },
    ) { inner ->
        Box(Modifier.clip(RoundedCornerShape(6.dp)).background(c.surfaceRaised).padding(12.dp)) {
            if (value.isEmpty()) Text(placeholder, style = IOSFont.body, color = c.systemTertiary)
            inner()
        }
    }
}

@Composable
private fun ErrorBanner(message: String) {
    val c = Cisum.colors
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).background(c.textDestructive.copy(alpha = 0.12f)).padding(12.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(CisumIcons.Warning, null, tint = c.textDestructive, modifier = Modifier.size(17.dp))
        Text(message, style = sf(12f, FontWeight.Medium), color = c.textDestructive)
    }
}

@Composable
private fun ActionButton(vm: LoginViewModel) {
    val c = Cisum.colors
    val fill by animateColorAsState(if (vm.ready) c.accentFill else c.fillStrong, IOSMotion.easeInOut(0.2), label = "fill")
    val ink by animateColorAsState(if (vm.ready) c.textOnAccent else c.textTertiary, IOSMotion.easeInOut(0.2), label = "ink")
    Capsule(fill, vm.ready, vm::next) {
        if (vm.busy) ActivityIndicator(ink)
        Text(
            when (vm.page) {
                LoginViewModel.Page.Email -> "Next"
                LoginViewModel.Page.Password -> if (vm.busy) "Signing In..." else "Continue"
                LoginViewModel.Page.Profile -> if (vm.busy) "Creating Account..." else "Create Account"
                LoginViewModel.Page.Verify -> if (vm.busy) "Verifying..." else "Verify"
            },
            style = sf(16f, FontWeight.SemiBold), color = ink,
        )
    }
}

@Composable
private fun Social(vm: LoginViewModel) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    val c = Cisum.colors
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(Modifier.weight(1f).height(1.dp).background(c.separatorLine))
        Text("or", style = sf(14f), color = c.textSecondary)
        Box(Modifier.weight(1f).height(1.dp).background(c.separatorLine))
    }
    // Apple's button: white on dark, black on light.
    val apple = if (c.isDark) Color.Black else Color.White
    Capsule(if (c.isDark) Color.White else Color.Black, !vm.busy, { vm.signInWith(OAuthProvider.APPLE) }) {
        Icon(CisumIcons.AppleLogo, null, tint = apple, modifier = Modifier.size(18.dp))
        Text("Continue with Apple", style = sf(16f, FontWeight.SemiBold), color = apple)
    }
    Capsule(c.surfaceRaised, !vm.busy, { vm.signInWith(OAuthProvider.GOOGLE) }) {
        Image(painterResource(R.drawable.google_logo), null, Modifier.size(18.dp))
        Text("Continue with Google", style = sf(16f, FontWeight.SemiBold), color = c.textPrimary)
    }
}

/** The page's full-width buttons, dimming a little while pressed (`cisumPlain`). */
@Composable
private fun Capsule(fill: Color, enabled: Boolean, onClick: () -> Unit, content: @Composable RowScope.() -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    Row(
        Modifier.fillMaxWidth().height(50.dp).graphicsLayer { alpha = if (pressed) 0.7f else 1f }.clip(CircleShape).background(fill)
            .clickable(interaction, null, enabled = enabled, onClick = onClick),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically, content = content,
    )
}
