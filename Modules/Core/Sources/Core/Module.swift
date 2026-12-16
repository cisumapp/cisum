import Aesthetics
import Albums
import Artists
import Authentication
import Caching
import Catalog
import Discover
import Home
import Library
import Models
import Networking
import Player
import Playlists
import Plugins
import Profile
import Search
import SwiftData
import SwiftUI
import Utilities
import YouTubeSDK

#if canImport(SpotifySDK)
import SpotifySDK
#endif

@MainActor
public final class cisumModule {
    // MARK: - Feature Modules

    let home: HomeModule
    let discover: DiscoverModule
    let library: LibraryModule
    let player: PlayerModule
    let search: SearchModule
    let profile: ProfileModule

    // MARK: - Dependencies

    public let navigationState: NavigationState
    private let appRouter: AppRouter
    public let container: ServicesContainer
    public let deepLinkCoordinator = DeepLinkCoordinator()
    /// Artist, album and playlist data from every source that needs no sign-in.
    public let catalog: Catalog
    /// Artist pages kept on the device, refreshed overnight.
    public let artistPageStore: ArtistPageStore
    /// Spotify Canvas and Apple Music motion artwork, downloaded and kept for later plays.
    public let motionArtworkStore = MotionArtworkStore(
        coverLookup: { query in await SpotifySessionCoordinator.shared.coverCandidates(query: query) },
        canvasLookup: { request in
            await SpotifySessionCoordinator.shared.canvasURL(
                trackID: request.spotifyTrackID, title: request.title, artist: request.artist
            )
        }
    )

    public var router: Router {
        appRouter
    }

    public var modelContainer: ModelContainer {
        container.appServices.modelContainer
    }

    public func handleScenePhaseChange(_ phase: ScenePhase) {
        player.handleScenePhaseChange(phase)

        if phase == .active {
            let imports = container.libraryServices.importDownloadManager
            Task { await imports.syncSpotifyLikedSongs() }
        }

        if phase != .active {
            container.coreServices.prefetchSettings.flushPendingWrites()
            container.playbackServices.playbackControlSettings.flushPendingWrites()
        }
    }

    public func handleIncomingURL(_ url: URL) {
        // Share links: cisum://<entity> (custom scheme) or https://cisum.studio/<entity> (Universal
        // Link). Falls through to the plugin-manifest path for `cisum://manifest?url=…` and any
        // non-deep-link URL (both parse to nil here).
        if let link = CisumLink.parse(url) {
            handleCisumDeepLink(link)
            return
        }

        Task {
            do {
                try await container.providerServices.pluginStore.install(from: url)
            } catch {
                PerfLog.debug("Failed to import provider manifest: \(error.localizedDescription)")
            }
        }
    }

    private func handleCisumDeepLink(_ link: CisumLink) {
        switch link {
        case let .song(song):
            playSharedSong(song)
        case let .playlist(playlist):
            deepLinkCoordinator.present(playlist)
        case .artist, .album:
            // Phase B: needs remote hydration.
            PerfLog.info("Received shared artist/album link (Phase B)")
        }
    }

    private func playSharedSong(_ song: SharedSong) {
        let commands = container.playbackServices.playbackCommands
        let presentation = container.appServices.playerPresentationController

        // Every provider is handled the same way now. A shared link carries a provider and an id,
        // which is exactly a PlayableRef — so there is no per-provider branch, and no rebuilding a
        // SpotifySearchTrack and a FederatedSearchItem just to construct a resolver closure.
        // A provider cisum has never seen still works, provided the user has a plugin for it.
        let ref = PlayableRef(
            songID: nil,
            sourceID: song.provider.rawValue,
            sourceTrackID: song.id,
            title: song.title,
            artist: song.artist,
            artworkURL: song.artworkURL,
            durationSeconds: song.durationSeconds
        )

        commands.load(ref, preserveQueue: false)
        presentation.expand()
    }

