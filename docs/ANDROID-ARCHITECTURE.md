# cisum Android: Swift core, native Kotlin UI

Goal: every piece of business logic the iOS app runs comes from the iOS Swift modules, built for
Android with swan and called over swift-java JNI. Kotlin owns only what has to be platform code:
Compose UI, Media3 playback, the MediaSession, Android storage paths and system APIs. The UI is a
1:1 port of the iOS views: same layout numbers, colours, springs and timing. ("Byte for byte"
means same values and behaviour; Kotlin and Swift can't produce identical bytes.)

Status as of 2026-12-14: this document is the plan. Nothing below is built yet unless marked.

## Where things stand

| Layer | Today | Target |
|---|---|---|
| SDKs (YouTubeSDK, iTunesKit, LyricsKit, SpotifySDK) | Bridged: `StreamingKit/AndroidBridge`, 18 JSON calls | Same, extended |
| App business logic (`Modules/`) | **Not bridged.** Re-written in Kotlin or missing | Built for Android from the same Swift files |
| Persistence | Kotlin DataStore / JSON files | Swift-owned (decision 1) |
| Audio engine | Media3 ExoPlayer (Kotlin) | Media3 stays; Swift plans transitions, Kotlin executes |
| UI | Compose, partial port, see `PARITY.md` | Compose, 1:1 port |

### Kotlin code that duplicates Swift and should be deleted once bridged

| Kotlin | Swift that replaces it |
|---|---|
| `data/remote/youtube/*` + `app/libs/YouTubeSDK-release.aar` (a second YouTube client, OAuth) | YouTubeSDK via the bridge |
| `data/lyrics/Lyrics.kt` (LRC parsing, word timing estimate) | LyricsKit + `Models/LyricModels.swift` |
| `data/repository/ListeningHistory.kt`, search history in `AppSettings` | `Models/HistoryBackfill`, `Search/SearchHistoryStore` |
| `data/repository/InMemoryMusicRepository.kt`, `CatalogRepository.kt`, `YouTubeTrackMapper.kt` | `Catalog`, `Models/MediaRefs`, `PlayableRef+YouTube` |
| `playback/PlaybackCoordinator.kt` queue logic, `PlaybackController.kt` queue/shuffle | `PlaybackCore/Queue/PlaybackQueue`, `SmartOrder` |
| `service/stream/StreamUrlResolver.kt` choosing streams | `PlaybackCore/Resolution/*` (resolver, ranking, fallback ladder, format compatibility) |
| `ui/screens/album/AlbumScreen.kt` album matching (`albumKey`) | `Catalog.albumTracks` + `Utilities/MusicMetadataNormalizer` |
| ~~`ui/screens/home` chart mapping~~ (done: phase 2) | `Home/HomeCore/HomeViewModel` |
| `ui/screens/search/SearchViewModel.kt` ranking, dedup | `Search/SuggestionRanker`, `SearchResultsCache` |

## What in `Modules/` can run on Android

Scan of `import`s (scratch result, 2026-12-14). "Pure" = Foundation/Observation only.

- **Pure already (≈9k lines), compile as they are once their module builds:** PlaybackResolver,
  CandidateCollection, PlaybackCandidate, CandidateRankingPolicy, FallbackLadder, StreamSelector,
  PlaybackFormatCompatibility, SourceTrustPolicy, PlaybackQueue, SmartOrder, TransitionPlanner,
  TransitionSpec, MixRecipe, MixEditor, Crossfade, SongMatcher, VariantDetector, TextNormalizer,
  FragmentedMP4, HomeViewModel, SuggestionRanker, SearchResultsCache, MotionArtworkStore,
  MusicMetadataNormalizer, CisumLink, the import services (YouTube, Spotify, download manager,
  reconciler, canonical identity), FederatedSearchModels, PlayableRef, LibraryIndex.
- **Apple-only, logic worth splitting out:** `Search/SearchViewModel` (1,609 lines, imports SwiftUI
  but is mostly logic), `Catalog/Catalog.swift` (SwiftUI import only), `Library/CentralMediaStore`
  (SwiftData), `Models/Playback/PlayerState` (SwiftUI), `Utilities/PerformanceLogger` (OSLog).
- **Apple-only, needs a native Android counterpart:** `PlaybackEngine` (AVFoundation), `Equalizer`
  (AVAudioUnitEQ), `AudioSession`, `AudioCache` (AVFoundation + CryptoKit), `ItemMix`
  (MediaToolbox taps), `TempoAnalyzer`/`LogMelSpectrogram` (Accelerate: pure-Swift FFT exists,
  `RealFFT`), `BeatThis` (Core ML: needs ONNX or TFLite on Android), MusicKit import, AVKit video.
- **The blocker: SwiftData.** 17 `@Model` types in `Shared/Models` (Song, SongSource, Artist,
  Playlist, PlaylistItem, import entries...). SwiftData doesn't exist on Android, and any file that
  touches these types won't compile there. See decision 1.

Other Android gotchas (from `StreamingKit/AndroidBridge/ANDROID.md`): nothing drains the Swift
main actor on Android, so `@MainActor` view models can't be called from JNI as they are; no
JavaScriptCore; no `Bundle.module` resources in an APK.

## Decisions (Aarav, 2026-12-14: A, move into cisum, Looper executor)

1. **Persistence for the 17 `@Model` types on Android.**
   - **A (recommended): Swift owns storage everywhere.** Split each model into a `Sendable` value
     type (the logic uses it) and the `@Model` class (Apple storage only). A `LibraryStore`
     protocol has two implementations: SwiftData on Apple, SQLite on Android (GRDB, or a thin
     wrapper over a bundled SQLite C target; a spike decides which builds with swan). Kotlin never
     sees a table.
   - B: Kotlin owns storage (Room), Swift logic takes values in and out. Less iOS refactoring, but
     schema and migrations live twice.
2. **Where the Android Swift package lives.** Recommended: move `AndroidBridge` out of the
   StreamingKit submodule into the cisum repo (`Modules/AndroidBridge`), so it can depend on
   `Modules/*` and StreamingKit by path. StreamingKit stays a standalone SDK repo.
3. **Main actor.** Recommended: a Looper-backed Swift executor on Android (post jobs to the main
   `Looper` through JNI), so `@MainActor` view models like `HomeViewModel` run unchanged. The
   alternative is making those types `nonisolated` on Android, which touches more iOS code.

## Phases

Each phase ends with `./gradlew :app:assembleDebug`, emulator screenshots, and PARITY.md rows.

1. **Spike (1 PR in each repo):** `AndroidBridge` moved into cisum; `PlaybackCore`'s pure files
   in a `PlaybackCoreLogic` target (`#if canImport(AVFoundation)` around the engine). Bridge
   `queue.*` calls onto `PlaybackQueue`. Kotlin's queue/shuffle code deleted. Proves the build
   path and the binary-size cost on a real `.so`.
2. **Main-actor executor + Home:** Looper executor; `HomeViewModel` bridged; Kotlin Home becomes
   rendering only. Fixes the charts bug at the source.
3. **Models split + storage (decision 1):** value types, `LibraryStore`, Android SQLite. Then
   search history, listening history, saved library, playlists come from Swift. In slices:
   - **3a (done):** `SQLiteStore` package (bundled SQLite via `swift-toolchain-sqlite`; the NDK
     exposes none to apps). Protocols `SearchHistoryStoring` / `ListeningHistoryStoring` and their
     shared rules in `Models`; iOS's SwiftData actors conform, Android's SQLite actors conform.
     `ListenTally` (seconds heard, from PlayerViewModel) moved to PlaybackCore for both.
   - **3b (done):** playlists. On iOS the Library's songs, albums and artists are not the
     `Song` / `Artist` / `Album` models but `LibraryIndex`, worked out from every playlist's rows
     (Saved is the playlist `cisum.saved`). So 3b is `PlaylistStoring` + `PlaylistItemSnapshot` /
     `PlaylistSnapshot` in Models, `PlaylistTrack` (what `LibraryIndex` reads, conformed to by both
     the SwiftData row and the snapshot), `SQLitePlaylistStore`, and `library.*`.
   - **3c:** the canonical catalog: `Song` / `SongSource` / `Artist` (followed artists) / `Album`
     (`CentralMediaStore`, `SongSourceStore`), import jobs, `SongMatcher`, `PlaybackResolver`.
     **Done:** `SongMatcher` builds on Android and `match.youtube` keeps its answers in
     `SQLiteSongBindingStore` (the part of `SongSource` Android needs). Left for import: the
     canonical `Song`/`Artist`/`Album` graph and followed artists, which nothing on Android
     reads until libraries are imported.
     Caches (`MediaCacheEntry`, `SearchCacheHintEntry`, `SpotifyCacheEntry`) and `QueueStateEntry`
     when their callers move.
4. **Search, Catalog, Albums, Artists, Playlists, Library** view models bridged; Kotlin
   duplicates deleted (table above).
   - **Done:** Catalog (artist, album, remote playlist pages) and Search. Search's view model
     stays on iOS (its caches, prefetch and canonical-store writes are Apple-side); its logic
     moved into the portable `SearchCore` package (`SearchItems`, `SearchRanking`,
     `SearchSelection`, `FederatedSearch`), which both platforms call.
5. **Resolution + transitions:** `PlaybackResolver` picks streams; `TransitionPlanner`/`MixRecipe`
   produce a plan that a Media3 implementation executes (crossfade, filter automation). Beat
   analysis: pure-Swift FFT path first, Core ML model via ONNX later.
6. **UI parity pass per screen (Aarav, 2026-12-14: after the backend is ported):** a line-by-line
   port from SwiftUI to Jetpack Compose. Every view, and every animation in it, is identical on
   Android: same layout values, same springs and curves (response/damping converted, not
   approximated), same timing and choreography. iOS sim and Android emulator side by side with
   the same data, frame captures of each animation compared. Material 3 components stay as the
   base (no liquid glass), dressed to look and move like iOS's.

## Bridge shape

The current bridge is string-in, JSON-out (`SwiftBridge.call(method, args)`), written by hand.
That stays for request/response calls. View-model state that changes over time (Home sections,
queue, search results) needs a push channel: Swift calls a Kotlin `onState(json)` when an
`@Observable` property changes, and Kotlin exposes it as a `StateFlow`. Moving to swift-java
`jextract --mode jni` generated bindings is worth it once the surface passes ~50 calls; until
then JSON keeps the Kotlin side thin and the .so small.
