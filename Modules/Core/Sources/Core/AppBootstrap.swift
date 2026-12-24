//
import ProviderSDK

//  AppBootstrap.swift
//  cisum
//
//  Created by Aarav Gupta on 28/03/26.
//

import Aesthetics
import Authentication
import Caching
import Catalog
import ClerkKit
import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Library
import LyricsKit
import Models
import Networking
import Player
import Playlists
import Plugins
import Profile
import Radio
import Rechords
import Search
import SwiftData
import Utilities
import YouTubeSDK

#if os(iOS)
import BackgroundTasks
#endif

private let lifecycleSP = CisumSignpost.lifecycle

@MainActor
enum AppBootstrap {
    #if os(macOS)
    static let didBecomeActive = NSApplication.didBecomeActiveNotification
    #else
    static let didBecomeActive = UIApplication.didBecomeActiveNotification
    #endif

    nonisolated static let spotifyRefreshTaskID = "studio.cisum.spotify.refresh"
    nonisolated static let catalogRefreshTaskID = "studio.cisum.catalog.refresh"

    /// Register the Spotify background-refresh task. Must be called during app launch (before
    /// launch completes). Best-effort: iOS schedules opportunistically — the real freshness
    /// guarantees are the on-demand + foreground/hourly headless refreshes.
    static func registerSpotifyBackgroundRefresh() {
        #if os(iOS)
        // BGTaskScheduler runs the launch handler on a PRIVATE BACKGROUND QUEUE. Route it to a
        // nonisolated function so the closure doesn't inherit this enum's @MainActor isolation
        // (which would trip Swift's executor assertion and SIGTRAP). Main-actor work hops inside.
        BGTaskScheduler.shared.register(forTaskWithIdentifier: spotifyRefreshTaskID, using: nil) { @Sendable task in
            handleSpotifyBackgroundRefresh(task)
        }
        scheduleSpotifyBackgroundRefresh()
        BGTaskScheduler.shared.register(forTaskWithIdentifier: catalogRefreshTaskID, using: nil) { @Sendable task in
            handleCatalogBackgroundRefresh(task)
        }
        scheduleCatalogBackgroundRefresh()
        #endif
    }

    #if os(iOS)
    /// Refreshes the saved pages of visited artists that have gone stale. Invoked by
    /// BGTaskScheduler on a background queue — MUST stay `nonisolated`.
    nonisolated static func handleCatalogBackgroundRefresh(_ task: BGTask) {
        nonisolated(unsafe) let task = task
        let work = Task { @MainActor in
            await ArtistPageStore.shared?.refreshStale()
        }
        task.expirationHandler = { work.cancel() }
        Task {
            _ = await work.value
            scheduleCatalogBackgroundRefresh()
            task.setTaskCompleted(success: !work.isCancelled)
        }
    }

