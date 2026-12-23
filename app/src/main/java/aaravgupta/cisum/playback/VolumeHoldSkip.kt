package aaravgupta.cisum.playback

import aaravgupta.cisum.data.settings.AppSettings
import aaravgupta.cisum.service.PlaybackController
import android.content.Context
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.KeyEvent
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Settings > Volume Buttons: holding a volume button while music plays skips, again every repeat
 * interval; a tap still changes the volume.
 * ponytail: only while cisum is on screen. Android gives volume keys to the front activity alone.
 */
@Singleton
class VolumeHoldSkip @Inject constructor(
    @ApplicationContext context: Context,
    private val settings: AppSettings,
    private val playback: PlaybackController,
) {
    private val audio = context.getSystemService(AudioManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private var heldKey = 0
    private var latched = false
    private var volumeBefore = 0
    private var releasedAt = 0L

    private val skip = object : Runnable {
        override fun run() {
            val s = settings.settings.value
            if (!latched && s.volumeHoldLocksVolume) audio.setStreamVolume(AudioManager.STREAM_MUSIC, volumeBefore, 0)
            latched = true
            if ((heldKey == KeyEvent.KEYCODE_VOLUME_UP) == s.volumeUpSkipsForward) playback.skipToNext() else playback.skipToPrevious()
            main.postDelayed(this, (s.volumeHoldRepeat * 1000).toLong())
        }
    }

    /** Whether the key is spent here rather than changing the volume. */
    fun handle(event: KeyEvent): Boolean {
        val key = event.keyCode
        if (key != KeyEvent.KEYCODE_VOLUME_UP && key != KeyEvent.KEYCODE_VOLUME_DOWN) return false
        val s = settings.settings.value
        if (event.action == KeyEvent.ACTION_UP) {
            if (key != heldKey) return false
            main.removeCallbacks(skip)
            heldKey = 0
            if (latched) releasedAt = SystemClock.uptimeMillis()
            return latched
        }
        if (event.repeatCount > 0) return heldKey == key && (latched || s.volumeHoldLocksVolume)
        if (!s.volumeHoldSkips || !playback.playbackState.value.isPlaying) return false
        // Let go and pressed again within the release timeout: still the same hold.
        val continues = latched && SystemClock.uptimeMillis() - releasedAt < s.volumeHoldRelease * 1000
        heldKey = key
        latched = continues
        if (!continues) volumeBefore = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
        main.removeCallbacks(skip)
        main.postDelayed(skip, if (continues) 0 else (s.volumeHoldThreshold * 1000).toLong())
        return continues
    }
}