    /// Imports a shared playlist (from a `cisum://playlist` link) and returns its local id, or nil on
    /// failure. Embedded playlists import their carried tracklist; provider playlists re-import via the
    /// existing import services.
    public func importSharedPlaylist(_ shared: SharedPlaylist) async -> String? {
        let store = container.libraryServices.playlistLibraryStore
        do {
            switch shared {
            case let .shortened(id, _, _):
                guard let resolved = await resolveShortenedPlaylist(id: id) else { return nil }
                return await importSharedPlaylist(resolved)
            case let .embedded(name, _, _, tracks):
                return await store.importEmbeddedPlaylist(name: name, tracks: tracks)
            case let .imported(provider, sourceID, _):
                guard let link = providerShareURL(provider: provider, id: sourceID) else { return nil }
                let importProvider: ImportProvider
                switch provider {
                case .youtube, .youtubeMusic:
                    importProvider = .youtube
                case .spotify:
                    await container.userServices.spotifySessionCoordinator.restoreSessionIfNeeded()
                    importProvider = .spotify
                default:
                    return nil
                }
                // The same pipeline as the Library's importer: resolve the link with the provider's
                // import service, then import and wait for the local playlist to open.
                let manager = container.libraryServices.importDownloadManager
                guard let service = await manager.service(for: importProvider) else { return nil }
                let ref = try await service.resolve(link: link)
                return await manager.importAndWait(provider: importProvider, playlistRef: ref)
            }
        } catch {
            PerfLog.warning("Shared playlist import failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Resolves a shortened playlist link by fetching its payload from the shortener.
    private func resolveShortenedPlaylist(id: String) async -> SharedPlaylist? {
        guard let url = URL(string: "https://\(CisumLink.webHost)/api/share/\(id)") else { return nil }
        do {
            let payload = try await NetworkingClient.shared.get(url: url, responseType: SharedPlaylistPayload.self)
            return payload.toSharedPlaylist()
        } catch {
            PerfLog.warning("Failed to resolve shortened playlist \(id): \(error.localizedDescription)")
            return nil
        }
    }

    private func providerShareURL(provider: MediaProvider, id: String) -> String? {
        switch provider {
        case .spotify: "https://open.spotify.com/playlist/\(id)"
        case .youtube: "https://www.youtube.com/playlist?list=\(id)"
        case .youtubeMusic: "https://music.youtube.com/playlist?list=\(id)"
        default: nil
        }
    }

    // MARK: - Neutral Facades

    public var homeView: some View {
        home.view
    }

    public var discoverView: some View {
        discover.view
    }

    public var libraryView: some View {
        library.view
    }

    public var searchView: some View {
        search.view
    }

    public var settingsView: some View {
        profile.settingsView
    }

    /// The Mac's Settings window: a sidebar of pages beside the selected one. SettingsKit keeps its
    /// own navigation, so it needs no stack from here.
    public var settingsWindowView: some View {
        profile.settingsView(layout: .sidebar)
            .frame(minWidth: 720, idealWidth: 820, minHeight: 480, idealHeight: 600)
    }

    public var pluginsView: some View {
        PluginsView()
            .environment(container)
            .environment(container.playbackServices.streamingProviderSettings)
            .environment(PlayerThemeSettings.shared)
            .environment(container.providerServices.pluginStore)
    }

    public var profileView: some View {
        profile.profileView
    }

    public var loginView: some View {
        let authService = container.userServices.authService
        let supabaseService = container.userServices.supabaseService
        let analyticsService = container.userServices.analyticsService
        let view = LoginView { isSignup in
            guard let user = authService.user else { return }
            do {
                try await supabaseService.syncUserFromClerk(
                    clerkUserId: user.id,
                    email: user.emailAddresses.first?.emailAddress,
                    fullName: user.fullName,
                    username: user.username,
                    imageUrl: user.imageUrl
                )
            } catch {
                PerfLog.debug("Failed to sync: \(error.localizedDescription)")
            }
            analyticsService.identify(userId: user.id, properties: [
                "email": user.emailAddresses.first?.emailAddress ?? "",
                "name": user.fullName,
                "signup": isSignup,
            ])
            analyticsService.captureEvent(
                isSignup ? "user_signed_up" : "user_signed_in",
                properties: ["email": user.emailAddresses.first?.emailAddress ?? ""]
            )
        }
        return view.environment(authService).cisumTextStyles()
    }

    public var spotifyLoginView: some View {
        #if canImport(SpotifySDK)
        SpotifyLoginView(coordinator: container.userServices.spotifySessionCoordinator)
        #else
        EmptyView()
        #endif
    }

    /// Spotify's Blend stories for a playlist id; the SDK is read live because it is replaced on re-auth.
    var blendStoriesLoader: (@Sendable (String) async -> [BlendStory])? {
        #if canImport(SpotifySDK)
        let coordinator = container.userServices.spotifySessionCoordinator
        return { id in
            guard let sdk = await coordinator.sdk,
                  let cards = try? await sdk.spclient.blendStories(playlistID: id)
            else { return [] }
            return cards.enumerated().map {
                BlendStory(id: $0.offset, title: $0.element.title, subtitle: $0.element.subtitle, body: $0.element.body,
                           imageURL: $0.element.imageURL, backgroundColor: $0.element.backgroundColor, textColor: $0.element.textColor)
            }
        }
        #else
        return nil
        #endif
    }

    public var youtubeLoginView: some View {
        YouTubeLoginHost(router: appRouter)
    }

    public func playlistDetailView(for id: String) -> some View {
        PlaylistDetailWrapper(playlistID: id)
    }

    public func artistDetailView(for id: String) -> some View {
        ArtistDetailWrapper(artistID: id)
    }

    public func albumDetailView(for id: String) -> some View {
        AlbumDetailWrapper(albumID: id)
    }

    public var searchText: Binding<String> {
        search.searchText
    }

    public func performSearch() {
        search.performSearch()
    }

    public var playerAccentColor: Color {
        player.accentColor
    }

    public var currentVideoId: String? {
        player.currentVideoId
    }

    /// Commands for starting playback, for callers outside the SwiftUI environment.
    public var playbackCommands: any PlaybackCommands {
        container.playbackServices.playbackCommands
    }

    public func miniPlayer(isExpanded: Binding<Bool>, namespace: Namespace.ID) -> some View {
        player.miniPlayer(isExpanded: isExpanded, namespace: namespace)
    }

    public func expandablePlayer(show: Binding<Bool>, isExpanded: Binding<Bool>, collapsedFrame: CGRect) -> some View {
        player.expandablePlayer(show: show, isExpanded: isExpanded, collapsedFrame: collapsedFrame)
    }

    /// The full player for the iOS 26 zoom cover.
    public func zoomedPlayer() -> some View {
        player.zoomedPlayer()
    }

    /// The persistent macOS transport bar.
    public func playerBar() -> some View {
        player.playerBar()
    }

    /// The macOS lyrics and queue panel.
    public var showsSidePanel: Bool {
        player.showsSidePanel
    }

    public func nowPlayingPanel() -> some View {
        player.nowPlayingPanel()
    }

    public func discPlayer() -> some View {
        player.discPlayer()
    }

    /// The rotating record behind the macOS content.
    public func vinylBackdrop(leadingInset: CGFloat = 0) -> some View {
        player.vinylBackdrop(leadingInset: leadingInset)
    }

    /// The current track's artwork behind the macOS record band.
    public func artworkBackdrop() -> some View {
        player.artworkBackdrop()
    }

    #if os(iOS) || os(macOS)
    public var systemVolumeController: SystemVolumeController {
        SystemVolumeController.shared
    }
    #endif

    // MARK: - Root View

    /// Every root (each tab, each player presentation) gets the same app environment.
    ///
    /// The chain lives in one `ViewModifier` so each call site adds a single generic layer. Applied
    /// inline it was ~37 nested `ModifiedContent` levels per call site, ~11 call sites in
    /// `RootView`, and the Swift runtime had to build and conformance-check every one of those
    /// metadata towers on the first frame: ~430 ms of a ~500 ms Initial Frame Rendering in a
    /// Release build on an A15 iPhone (App Launch trace). With the modifier the tower is built once.
    public func applyEnvironment(to view: some View) -> some View {
        view.modifier(CisumEnvironment(module: self))
    }

    @ViewBuilder
    public var rootView: some View {
        // A failed store open is presented as an explicit failure, never as the normal shell. The
        // in-memory container exists only so the environment has something to hold; showing the
        // library backed by it is the exact "my library is empty" lie this branch prevents.
        if let failure = container.appServices.libraryOpenFailure {
            LibraryUnavailableView(failure: failure) { AppBootstrap.retryLibraryOpen() }
        } else {
            authenticatedRootView
        }
    }

    @ViewBuilder
    private var authenticatedRootView: some View {
        let authService = container.userServices.authService
        // Show home immediately (it has its own loading placeholders). Only fall back to login
        // once the initial session check confirms there's genuinely no session — this avoids the
        // login-screen flash for signed-in users without an intermediate splash.
        if authService.isAuthenticated || authService.isGuestMode || !authService.hasResolvedInitialSession {
            Aesthetics.RootView(playerOverlayState: .init()) {
                self.applyEnvironment(to: RootView(module: self))
            } overlayWrapper: { overlay in
                AnyView(self.applyEnvironment(to: overlay))
            }
            .overlay(alignment: .bottom) {
                ImportProgressToastView(
                    facade: container.libraryServices.importProgressFacade,
                    manager: container.libraryServices.importDownloadManager
                )
            }
        } else {
            loginView
        }
    }

    // MARK: - Init

    public init() {
        let navigationState = NavigationState()
        let appRouter = AppRouter()

        appRouter.onTabSwitch = { [weak navigationState] tab in
            navigationState?.selectedTab = tab
        }

        appRouter.onPush = { [weak navigationState] route in
            guard let state = navigationState else { return }
            var path = state.tabPaths[state.selectedTab] ?? NavigationPath()
            path.append(route)
            state.tabPaths[state.selectedTab] = path
        }

        appRouter.onPop = { [weak navigationState] in
            guard let state = navigationState else { return }
            var path = state.tabPaths[state.selectedTab] ?? NavigationPath()
            if !path.isEmpty {
                path.removeLast()
                state.tabPaths[state.selectedTab] = path
            }
        }

        appRouter.onPopToRoot = { [weak navigationState] in
            guard let state = navigationState else { return }
            state.tabPaths[state.selectedTab] = NavigationPath()
        }

        self.navigationState = navigationState
        self.appRouter = appRouter

        YouTubeSDKConfig.storage = KeychainYouTubeStorage()
        let youtube = YouTube.shared
        let container = AppBootstrap.makeDependenciesOrFallback(youtube: youtube, router: appRouter)
        self.container = container
        // Public catalogue data only, so the signed-out client is enough even after sign-in.
        self.catalog = Catalog(youtube: youtube.music)
        self.artistPageStore = ArtistPageStore(catalog: catalog, container: container.appServices.modelContainer)
        container.playbackServices.player.motionArtwork = motionArtworkStore.source

        // Initialize Features
        self.home = HomeModule(youtube: youtube, spotify: {
            #if canImport(SpotifySDK)
            SpotifySessionCoordinator.shared.sdk?.auth ?? .anonymous
            #else
            .anonymous
            #endif
        })
        self.discover = DiscoverModule()
        self.library = LibraryModule()

        self.player = PlayerModule(
            dependencies: PlayerDependencies(viewModel: container.playbackServices.player)
        )

        self.profile = ProfileModule(
            prefetchSettings: container.coreServices.prefetchSettings,
            networkMonitor: container.coreServices.networkMonitor,
            playbackControlSettings: container.playbackServices.playbackControlSettings,
            streamingProviderSettings: container.playbackServices.streamingProviderSettings
        )

        self.search = SearchModule(
            dependencies: SearchDependencies(
                youtube: container.providerServices.youtube,
                settings: container.coreServices.prefetchSettings,
                networkMonitor: container.coreServices.networkMonitor,
                historyStore: container.searchServices.historyStore,
                searchCacheHintStore: container.searchServices.searchCacheHintStore,
                streamingProviderSettings: container.playbackServices.streamingProviderSettings,
                centralMediaStore: container.libraryServices.centralMediaStore,
                metadataCache: container.libraryServices.metadataCache,
                searchCache: container.searchServices.searchCache,
                spotifySessionCoordinator: container.userServices.spotifySessionCoordinator,
                viewModel: container.searchServices.searchViewModel
            )
        )

        #if os(macOS)
        appRouter.onOpenWindow = { [weak self] route in self?.showLoginWindow(route) }
        #endif
    }
}

/// The app-wide environment, as one concrete modifier type. See `cisumModule.applyEnvironment(to:)`.
private struct CisumEnvironment: ViewModifier {
    let module: cisumModule

    func body(content: Content) -> some View {
        content
            .environment(\.importDownloadManager, module.container.libraryServices.importDownloadManager)
            .environment(\.importProgressFacade, module.container.libraryServices.importProgressFacade)
            .environment(module.container)
            .environment(module.container.coreServices)
            .environment(module.container.playbackServices)
            .environment(module.container.searchServices)
            .environment(module.container.libraryServices)
            .environment(\.playlistLibraryStore, module.container.libraryServices.playlistLibraryStore)
            .environment(\.savedLibrary, module.container.libraryServices.savedLibrary)
            .environment(\.centralMediaStore, module.container.libraryServices.centralMediaStore)
            .environment(\.catalog, module.catalog)
            .environment(\.artistPageStore, module.artistPageStore)
            .environment(\.motionArtwork, module.motionArtworkStore.source)
            .environment(module.container.userServices)
            .environment(module.container.providerServices)
            .environment(module.container.appServices)
            .environment(module.container.appServices.playerPresentationController)
            .environment(module.container.appServices.searchOverlayController)
            // The four state objects go in individually rather than as one player, so a view
            // takes only what it reads. That is the entire payoff of the frequency-based split in
            // PlayerState.swift — injecting a single object would put the 30 Hz fan-out straight
            // back.
            .environment(module.container.playbackServices.player)
            .environment(module.container.playbackServices.nowPlayingState)
            .environment(module.container.playbackServices.transportState)
            .environment(module.container.playbackServices.progressState)
            .environment(module.container.playbackServices.lyricsPresentation)
            .environment(\.playbackCommands, module.container.playbackServices.playbackCommands)
            .environment(\.preferredSourceIDs, module.container.providerServices.preferredSourceIDs)
            .environment(\.blendStories, module.blendStoriesLoader)
            .environment(\.searchViewModel, module.container.searchServices.searchViewModel)
            .environment(module.container.userServices.authService)
            .environment(module.container.userServices.spotifySessionCoordinator)
            .environment(module.container.userServices.supabaseService)
            .environment(module.container.userServices.analyticsService)
            .environment(module.container.playbackServices.streamingProviderSettings)
            .environment(module.container.providerServices.pluginStore)
            .environment(PlayerThemeSettings.shared)
            .modelContainer(module.modelContainer)
            // The iOS 17/18 player sits in its own window and inherits nothing from RootView, so
            // without this it saw the no-op default router and could not open an artist page.
            .usingRouter(module.router)
            .cisumTextStyles()
    }
}

/// Hosts the YouTube device-code page. Closes its own window on macOS, pops the stack on iOS.
private struct YouTubeLoginHost: View {
    let router: AppRouter
    @Environment(\.dismissLoginWindow) private var dismissLoginWindow

    var body: some View {
        YouTubeOAuthDeviceFlowView { _ in
            Task { @MainActor in
                _ = await YouTube.shared.ensureAccessToken()
                NotificationCenter.default.post(name: .youtubeSessionChanged, object: nil)
                close()
            }
        } onCancel: {
            Task { @MainActor in close() }
        }
    }

    @MainActor private func close() {
        if let dismissLoginWindow { dismissLoginWindow() } else { router.pop() }
    }
}
