package aaravgupta.cisum

import aaravgupta.cisum.playback.VolumeHoldSkip
import android.content.Intent
import android.view.KeyEvent
import androidx.activity.viewModels
import javax.inject.Inject
import android.os.Bundle
import dagger.hilt.android.AndroidEntryPoint
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import aaravgupta.cisum.perf.Perf
import aaravgupta.cisum.update.UpdatePrompt
import aaravgupta.cisum.ui.theme.cisumTheme

@AndroidEntryPoint
class MainActivity : ComponentActivity() {
    @Inject lateinit var volumeHold: VolumeHoldSkip
    private val shell: ShellViewModel by viewModels()

    override fun dispatchKeyEvent(event: KeyEvent) = volumeHold.handle(event) || super.dispatchKeyEvent(event)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Perf.mark("activity.onCreate")
        Perf.installFrameMetrics(this)
        Perf.glassEnabled = intent.getBooleanExtra("glass", true)

        if (savedInstanceState == null) openLink(intent)

        enableEdgeToEdge()
        setContent {
            cisumTheme {
                cisumApp()
                UpdatePrompt()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        openLink(intent)
    }

    /** iOS's `onOpenURL`. Reopening from Recents hands the old link back, which is not a new tap. */
    private fun openLink(intent: Intent) {
        if (intent.action != Intent.ACTION_VIEW || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        intent.dataString?.let(shell::openLink)
    }
}
