package aaravgupta.cisum.data.remote.account

import aaravgupta.cisum.di.ApplicationScope
import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import android.util.Log
import com.clerk.api.Clerk
import com.clerk.api.auth.types.MfaType
import com.clerk.api.auth.types.VerificationType
import com.clerk.api.network.model.error.ClerkErrorResponse
import com.clerk.api.network.serialization.ClerkResult
import com.clerk.api.network.serialization.errorMessage
import com.clerk.api.signin.SignIn
import com.clerk.api.signin.sendMfaEmailCode
import com.clerk.api.signin.verifyMfaCode
import com.clerk.api.signup.SignUp
import com.clerk.api.signup.sendEmailCode
import com.clerk.api.signup.update
import com.clerk.api.signup.verifyCode
import com.clerk.api.sso.OAuthProvider
import com.clerk.api.user.User
import com.clerk.api.user.reload
import com.clerk.api.user.setProfileImage
import com.clerk.api.user.update
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.io.File
import java.io.IOException
import javax.inject.Inject
import javax.inject.Singleton

/** Publishable, as on iOS: the same Clerk instance, so one account works in both apps. */
const val CLERK_KEY = "pk_live_Y2xlcmsuY2lzdW0uc3R1ZGlvJA"

data class CisumUser(
    val id: String,
    val email: String?,
    val firstName: String?,
    val lastName: String?,
    val username: String?,
    /** Null until a photo is set: Clerk's stand-in picture is not one. */
    val imageUrl: String?,
) {
    val fullName get() = listOfNotNull(firstName, lastName).joinToString(" ").trim()
    val displayName get() = fullName.ifEmpty { username?.let { "@$it" } ?: "Signed in" }
    val initials get() = fullName.ifEmpty { username.orEmpty() }
        .split(" ").filter { it.isNotEmpty() }.take(2).joinToString("") { it.take(1) }.uppercase()
}

