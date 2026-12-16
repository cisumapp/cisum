# cisum Swift SDKs on Android

`AndroidBridge` builds `libCisumBridge.so`. That library holds YouTubeSDK, iTunesKit, LyricsKit
and SpotifySDK, statically linked with the Swift stdlib and Foundation. The Kotlin app
(`cisum-android`, `aaravgupta.cisum.swift.SwiftBridge`) calls it over JNI.

## Setup (macOS host)

Follow https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html.

```bash
swiftly install 6.4.2 && swiftly use --global-default 6.4.2
swift sdk install https://download.swift.org/swift-6.4.2-release/android-sdk/swift-6.4.2-RELEASE/swift-6.4.2-RELEASE_android.artifactbundle.tar.gz \
  --checksum 4d6ad63ea74becd58e123ff58b1b48c3be5ec0db0dff0ea5abe37ac007dd3233
sdkmanager "ndk;30.0.16248370"
ANDROID_NDK_HOME=~/Library/Android/sdk/ndk/30.0.16248370 \
  bash ~/Library/org.swift.swiftpm/swift-sdks/swift-6.4.2-RELEASE_android.artifactbundle/swift-android/scripts/setup-android-sdk.sh
git clone https://github.com/atpugvaraa/swan && (cd swan && swift run -c release swift-android install)
```

Build any one package:

```bash
swift build --swift-sdk swift-6.4.2-RELEASE_android --triple aarch64-unknown-linux-android28 --static-swift-stdlib
```

Build the bridge into the app: `./build-android.sh [path/to/cisum-android]`. It runs swan's
`swift android aar CisumBridge -c release --static-swift-stdlib` (stripped library plus
`libc++_shared.so`) and copies the AAR to the app's `app/libs/CisumBridge.aar`. The Android
release workflow on the android branch runs the same script.

## Checking it without the app

`cisum-probe` makes the same calls from `adb shell`:

```bash
adb push .build/out/Products/Debug-android-aarch64/cisum-probe $NDK_SYSROOT/aarch64-linux-android/libc++_shared.so /data/local/tmp/cisum/
adb shell 'cd /data/local/tmp/cisum && LD_LIBRARY_PATH=. ./cisum-probe youtube.search query="daft punk"'
```

Methods: `youtube.search query`, `youtube.resolve videoId [preferAudio]`, `itunes.search term`,
`itunes.lookup id`, `lyrics.best track artist [album] [duration]`, `spotify.search query`,
`spotify.canvas trackId | title [artist]`, `queue.*`, `home.load | refresh | loadMore key | state`.

The app sets `HOME` to its files directory (Foundation's own home is `/` on Android, so Swift
keeps files in the XDG dirs under it) and `CISUM_DEVICE_REGION` to the phone's country
(`Locale.current` has no region there). Set both when running the probe.

## The bridge

Two JNI exports. `SwiftBridge.nativeCallAsync(method, argsJson, callback)` starts the call as a
Swift Task and returns a handle at once, and `nativeCancel(handle)` cancels that Task. The result
arrives on `callback.onResult(json, error)` from a Swift thread. Kotlin wraps the pair in
`suspendCancellableCoroutine`, so no Kotlin thread blocks on the network, and cancelling a
coroutine (a superseded search, for example) stops the Swift work too.

For JavaScript the call goes the other way. `JNI_OnLoad` caches `SwiftJS.evaluate`, a hidden
WebView preloaded with YouTube's EJS solver, and installs it as `YouTubeJavaScript.evaluator`.
This first version goes through the UI thread.

I wrote the JNI by hand rather than using swift-java `jextract --mode jni`. The API is a handful
of string-in, JSON-out calls, and jextract would add a code generator and a Gradle plugin for no
gain at that size.

## Gotchas

- **Toolchain must match the SDK exactly.** Use swiftly's toolchain, not Xcode's `swift`. With
  6.3.2, manifests failed with `unknown argument: '-target-arch-variant'`, because the old
  OSS swiftc was reading Xcode 27's macOS SDK. 6.4.2 fixes that.
- **`--static-swift-stdlib` link fails** with undefined `BIO_*`/`SSL_*`. SwiftPM leaves libcurl's
  dependencies out of the autolink list. `BridgeCore` links `ssl`, `crypto` and `z` on Android.
  `--build-system native` fails in a different way (`unable to find library -l_CFURLSessionInterface`).
- **`URLSession` lives in `FoundationNetworking`, and `XMLParser` lives in `FoundationXML`**
  off Apple platforms. Each SDK now imports them under `#if canImport(...)`.
- **CryptoKit:** SpotifySDKCore uses swift-crypto's `Crypto` on Android and Linux only.
- **The main actor is Android's main thread.** `MainLooper.swift` watches libdispatch's
  main-queue eventfd from the main `Looper` and drains it, so `@MainActor` code (the play queue)
  runs there. The app must load the library on the main thread: libdispatch binds its main queue
  to the loading thread, and draining from any other thread traps. Hops wait behind UI frames,
  so keep them off latency paths.
- **JNI "UTF" means modified UTF-8.** `NewStringUTF` and `GetStringUTFChars` mangle emoji. The
  bridge uses the UTF-16 `NewString` and `GetStringChars` instead.
- **There's no JavaScriptCore**, so YouTubeSDK's JS n/sig solver and ProviderSDK's JS plugin
  runtime are compiled out. Resolve still returns HLS through the clients that need no solving.
  ProviderSDK is not ported.
- **`Bundle.module`:** an APK has no `*_*.bundle` directory next to the `.so`. That is fine
  today, because the only `Bundle.module` reads sit on the JavaScriptCore path, but any new
  resource read would crash on Android.
- **SpotifyOAuth** (WebView login, SwiftUI and Combine) and the `SpotifySDK` facade are
  `#if canImport(WebKit)`. Android uses `SpotifyAuthService.headless()`, an anonymous
  web-player token.
- **Canvas comes back `null` for anonymous tokens.** Pathfinder answers `"canvas": null`, and
  macOS does the same, so it is not caused by the port.
- **Measure on release builds and on a real phone.** Debug Compose is several times slower. On a
  16 GB Mac that is also running Xcode, the iOS simulator and Figma, the emulator swaps. Its GPU
  calls then time out (4950 ms "frames" in gfxinfo) and its audio stutters, even though Android
  reports 0 underruns for the app's track.
- **KSP and Hilt on AGP 9:** KSP 2.2.x fails with AGP 9's built-in Kotlin, so this uses KSP
  2.3.6. Hilt needs Dagger 2.59 or later, and `@Provides` functions need explicit return types.
  Baseline Profile needs `androidx.baselineprofile` 1.5.0-alpha (1.4.x does not work with AGP 9).
- **Size:** the stripped `libCisumBridge.so` is about 62 MB, mostly ICU data from
  FoundationInternationalization.
