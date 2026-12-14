package aaravgupta.cisum

import aaravgupta.cisum.data.remote.youtube.YouTubeOAuthClient
import aaravgupta.cisum.di.ApplicationScope
import aaravgupta.cisum.perf.Perf
import aaravgupta.cisum.swift.SwiftJS
import android.app.Application
import dagger.hilt.android.HiltAndroidApp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import javax.inject.Inject

@HiltAndroidApp
class cisumApplication : Application() {
    @Inject lateinit var oauth: YouTubeOAuthClient
    @Inject @ApplicationScope lateinit var scope: CoroutineScope

    override fun onCreate() {
        super.onCreate()
        Perf.mark("app.onCreate")
        // On the main thread, before anything else touches Swift: libdispatch binds its main queue to
        // the thread that loads it, and the main actor must be Android's main thread.
        // What Foundation can't see on Android: $HOME (XDG dirs, where Swift keeps the Home feed
        // cache) and the device's country (Locale.current has no region; charts follow it).
        android.system.Os.setenv("HOME", filesDir.path, true)
        android.system.Os.setenv("CISUM_DEVICE_REGION", java.util.Locale.getDefault().country, true)
        aaravgupta.cisum.swift.SwiftBridge.load()
        Perf.time("SwiftJS.install") { SwiftJS.install(this) }
        // visitorData + signature timestamp now, so the first play does not wait on them.
        scope.launch { runCatching { aaravgupta.cisum.swift.SwiftBridge.call("youtube.warmUp") } }
        // A stored YouTube session that no longer validates is dropped, off the main thread.
        scope.launch {
            if (oauth.loadCookies().isNullOrBlank()) return@launch
            if (!oauth.validateSession()) oauth.logout()
        }
    }
}
