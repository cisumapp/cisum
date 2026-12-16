package aaravgupta.cisum.data.remote.youtube

import aaravgupta.cisum.swift.SwiftBridge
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

    /** Waits for the code to be entered. Throws when it expires or Google refuses. */
    suspend fun poll(code: DeviceCode) = update(
        SwiftBridge.call("youtube.auth.poll", "deviceCode" to code.deviceCode, "interval" to code.interval, "expiresIn" to code.expiresIn),
    )

    /** Refreshes a stored token; at launch and when Profile opens. */
    suspend fun refresh() = update(SwiftBridge.call("youtube.auth.status"))

    suspend fun signOut() = update(SwiftBridge.call("youtube.auth.signOut"))

    private fun update(reply: String) { mutableConnected.value = JSONObject(reply).getBoolean("connected") }
}
