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
    @Inject lateinit var settings: aaravgupta.cisum.data.settings.AppSettings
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
        android.system.Os.setenv("CISUM_DEVICE_REGION", settings.settings.value.regionCode, true)
        aaravgupta.cisum.swift.SwiftBridge.load()
        // Loads in the background; a signed-in account comes back on its own.
        com.clerk.api.Clerk.initialize(this, aaravgupta.cisum.data.remote.account.CLERK_KEY)
        Perf.time("SwiftJS.install") { SwiftJS.install(this) }
        // visitorData + signature timestamp now, so the first play does not wait on them.
        scope.launch { runCatching { aaravgupta.cisum.swift.SwiftBridge.call("youtube.warmUp") } }
        // A stored YouTube token: refreshed and put to use for YouTube Music requests.
        scope.launch { runCatching { oauth.refresh() } }
    }
}
