package aaravgupta.cisum.data.remote.youtube

import aaravgupta.cisum.swift.SwiftBridge
import aaravgupta.cisum.swift.SwiftBridgeException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.json.JSONObject

/**
 * YouTubeSDK's YouTubeOAuthClient over the Swift bridge (`youtube.auth.*`): Google's device
 * flow, with the token kept and refreshed by Swift and used for YouTube Music requests.
 */
class YouTubeOAuthClient {
    data class DeviceCode(val deviceCode: String, val userCode: String, val verificationUrl: String, val expiresIn: Int, val interval: Int)

    private val mutableConnected = MutableStateFlow(false)
    val connected: StateFlow<Boolean> = mutableConnected.asStateFlow()

    suspend fun start(): DeviceCode = JSONObject(SwiftBridge.call("youtube.auth.start")).run {
        DeviceCode(getString("deviceCode"), getString("userCode"), getString("verificationUrl"), getInt("expiresIn"), getInt("interval"))
    }

    /**
     * Waits for the code to be entered. Throws when it expires or Google refuses. A dropped
     * connection (the app backgrounded while the user is in the browser) polls again instead.
     */
    suspend fun poll(code: DeviceCode) {
        val expiresAt = System.currentTimeMillis() + code.expiresIn * 1000L
        while (true) {
            val left = ((expiresAt - System.currentTimeMillis()) / 1000).toInt()
            if (left <= 0) throw SwiftBridgeException("The code has expired. Please try again.")
            try {
                return update(SwiftBridge.call("youtube.auth.poll", "deviceCode" to code.deviceCode, "interval" to code.interval, "expiresIn" to left))
            } catch (e: SwiftBridgeException) {
                if (e.message?.contains("NSURLErrorDomain") != true) throw SwiftBridgeException(e.message.oauthMessage())
                delay(code.interval * 1000L)
            }
        }
    }

    /** Refreshes a stored token; at launch and when Profile opens. */
    suspend fun refresh() = update(SwiftBridge.call("youtube.auth.status"))

    suspend fun signOut() = update(SwiftBridge.call("youtube.auth.signOut"))

    /** OAuthError's `errorDescription`, as iOS shows it (the bridge sends the case name). */
    private fun String?.oauthMessage() = when {
        this == null -> "Sign-in failed."
        startsWith("expiredCode") -> "The code has expired. Please try again."
        startsWith("invalidClient") -> "Invalid client credentials."
        startsWith("unauthorizedClient") -> "Unauthorized client."
        startsWith("invalidResponse") -> "Invalid response from server"
        else -> this
    }

    private fun update(reply: String) { mutableConnected.value = JSONObject(reply).getBoolean("connected") }
}