/** AuthService.swift: cisum accounts, on Clerk. */
@Singleton
class CisumAccount @Inject constructor(
    @ApplicationContext private val context: Context,
    @ApplicationScope private val scope: CoroutineScope,
) {
    sealed interface Step {
        data object Done : Step
        /** No account has this email: sign up instead. */
        data object NotFound : Step
        /** Clerk emailed a code, for [verify]. */
        data object NeedsCode : Step
        /** Google or Apple gave no username: [completeProfile]. */
        data object NeedsProfile : Step
        /** The browser was closed. */
        data object Cancelled : Step
        data class Failed(val message: String) : Step
    }

    val user: StateFlow<CisumUser?> = Clerk.userFlow.map { it?.toCisumUser() }.stateIn(scope, SharingStarted.Eagerly, null)

    private var signIn: SignIn? = null
    private var signUp: SignUp? = null

    suspend fun signIn(email: String, password: String): Step =
        when (val result = Clerk.auth.signInWithPassword { identifier = email; this.password = password }) {
            is ClerkResult.Success -> finish(result.value)
            is ClerkResult.Failure ->
                if (result.error?.errors?.any { it.code == "form_identifier_not_found" } == true) Step.NotFound else result.failed()
        }

    /** Creates the account, or corrects the sign-up a taken username or weak password left unfinished. */
    suspend fun signUp(email: String, password: String, first: String, last: String, username: String): Step {
        val pending = signUp?.takeIf { it.emailAddress == email && it.status == SignUp.Status.MISSING_REQUIREMENTS }
        val result = if (pending != null) pending.update { this.password = password; firstName = first; lastName = last; this.username = username }
        else Clerk.auth.signUp { this.email = email; this.password = password; firstName = first; lastName = last; this.username = username }
        return result.step { finish(it, sendCode = true) }
    }

    /** The emailed code: a new account's, or the one Clerk asks for on a device it hasn't seen. */
    suspend fun verify(code: String): Step {
        signIn?.let { pending -> return pending.verifyMfaCode(code, MfaType.EMAIL_CODE).step { finish(it) } }
        val pending = signUp ?: return Step.Failed("The sign-up expired. Start again.")
        return pending.verifyCode(code, VerificationType.EMAIL).step { finish(it, sendCode = false) }
    }

    /** Google's or Apple's own page, in the browser. */
    suspend fun signInWith(provider: OAuthProvider): Step {
        signIn = null
        return when (val result = Clerk.auth.signInWithOAuth(provider)) {
            is ClerkResult.Success -> {
                val newAccount = result.value.signUp
                val existing = result.value.signIn
                when {
                    newAccount?.status == SignUp.Status.MISSING_REQUIREMENTS -> { signUp = newAccount; Step.NeedsProfile }
                    newAccount != null -> finish(newAccount, sendCode = false)
                    existing != null -> finish(existing)
                    else -> Step.Failed("Sign-in couldn't be completed.")
                }
            }
            is ClerkResult.Failure ->
                if (result.closedBrowser) Step.Cancelled else result.failed()
        }
    }

    /** Closing the page early: the SDK goes on to its sign-up step, and Clerk has nothing to sign up. */
    private val ClerkResult.Failure<ClerkErrorResponse>.closedBrowser get() =
        error?.errors?.any { it.code == "account_transfer_invalid" } == true ||
            error == null && throwable?.message?.contains("cancel", ignoreCase = true) == true

    suspend fun completeProfile(first: String, last: String, username: String): Step {
        val pending = signUp ?: return Step.Failed("The sign-up expired. Start again.")
        return pending.update { firstName = first; lastName = last; this.username = username }.step { finish(it, sendCode = true) }
    }

    private suspend fun finish(result: SignIn): Step = when (result.status) {
        SignIn.Status.COMPLETE -> done()
        SignIn.Status.NEEDS_CLIENT_TRUST, SignIn.Status.NEEDS_SECOND_FACTOR ->
            if (result.supportedSecondFactors?.any { it.strategy == "email_code" } == true) result.sendMfaEmailCode().step { signIn = it; Step.NeedsCode }
            else Step.Failed("This account needs a second step cisum can't do on Android yet.")
        else -> Step.Failed("Sign-in couldn't be completed.")
    }

    private suspend fun finish(result: SignUp, sendCode: Boolean): Step {
        signUp = result
        return when {
            result.status == SignUp.Status.COMPLETE -> done()
            "email_address" in result.unverifiedFields ->
                if (sendCode) result.sendEmailCode().step { signUp = it; Step.NeedsCode }
                else Step.Failed("That code didn't work. Check the email and try again.")
            result.missingFields.isNotEmpty() -> Step.Failed("Still needed: ${result.missingFields.joinToString { it.replace('_', ' ') }}")
            else -> Step.Failed("Sign-up couldn't be completed.")
        }
    }

    private fun done(): Step {
        signIn = null
        signUp = null
        sync()
        return Step.Done
    }

    suspend fun signOut(): String? = (Clerk.auth.signOut() as? ClerkResult.Failure)?.failed()?.message

    /** Null when it worked, or what went wrong. */
    suspend fun setUsername(username: String): String? {
        val me = Clerk.user ?: return "You're signed out."
        return (me.update(User.UpdateParams(username = username)) as? ClerkResult.Failure)?.failed()?.message.also { if (it == null) refresh() }
    }

    suspend fun setPhoto(uri: Uri): String? {
        val me = Clerk.user ?: return "You're signed out."
        val file = File(context.cacheDir, "profile.jpg")
        try {
            withContext(Dispatchers.IO) { shrink(uri, file) }
            return (me.setProfileImage(file) as? ClerkResult.Failure)?.failed()?.message.also { if (it == null) refresh() }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w(TAG, "photo", e)
            return "That picture couldn't be used."
        } finally {
            file.delete()
            File(context.cacheDir, "compressed_profile.jpg").delete() // the SDK's own copy
        }
    }

    /** A camera photo is several thousand pixels wide; 1024 is plenty for an avatar. ImageDecoder also turns it upright. */
    private fun shrink(uri: Uri, to: File) {
        val bitmap = ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { decoder, info, _ ->
            val scale = 1024f / maxOf(info.size.width, info.size.height)
            if (scale < 1f) decoder.setTargetSize((info.size.width * scale).toInt().coerceAtLeast(1), (info.size.height * scale).toInt().coerceAtLeast(1))
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        }
        to.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, 90, it) }
    }

    private suspend fun refresh() {
        Clerk.user?.reload()
        sync()
    }

    /** SupabaseService.syncUserFromClerk: the account's row in `app_users`. Like iOS, a failure only logs. */
    private fun sync() {
        val me = Clerk.user ?: return
        val body = JSONObject()
            .put("clerk_user_id", me.id)
            .put("email", me.primaryEmailAddress?.emailAddress ?: JSONObject.NULL)
            .put("full_name", me.toCisumUser().fullName.ifEmpty { "Unknown" })
            .put("username", me.username ?: JSONObject.NULL)
            .put("image_url", me.imageUrl)
            .put("status", "active")
        scope.launch(Dispatchers.IO) {
            runCatching {
                val request = Request.Builder().url("$SUPABASE/rest/v1/app_users?on_conflict=clerk_user_id")
                    .header("apikey", SUPABASE_KEY)
                    .header("Prefer", "resolution=merge-duplicates,return=minimal")
                    .post(body.toString().toRequestBody("application/json".toMediaType())).build()
                http.newCall(request).execute().use { if (!it.isSuccessful) Log.w(TAG, "sync: HTTP ${it.code}") }
            }.onFailure { Log.w(TAG, "sync: ${it.message}") }
        }
    }

    private val http by lazy { OkHttpClient() }

    private inline fun <T : Any> ClerkResult<T, ClerkErrorResponse>.step(onSuccess: (T) -> Step): Step = when (this) {
        is ClerkResult.Success -> onSuccess(value)
        is ClerkResult.Failure -> failed()
    }

    private fun ClerkResult.Failure<ClerkErrorResponse>.failed() = Step.Failed(
        when {
            error != null -> errorMessage
            throwable is IOException -> "Couldn't reach cisum. Check your connection and try again."
            else -> "Something went wrong. Try again."
        },
    ).also { Log.w(TAG, "clerk: ${error?.errors?.map { it.code }}", throwable) }

    private companion object {
        const val TAG = "CisumAccount"
        // Publishable, as on iOS.
        const val SUPABASE = "https://tsbdnndvgxlypvewsmux.supabase.co"
        const val SUPABASE_KEY = "sb_publishable_4cSeTU18hmF-eRFMBlSEkg_wCdMZzMh"
    }
}

private fun User.toCisumUser() = CisumUser(
    id, (primaryEmailAddress ?: emailAddresses?.firstOrNull())?.emailAddress, firstName, lastName, username,
    @Suppress("DEPRECATION") imageUrl.takeIf { hasImage },
)
