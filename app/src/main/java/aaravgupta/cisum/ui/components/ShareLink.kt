package aaravgupta.cisum.ui.components

import aaravgupta.cisum.swift.SwiftBridge
import android.content.Context
import android.content.Intent
import org.json.JSONObject

/** A cisum.studio link from Swift, or null when it has none. */
suspend fun cisumLink(method: String, vararg args: Pair<String, Any?>): String? =
    runCatching { JSONObject(SwiftBridge.call(method, *args)).getString("url") }.getOrNull()

/** iOS's `ShareLink`: the cisum link from Swift (`link.song`, `link.playlist`, `link.library`) in the share sheet. */
suspend fun shareCisumLink(context: Context, method: String, vararg args: Pair<String, Any?>) {
    val url = cisumLink(method, *args) ?: return
    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, url), null))
}
