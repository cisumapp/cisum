package aaravgupta.cisum.update

import aaravgupta.cisum.BuildConfig
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.IntentCompat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import java.net.URL

/**
 * Self-update from GitHub Releases (no Play Store). CI publishes `android-*` releases with one
 * `cisum-android-<versionCode>.apk`. Installing goes through PackageInstaller with
 * USER_ACTION_NOT_REQUIRED: Android asks once to allow installs from cisum, then later updates
 * install without a prompt (minSdk 31, and cisum is updating itself).
 */
object Updater {
    data class Update(val code: Int, val name: String, val url: String)

    private val apk = Regex("""cisum-android-(\d+)\.apk""")

    suspend fun check(): Update? = withContext(Dispatchers.IO) {
        if (!BuildConfig.UPDATES) return@withContext null
        val releases = JSONArray(URL("https://api.github.com/repos/cisumapp/cisum/releases?per_page=30").readText())
        for (i in 0 until releases.length()) {
            val r = releases.getJSONObject(i)
            if (r.optBoolean("draft") || !r.getString("tag_name").startsWith("android-")) continue
            val assets = r.getJSONArray("assets")
            for (j in 0 until assets.length()) {
                val a = assets.getJSONObject(j)
                val code = apk.matchEntire(a.getString("name"))?.groupValues?.get(1)?.toInt() ?: continue
                return@withContext if (code > BuildConfig.VERSION_CODE)
                    Update(code, r.optString("name", "cisum"), a.getString("browser_download_url")) else null
            }
        }
        null
    }

    suspend fun install(context: Context, update: Update) = withContext(Dispatchers.IO) {
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
            URL(update.url).openStream().use { input ->
                session.openWrite("cisum.apk", 0, -1).use { out ->
                    input.copyTo(out)
                    session.fsync(out)
                }
            }
            val status = PendingIntent.getBroadcast(
                context, id, Intent(context, UpdateReceiver::class.java),
                PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            session.commit(status.intentSender)
        }
    }
}

/** First update: Android hands back its "allow installs from cisum" / confirm screen; show it. */
class UpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -1) != PackageInstaller.STATUS_PENDING_USER_ACTION) return
        val confirm = IntentCompat.getParcelableExtra(intent, Intent.EXTRA_INTENT, Intent::class.java) ?: return
        context.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}

@Composable
fun UpdatePrompt() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var update by remember { mutableStateOf<Updater.Update?>(null) }
    var downloading by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { update = runCatching { Updater.check() }.getOrNull() }
    val u = update ?: return
    AlertDialog(
        onDismissRequest = { if (!downloading) update = null },
        title = { Text("Update available") },
        text = { Text(if (downloading) "Downloading ${u.name}…" else "${u.name} is ready to install.") },
        confirmButton = {
            TextButton(enabled = !downloading, onClick = {
                downloading = true
                scope.launch {
                    runCatching { Updater.install(context, u) }
                    downloading = false
                    update = null
                }
            }) { Text("Update") }
        },
        dismissButton = { TextButton(enabled = !downloading, onClick = { update = null }) { Text("Later") } },
    )
}