    /// Asks for the next run from 3am: when the app is least likely to be in use. iOS still picks
    /// the moment (charging, on Wi-Fi), so this is the earliest, not the time.
    nonisolated static func scheduleCatalogBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: catalogRefreshTaskID)
        request.earliestBeginDate = Calendar.current.nextDate(
            after: .now, matching: DateComponents(hour: 3), matchingPolicy: .nextTime
        )
        try? BGTaskScheduler.shared.submit(request)
    }
    #endif

    #if os(iOS)
    /// Invoked by BGTaskScheduler on a background queue — MUST stay `nonisolated`.
    nonisolated static func handleSpotifyBackgroundRefresh(_ task: BGTask) {
        // ponytail: BGTask isn't Sendable, but its expirationHandler/setTaskCompleted are safe to
        // call from any queue per BGTaskScheduler's contract — rebind to cross the async boundary.
        nonisolated(unsafe) let task = task
        let work = Task { @MainActor in
            await SpotifySessionCoordinator.shared.refreshActiveSessions()
        }
        task.expirationHandler = { work.cancel() }
        Task {
            _ = await work.value
            scheduleSpotifyBackgroundRefresh()
            task.setTaskCompleted(success: true)
        }
    }
    #endif

    /// nonisolated: only touches the thread-safe BGTaskScheduler, so it's callable from any executor.
    nonisolated static func scheduleSpotifyBackgroundRefresh() {
        #if os(iOS)
        let request = BGAppRefreshTaskRequest(identifier: spotifyRefreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60) // ~30 min
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }

    static func makeDependenciesOrFallback(youtube: YouTube, router: Router) -> ServicesContainer {
        let spid = lifecycleSP.begin("app-bootstrap")
        PerfLog.info("Bootstrap started")
        registerSpotifyBackgroundRefresh()
        // FORCE IN-MEMORY-FAILURE PLACEHOLDER FOR DIAGNOSTICS
        // return makeInMemoryDependencies(youtube: youtube, router: router, failure: LibraryOpenFailure(error: NSError(domain: "ManualBypass", code: 0)))

        do {
            let container = try makeDependencies(youtube: youtube, router: router)
            lifecycleSP.end("app-bootstrap", state: spid, "path=persistent")
            PerfLog.info("Bootstrap complete (persistent store)")
            return container
        } catch {
            // The persistent library could not be opened. Previously this silently continued with
            // an in-memory store, which presented to the user as an empty library and hid the real
            // fault. The in-memory store is still built — the environment needs *a* container — but
            // it is marked as a failure placeholder, is never presented as the user's library, and
            // starts no background writers.
            PerfLog.error("Bootstrap persistent store error: \(error.localizedDescription)")
            lifecycleSP.event("bootstrap-fallback", "error=\(error.localizedDescription)")
            let container = makeInMemoryDependencies(
                youtube: youtube,
                router: router,
                failure: LibraryOpenFailure(error: error)
            )
            lifecycleSP.end("app-bootstrap", state: spid, "path=in-memory-failure")
            PerfLog.warning("Bootstrap complete (IN-MEMORY FAILURE PLACEHOLDER — library not opened)")
            return container
        }
    }

    /// Re-attempts opening the persistent store without touching its contents.
    ///
    /// Used by the failure screen's "Try Again". Opening is non-destructive: it reads the store and
    /// performs only the same lightweight migration a normal launch would. On success the app must
    /// still be relaunched to use it — the dependency graph is built once at launch, and
    /// `NowPlayingCenter` has no teardown for its remote-command targets, so rebuilding the graph
    /// in place would double-register them. Relaunch is the safe affordance; silently swapping in a
    /// second graph is not.
    static func retryLibraryOpen() -> LibraryRetryOutcome {
        do {
            _ = try makePersistentModelContainer()
            PerfLog.info("Bootstrap retry: persistent store opened on retry")
            return .reopened
        } catch {
            PerfLog.error("Bootstrap retry: persistent store still unavailable: \(error.localizedDescription)")
            return .stillUnavailable(LibraryOpenFailure(error: error))
        }
    }

    static func makeDependencies(youtube: YouTube, router: Router) throws -> ServicesContainer {
        let spid = lifecycleSP.begin("make-persistent-container")
        let modelContainer = try makePersistentModelContainer()
        lifecycleSP.end("make-persistent-container", state: spid)
        return buildDependencies(youtube: youtube, router: router, modelContainer: modelContainer)
    }

    private static func buildDependencies(
        youtube: YouTube,
        router: Router,
        modelContainer: ModelContainer,
        libraryOpenFailure: LibraryOpenFailure? = nil,
        startBackgroundWork: Bool = true
    ) -> ServicesContainer {
        let spid = lifecycleSP.begin("build-services")
        defer { lifecycleSP.end("build-services", state: spid) }

        // Initialize Clerk with publishable key
        Clerk.configure(publishableKey: "pk_live_Y2xlcmsuY2lzdW0uc3R1ZGlvJA")

        let prefetchSettings = PrefetchSettings.shared
        let networkMonitor = NetworkPathMonitor.shared
        let playbackControlSettings = PlaybackControlSettings.shared
        let streamingProviderSettings = StreamingProviderSettings.shared
        let modelContext = ModelContext(modelContainer)
        let historyStore = SearchHistoryStore(modelContainer: modelContainer)
        let mediaCacheStore = MediaCacheStore(modelContainer: modelContainer)
        let searchCacheHintStore = SearchCacheHintStore(modelContainer: modelContainer)
        let playlistLibraryStore = PlaylistLibraryStore(modelContainer: modelContainer)
        let savedLibrary = SavedLibraryService(store: playlistLibraryStore)
        // One-time: clear the empty playlists search used to save into the Library.
        let cleanupKey = "library.removedSearchPlaylists"
        if !UserDefaults.standard.bool(forKey: cleanupKey) {
            Task {
                let removed = await playlistLibraryStore.removeEmptyProviderPlaylists()
                UserDefaults.standard.set(true, forKey: cleanupKey)
                PerfLog.info("Library: removed \(removed) empty playlists saved by search")
            }
        }
        let playlistImportJobStore = PlaylistImportJobStore(modelContainer: modelContainer)
        let centralMediaStore = CentralMediaStore(modelContainer: modelContainer)
        let metadataCache = VideoMetadataCache.shared
        // Sources are built from the user's enabled plugins. Native adapters for YouTube and
        // Spotify conform to the same MusicSource protocol and join this registry once written;
        // nothing downstream will need to change when they do.
        let pluginStore = PluginStore()

        // Seeded synchronously with the native sources. Plugin loading below is async, and
        // buildDependencies returns before it finishes — a tap in that window used to find an
        // empty registry and fail with no log at all.
        // Per-session YouTube state (visitorData, signature timestamp) loads now, in the background,
        // instead of in front of the first tap (~1.4 s measured).
        Task { await YouTubeStreamResolver.shared.warmUp() }

        let sourceRegistry = SourceRegistry(sources: [
            YouTubeMusicSource(youtube: youtube),
            YouTubeVideoSource(youtube: youtube),
        ])
        sourceRegistry.preferredSourceID = "youtube_music"
        PerfLog.info("AppBootstrap: SourceRegistry seeded with YouTube sources, preferredSourceID='youtube_music'")

        // Rebuild sources whenever a plugin is enabled/disabled/installed/removed.
        pluginStore.onPluginsChanged = { @MainActor [sourceRegistry] in
            PerfLog.info("AppBootstrap: onPluginsChanged — rebuilding SourceRegistry")
            var sources: [any MusicSource] = [
                YouTubeMusicSource(youtube: youtube),
                YouTubeVideoSource(youtube: youtube),
            ]
            await sources.append(contentsOf: SourceBuilder.buildSources(from: pluginStore))
            sourceRegistry.replace(with: sources)

            if let firstPlugin = sources.first(where: { $0.id != "youtube_music" && $0.id != "youtube" }) {
                sourceRegistry.preferredSourceID = firstPlugin.id
                PerfLog.info("AppBootstrap: after rebuild, preferredSourceID='\(firstPlugin.id)'")
            } else {
                sourceRegistry.preferredSourceID = "youtube_music"
                PerfLog.info("AppBootstrap: after rebuild, no plugins — preferredSourceID='youtube_music'")
            }
        }

        let searchCache = SearchResultsCache.shared
        let authService = AuthService()
        let supabaseService = SupabaseService()
        let analyticsService = AnalyticsService()
        let listeningHistoryStore = ListeningHistoryStore(modelContainer: modelContainer)
        let spotifySessionCoordinator = SpotifySessionCoordinator.shared
        let spotifyCacheStore = SpotifyCacheStore(modelContainer: modelContainer)
        spotifySessionCoordinator.setCacheDelegate(spotifyCacheStore)
        // Touching `ImageColorExtractor.shared` here forces the palette cache to exist
        // before the first album view asks for one.
        let artworkColorExtractor = ImageColorExtractor.shared
        ArtworkPipeline.configure()
        let playerPresentationController = PlayerPresentationController()
        let searchOverlayController = SearchOverlayController()
        let coreServices = CoreServices(
            prefetchSettings: prefetchSettings,
            networkMonitor: networkMonitor
        )
        let providerServices = ProviderServices(
            youtube: youtube,
            streamingProviderSettings: streamingProviderSettings,
            sourceRegistry: sourceRegistry,
            pluginStore: pluginStore
        )

        Task { @MainActor in
            // On the failure path the store is an in-memory placeholder; starting background
            // writers against it would be pointless work, so they are skipped entirely.
            guard startBackgroundWork else { return }
            PerfLog.info("AppBootstrap: loading plugins into SourceRegistry")
            await pluginStore.load()

            // Native SDKs and downloaded plugins go into the same registry and are
            // indistinguishable from there on. YouTube first because it is the default playback
            // backend; the user's plugin ordering takes over once they install something.
            var sources: [any MusicSource] = [
                YouTubeMusicSource(youtube: youtube),
                YouTubeVideoSource(youtube: youtube),
            ]
            PerfLog.info("AppBootstrap: building sources from plugin store — enabled plugins: \(pluginStore.enabled().map(\.id))")
            await sources.append(contentsOf: SourceBuilder.buildSources(from: pluginStore))

            sourceRegistry.replace(with: sources)

            // Prefer the first enabled plugin (ISRC-based provider) over YouTube.
            // Plugins provide better audio quality and standardized metadata; YouTube
            // remains the fast fallback when no plugin matches.
            if let firstPlugin = sources.first(where: { $0.id != "youtube_music" && $0.id != "youtube" }) {
                sourceRegistry.preferredSourceID = firstPlugin.id
                PerfLog.info("AppBootstrap: preferredSourceID set to plugin '\(firstPlugin.id)'")
            } else {
                sourceRegistry.preferredSourceID = "youtube_music"
                PerfLog.info("AppBootstrap: no plugins found, preferredSourceID remains 'youtube_music'")
            }
        }

        Task { @MainActor in
            guard startBackgroundWork else { return }
            await mediaCacheStore.performMaintenance()
            await searchCacheHintStore.performMaintenance()
            await spotifySessionCoordinator.restoreSessionIfNeeded()
//            await youtube.restoreSession()
        }

        // One construction, both platforms. The previous version built this twice — 45 near
        // identical lines per platform, differing only in an artwork-colour argument — and passed
        // in eleven collaborators plus seven closures, because the view model implemented queueing,
        // searching, scoring, resolution, artwork, and scrobbling itself. It now coordinates
        // components that own those jobs, so it needs the source registry and nothing else.
        let player = PlayerViewModel(sources: sourceRegistry)

        // Persistence is injected rather than reached for, because Player does not import
        // SwiftData. These three closures are what make "match once, then never search again"
        // actually stick across launches.
        let songSourceStore = SongSourceStore(modelContainer: modelContainer)
        // One-time repair: YouTube bindings matched before official-audio matching may point at a
        // music-video edit or a fan upload. Bump the version to force another reset after a future
        // matcher change.
        let matcherVersion = 1
        let matcherVersionKey = "cisum.songSourceStore.matcherVersion"
        if UserDefaults.standard.integer(forKey: matcherVersionKey) < matcherVersion {
            songSourceStore.resetSearchMatchedYouTubeBindings()
            UserDefaults.standard.set(matcherVersion, forKey: matcherVersionKey)
        }
        player.configurePersistence(
            // Every provider that already has a representation of this track, not just the one the
            // ref came from. That is what lets a better stream on another service compete for the
            // same recording — and it costs no search, because a representation *is* the stored id.
            bindings: { songSourceStore.knownRepresentations(for: $0) },
            persist: { songSourceStore.persist($0, track: $1, stream: $2) },
            invalidate: { songSourceStore.invalidate($0) }
        )

        // Trust is cisum's own judgement, so it is supplied here rather than asked for. `displayName`
        // is used as the "is it registered" test because it answers the question without the warning
        // `source(for:)` logs for an id nobody serves.
        // A ref's YouTube video id: its own for a YouTube ref, otherwise the binding playback already
        // resolved and persisted for it.
        let youtubeVideoID: @MainActor (PlayableRef) -> String? = { ref in
            ref.sourceID.hasPrefix("youtube")
                ? ref.sourceTrackID
                : songSourceStore.knownRepresentations(for: ref).first { $0.sourceID.hasPrefix("youtube") }?.sourceTrackID
        }

        // Player displays lyrics; where they come from is the app's call. Every LyricsKit source is
        // asked at once and the richest answer wins (syllable-timed Apple Music TTML first); YouTube
        // Music's plain text is the last resort.
        let lyricsSources = LyricsSources()
        player.fetchLyrics = { ref in
            let query = LyricsQuery(
                title: ref.title,
                artist: ref.artist,
                album: ref.album,
                durationInSeconds: Int(ref.durationSeconds ?? 0),
                isrc: ref.isrc
            )
            if let result = await lyricsSources.best(for: query) {
                let syllables: ([LyricWord]?) -> [LyricSyllable]? = { words in
                    words?.map { LyricSyllable(text: $0.text, timestamp: $0.start, endTime: $0.end, isPartOfWord: $0.isPartOfWord) }
                }
                let synced = result.lines.map { line in
                    TimedLyricLine(
                        timestamp: line.timestamp,
                        text: line.text,
                        syllables: syllables(line.words),
                        backgroundSyllables: syllables(line.background),
                        translation: line.translation,
                        romanization: line.romanization
                    )
                }
                return LyricsContent(synced: synced, plain: result.plain, attribution: String(localized: "Lyrics from \(result.source)"))
            }
            guard let videoID = youtubeVideoID(ref),
                  let plain = try? await youtube.music.getLyrics(videoId: videoID)
            else { return nil }
            return LyricsContent(synced: [], plain: plain, attribution: String(localized: "Lyrics from YouTube Music"))
        }

        // The endless queue: a station mixed from YouTube Music radio and Spotify's taste-aware
        // recommendations (see `StationMixer`), seeded by the seed's YouTube video id.
        let stationMixer = StationMixer(
            youtube: youtube,
            spotify: {
                #if canImport(SpotifySDK)
                if let sdk = SpotifySessionCoordinator.shared.sdk {
                    return SpotifyStationClients(search: sdk.search, recommendations: sdk.recommendations, account: sdk.account, rest: sdk.restClient)
                }
                #endif
                return .anonymous
            },
            youtubeVideoID: youtubeVideoID,
            localHistory: { await listeningHistoryStore.recentPlays() }
        )

        // Opt-in: backfill YouTube Music's own history (Rechords › Imported). No-op unless enabled and signed in.
        Task(priority: .utility) { await YouTubeHistoryImport.run(youtube: youtube, store: listeningHistoryStore) }
        #if canImport(SpotifySDK)
        Task(priority: .utility) { await SpotifyHistoryImport.run(store: listeningHistoryStore) }
        Task(priority: .utility) { await SpotifyWrappedImport.run() }
        HistoryBackfill.loadWrapped = { await SpotifyWrappedImport.run() }
        #endif

        // Every finished play is kept, so cisum's own listening feeds the station too. Under a
        // second is a failed start, not a play.
        player.onPlayFinished = { ref, startedAt, listened in
            guard listened >= 1 else { return }
            Task { await listeningHistoryStore.recordPlay(ref, startedAt: startedAt, listenedSeconds: listened) }
        }
        player.fetchRadio = { seed, continuation in
            await stationMixer.nextPage(seed: seed, continuation: continuation)
        }

        let searchViewModel = SearchViewModel(
            youtube: youtube,
            settings: prefetchSettings,
            networkMonitor: networkMonitor,
            historyStore: historyStore,
            searchCacheHintStore: searchCacheHintStore,
            streamingProviderSettings: streamingProviderSettings,
            centralMediaStore: centralMediaStore,
            metadataCache: metadataCache,
            searchCache: searchCache
        )

        let playbackServices = PlaybackServices(
            playbackControlSettings: playbackControlSettings,
            listeningHistoryStore: listeningHistoryStore,
            streamingProviderSettings: streamingProviderSettings,
            player: player
        )

        let searchServices = SearchServices(
            historyStore: historyStore,
            searchCacheHintStore: searchCacheHintStore,
            searchCache: searchCache,
            suggestionRanker: SuggestionRanker.self,
            networkMonitor: networkMonitor,
            prefetchSettings: prefetchSettings,
            searchViewModel: searchViewModel
        )

        let importProgressFacade = ImportProgressFacade()
        let importServices = ImportServicesFactory.make(
            youtube: youtube,
            spotifyCoordinator: spotifySessionCoordinator
        )
        let importDownloadManager = ImportDownloadManager(
            jobStore: playlistImportJobStore,
            centralMediaStore: centralMediaStore,
            playlistLibraryStore: playlistLibraryStore,
            services: importServices,
            progress: importProgressFacade
        )
        StreamingProviderSettings.shared.onSyncLikedSongsEnabled = {
            Task { await importDownloadManager.syncSpotifyLikedSongs() }
        }
        Task {
            guard startBackgroundWork else { return }
            await importDownloadManager.resumePendingJobs()
            await importDownloadManager.syncSpotifyLikedSongs()
            await importDownloadManager.syncAutoUpdatingPlaylists()
            // A music app stays alive in the background for days, so launch alone would rarely refresh
            // Daylist and the Daily Mixes. Coming back to the foreground re-checks (both are interval-gated).
            for await _ in NotificationCenter.default.notifications(named: Self.didBecomeActive) {
                await importDownloadManager.syncSpotifyLikedSongs()
                await importDownloadManager.syncAutoUpdatingPlaylists()
            }
        }

        let libraryServices = LibraryServices(
            playlistLibraryStore: playlistLibraryStore,
            savedLibrary: savedLibrary,
            playlistImportJobStore: playlistImportJobStore,
            centralMediaStore: centralMediaStore,
            mediaCacheStore: mediaCacheStore,
            metadataCache: metadataCache,
            importDownloadManager: importDownloadManager,
            importProgressFacade: importProgressFacade
        )

        let userServices = UserServices(
            spotifySessionCoordinator: spotifySessionCoordinator,
            authService: authService,
            supabaseService: supabaseService,
            analyticsService: analyticsService
        )

        let appServices = AppServices(
            router: router,
            modelContainer: modelContainer,
            playerPresentationController: playerPresentationController,
            searchOverlayController: searchOverlayController,
            libraryOpenFailure: libraryOpenFailure
        )

        return ServicesContainer(
            coreServices: coreServices,
            playbackServices: playbackServices,
            searchServices: searchServices,
            libraryServices: libraryServices,
            userServices: userServices,
            providerServices: providerServices,
            appServices: appServices
        )
    }

    /// Builds the app with an in-memory placeholder store after the persistent store failed.
    ///
    /// No background writers are started, so nothing durable is ever routed into the placeholder;
    /// the failure is carried through to `AppServices.libraryOpenFailure` so the UI can present it
    /// instead of a misleading empty library.
    private static func makeInMemoryDependencies(
        youtube: YouTube,
        router: Router,
        failure: LibraryOpenFailure
    ) -> ServicesContainer {
        let modelContainer: ModelContainer
        do {
            modelContainer = try makeModelContainer(configuration: ModelConfiguration(isStoredInMemoryOnly: true))
        } catch {
            preconditionFailure(
                "Bootstrap failed for persistent and in-memory stores. " +
                    "persistent=\(failure.technicalDescription) memory=\(error.localizedDescription)"
            )
        }

        return buildDependencies(
            youtube: youtube,
            router: router,
            modelContainer: modelContainer,
            libraryOpenFailure: failure,
            startBackgroundWork: false
        )
    }

    private static func makePersistentModelContainer() throws -> ModelContainer {
        // Ensure Application Support directory exists
        let fileManager = FileManager.default
        if let appSupportURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            try? fileManager.createDirectory(at: appSupportURL, withIntermediateDirectories: true)
        }

        return try ModelContainer(
            for: Schema(CisumSchemaV1.models),
            migrationPlan: CisumMigrationPlan.self,
            configurations: [ModelConfiguration(isStoredInMemoryOnly: false)]
        )
    }

    private static func makeModelContainer(configuration: ModelConfiguration? = nil) throws -> ModelContainer {
        let schema = Schema(CisumSchemaV1.models)

        if let configuration {
            return try ModelContainer(for: schema, configurations: configuration)
        }

        return try ModelContainer(for: schema)
    }
}
