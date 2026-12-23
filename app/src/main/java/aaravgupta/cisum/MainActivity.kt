package aaravgupta.cisum

import aaravgupta.cisum.playback.VolumeHoldSkip
import android.view.KeyEvent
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

    override fun dispatchKeyEvent(event: KeyEvent) = volumeHold.handle(event) || super.dispatchKeyEvent(event)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Perf.mark("activity.onCreate")
        Perf.installFrameMetrics(this)
        Perf.glassEnabled = intent.getBooleanExtra("glass", true)

        enableEdgeToEdge()
        setContent {
            cisumTheme {
                cisumApp()
                UpdatePrompt()
            }
        }
    }
}