import Authentication
import Caching
import Library
import Models
import Networking
import Observation
import Player
import SearchCore
import iTunesKit
import SwiftUI
import Utilities
import YouTubeSDK
#if canImport(SpotifySDK)
import SpotifySDK
#endif

@Observable
@MainActor
public class SearchViewModel: SearchViewModelInterface {

    private let youtube: YouTube
    private let settings: PrefetchSettings
    private let networkMonitor: NetworkPathMonitor
    private let historyStore: SearchHistoryStore
    private let searchCacheHintStore: SearchCacheHintStore
    private let streamingProviderSettings: StreamingProviderSettings
    private let centralMediaStore: CentralMediaStore?
    private let metadataCache: any VideoMetadataCaching
    private let searchCache: any SearchResultsCaching

    public init(
        youtube: YouTube,
        settings: PrefetchSettings,
        networkMonitor: NetworkPathMonitor,
        historyStore: SearchHistoryStore,
        searchCacheHintStore: SearchCacheHintStore,
        streamingProviderSettings: StreamingProviderSettings,
        centralMediaStore: CentralMediaStore? = nil,
        metadataCache: any VideoMetadataCaching,
        searchCache: any SearchResultsCaching) {
        self.youtube = youtube
        self.settings = settings
        self.networkMonitor = networkMonitor
        self.historyStore = historyStore
        self.searchCacheHintStore = searchCacheHintStore
        self.streamingProviderSettings = streamingProviderSettings
        self.centralMediaStore = centralMediaStore
        self.metadataCache = metadataCache
        self.searchCache = searchCache
    }

    /// Inputs
    public var searchText: String = "" {
        didSet { performDebouncedSearch() }
    }

    public var searchScope: Models.SearchScope = .video {
        didSet { performDebouncedSearch() }
    }

    // Outputs
    public var musicResults: [YouTubeMusicSong] = []
    public var videoResults: [YouTubeSearchResult] = []
    public var federatedSections: [FederatedSearchSection] = FederatedSearchSection.defaultSections
    public var unifiedTopResults: [FederatedSearchItem] = []
    public var youMightLikeResults: [FederatedSearchItem] = []
    public var suggestions: [String] = []
    public var recentSearches: [String] = []
    public var state: SearchState = .idle

    // Spotify visible sections
    public var spotifyTrackResults: [FederatedSearchItem] = []
    public var spotifyArtistResults: [FederatedSearchItem] = []
    public var spotifyPlaylistResults: [FederatedSearchItem] = []
    /// YouTube Music's artists and playlists, so those sections fill without a Spotify sign-in.
    public var youtubeArtistResults: [FederatedSearchItem] = []
    public var youtubePlaylistResults: [FederatedSearchItem] = []

    /// A pasted link named a playlist: ask about adding it.
    @ObservationIgnored public var onSharedPlaylist: ((SharedPlaylist) -> Void)?

    // Internal
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    @ObservationIgnored private var suggestionTask: Task<Void, Never>?
    @ObservationIgnored private var lastCompletedQuery: String?
    @ObservationIgnored private var suggestionCache: [String: [String]] = [:]
    @ObservationIgnored private var lastSuggestionPrefetched: String?
    @ObservationIgnored private var lastHintPrefetchedKey: String?
    @ObservationIgnored private var videoContinuationToken: String?
    @ObservationIgnored private var isLoadingMoreVideos = false
    @ObservationIgnored private var videoContinuationBadResponseCount = 0
    @ObservationIgnored private var lastPaginationTriggerAt: Date?
    @ObservationIgnored private var lastPaginationTriggerToken: String?
    @ObservationIgnored private var inlinePrefetchedVideoIDs: Set<String> = []
    @ObservationIgnored private var inlinePrefetchPendingIDs: Set<String> = []
    @ObservationIgnored private var inlinePrefetchDrainTask: Task<Void, Never>?
    @ObservationIgnored private let inlinePrefetchCoalesceWindow: Duration = .milliseconds(80)
    /// How many items from the end to start prefetching the next page.
    /// Increasing this reduces UI jumps at the cost of earlier network calls.
    @ObservationIgnored private let videoPrefetchThreshold = 10
    @ObservationIgnored private let paginationTriggerCooldown: TimeInterval = 0.25

    public var isVideoPaginationLoading: Bool {
        searchScope == .video && isLoadingMoreVideos && !videoResults.isEmpty
    }

    // MARK: - Actions

    public func performDebouncedSearch() {
        PerfLog.trace("SearchViewModel: performDebouncedSearch called with text: '\(searchText)'")
        searchTask?.cancel() // 1. Cancel previous typing
        prefetchTask?.cancel()
        suggestionTask?.cancel()
        inlinePrefetchDrainTask?.cancel()
        inlinePrefetchDrainTask = nil
        inlinePrefetchPendingIDs.removeAll(keepingCapacity: true)

        // 2. Clear results if empty
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            PerfLog.trace("SearchViewModel: Text is empty, clearing results.")
            clearAllResults()
            suggestions = []
            state = .idle
            return
        }

        if MusicLink.opens(searchText) {
            suggestions = []
        } else {
            suggestionTask = Task {
                try? await Task.sleep(for: .seconds(0.4))
                if Task.isCancelled {
                    return
                }
                await fetchSuggestionsForCurrentQuery()
            }
        }

        searchTask = Task {
            // 3. Debounce (Wait 0.5s)
            try? await Task.sleep(for: .seconds(0.6))
            if Task.isCancelled {
                return
            }

            PerfLog.info("SearchViewModel: Debounce finished, executing search for '\(searchText)'")
            await executeSearch()
        }
    }

    private func executeSearch() async {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            clearAllResults()
            state = .idle
            return
        }

        if case .success = state,
           lastCompletedQuery == query
        {
            PerfLog.info("SearchViewModel: Query '\(query)' matches last completed query, skipping.")
            return
        }

        PerfLog.info("SearchViewModel: Starting parallel unified search for '\(query)'")
        state = .loading

        resetFederatedSections(state: .loading)
        clearSpotifySections()
        unifiedTopResults = []
        youMightLikeResults = []

        if MusicLink.opens(query) {
            await openLink(query)
            return
        }

        let effectiveVideoQuery = effectiveSearchQuery(for: query, scope: Models.SearchScope.video)

        // All providers run at once. On a good connection they all answer inside the deadline and
        // the results publish once, ranked. On a weak one a single slow provider used to hold every
        // result back (~60 s measured on a throttled iPhone), so past the deadline whatever has
        // arrived is shown and each late provider is ranked in as it lands.
        enum Piece: @unchecked Sendable {
            case spotify(Result<SpotifySearchItems, Error>)
            case federated(Result<[FederatedSearchItem], Error>, FederatedService)
            case collections(artists: [FederatedSearchItem], playlists: [FederatedSearchItem])
            case deadline
        }
        let stale = await withTaskGroup(of: Piece.self, returning: Bool.self) { group in
            group.addTask { await .spotify(self.fetchSpotifySectionItems(query: query)) }
            group.addTask { await .federated(self.fetchYouTubeMusicSectionItems(query: query, updateUI: true), .youtubeMusic) }
            group.addTask { await .federated(self.fetchYouTubeSectionItems(query: effectiveVideoQuery, updateUI: true), .youtube) }
            group.addTask { await .federated(self.fetchAppleMusicSectionItems(query: query), .providerSDK) }
            group.addTask {
                let collections = await self.fetchYouTubeMusicCollections(query: query)
                return .collections(artists: collections.artists, playlists: collections.playlists)
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(2.5))
                return .deadline
            }
            // After the requests are in flight: the history write is a disk save they need not wait on.
            await historyStore.recordSearch(query: query)

            var pastDeadline = false
            var pending = 5
            for await piece in group {
                // A superseded search must publish nothing (see below).
                if Task.isCancelled || query != searchText.trimmingCharacters(in: .whitespacesAndNewlines) {
                    group.cancelAll()
                    return true
                }
                switch piece {
                case let .spotify(result): applySpotifySearchResult(result)
                case let .federated(result, service): applyFederatedSearchResult(result, for: service)
                case let .collections(artists, playlists):
                    youtubeArtistResults = artists
                    youtubePlaylistResults = playlists
                case .deadline: pastDeadline = true
                }
                if case .deadline = piece {} else { pending -= 1 }
                if pending == 0 { group.cancelAll(); break }
                if pastDeadline { refreshUnifiedResults(for: query) }
            }
            return false
        }

        // Anything past this point publishes. A superseded search must publish nothing.
        //
        // Cancellation used to be checked with `try? Task.checkCancellation()`, which discards the
        // thrown error and therefore *continues*: a search the user had already typed past went on to
        // apply its results, set `state = .success` and claim `lastCompletedQuery`. Two visible
        // consequences — the list could show the previous query's hits, and the live query could then
        // be skipped as "matching last completed query" and never searched at all.
        if stale || Task.isCancelled {
            PerfLog.info("SearchViewModel: search for '\(query)' was superseded before it published — discarding")
            return
        }

        // Cancellation is not the only way a search becomes stale: tapping a suggestion runs
        // `executeSearch` directly rather than through the debounced path. Publishing is gated on the
        // query still being the one in the field, the same guard `refreshUnifiedResults` applies to
        // its own deferred work.
        guard query == searchText.trimmingCharacters(in: .whitespacesAndNewlines) else {
            PerfLog.info("SearchViewModel: discarding results for '\(query)' — the field now holds '\(searchText)'")
            return
        }

        // Every source failing (offline, mostly) is an error, not an empty result. Without this
        // the results list showed its "Connect Spotify" hint. `lastCompletedQuery` stays unset, so
        // searching the same text again retries.
        if let message = firstSectionErrorMessage(),
           federatedSections.allSatisfy({ if case .error = $0.state { true } else { false } })
        {
            state = .error(message)
            return
        }

        refreshUnifiedResults(for: query)

        state = .success
        lastCompletedQuery = query
        triggerHapticFeedback()
    }

    /// A pasted link: the song itself as the one result, or a playlist to ask about.
    private func openLink(_ query: String) async {
        let result: Result<ResolvedLink, Error>
        do { result = try await .success(LinkResolver.app(youtube: youtube).resolve(query)) } catch { result = .failure(error) }
        guard !Task.isCancelled, query == searchText.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        switch result {
        case let .success(.song(song)):
            unifiedTopResults = [SearchItems.shared(song)]
            state = .success
            lastCompletedQuery = query
            triggerHapticFeedback()
        case let .success(.playlist(playlist)):
            searchText = ""
            onSharedPlaylist?(playlist)
        case .failure:
            state = .error(String(localized: "Couldn't open that link."))
        }
    }

    public func triggerHapticFeedback() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    private func refreshUnifiedResults(for query: String) {
        let sections = federatedSections
        let currentSpotifyTrackResults = spotifyTrackResults
        let currentSpotifyArtistResults = spotifyArtistResults
        let currentSpotifyPlaylistResults = spotifyPlaylistResults

        Task {
            let topResults = await self.performUnifiedRanking(for: query, sections: sections)
            let excludedIDs = Set(topResults.map(\.id))
            let likeResults = await self.performYouMightLikeRanking(for: query, sections: sections, anchorResults: topResults, excludingIDs: excludedIDs)

            await MainActor.run {
                // Verify query still matches to avoid stale results
                guard query == self.searchText.trimmingCharacters(in: .whitespacesAndNewlines) else { return }

                self.unifiedTopResults = topResults
                self.youMightLikeResults = likeResults

                let hasResults = !currentSpotifyTrackResults.isEmpty
                    || !currentSpotifyArtistResults.isEmpty
                    || !currentSpotifyPlaylistResults.isEmpty
                    || !topResults.isEmpty
                    || !likeResults.isEmpty

                if hasResults, self.state == .loading {
                    self.state = .success
                }
            }
        }
    }

    private nonisolated func performUnifiedRanking(for query: String, sections: [FederatedSearchSection]) async -> [FederatedSearchItem] {
        SearchRanking.buildUnifiedTopResults(for: query, in: sections)
    }

    private nonisolated func performYouMightLikeRanking(for query: String, sections: [FederatedSearchSection], anchorResults: [FederatedSearchItem], excludingIDs: Set<String>) async -> [FederatedSearchItem] {
        SearchRanking.buildYouMightLikeResults(for: query, in: sections, anchorResults: anchorResults, excludingIDs: excludingIDs)
    }

    private func clearAllResults() {
        musicResults = []
        videoResults = []
        federatedSections = FederatedSearchSection.defaultSections
        unifiedTopResults = []
        youMightLikeResults = []
        clearSpotifySections()
        lastHintPrefetchedKey = nil
        inlinePrefetchedVideoIDs.removeAll(keepingCapacity: true)
        resetVideoPagination()
        loadRecentSearches()
    }

    public func loadRecentSearches() {
        Task {
            // Fetch up to 15 top searches with empty prefix (meaning all history)
            let searches = await historyStore.topCandidates(prefix: "", limit: 15).map(\.query)
            await MainActor.run {
                self.recentSearches = searches
            }
        }
    }

    public func removeRecentSearch(_ query: String) {
        Task {
            await historyStore.removeSearch(query: query)
            loadRecentSearches()
        }
    }

    private func clearSpotifySections() {
        spotifyTrackResults = []
        spotifyArtistResults = []
        spotifyPlaylistResults = []
        youtubeArtistResults = []
        youtubePlaylistResults = []
    }

    /// YouTube Music's artist and playlist matches. A failure leaves that section empty; songs
    /// come from the other fetches either way.
    private func fetchYouTubeMusicCollections(query: String) async -> (artists: [FederatedSearchItem], playlists: [FederatedSearchItem]) {
        let music = youtube.music
        async let artists = (try? await music.searchArtists(query)) ?? []
        async let playlists = (try? await music.searchPlaylists(query)) ?? []

        return await (
            artists.map(SearchItems.youtubeMusic),
            playlists.map(SearchItems.youtubeMusic)
        )
    }

    private func applySpotifySearchResult(_ result: Result<SpotifySearchItems, Error>) {
        switch result {
        case let .success(items):
            spotifyTrackResults = items.tracks
            spotifyArtistResults = items.artists
            spotifyPlaylistResults = items.playlists

            // Unify Spotify tracks into federatedSections for Unified Ranking
            if let index = federatedSections.firstIndex(where: { $0.service == .spotify }) {
                federatedSections[index].items = Array(items.tracks.prefix(10))
                federatedSections[index].state = .success
            }
        case .failure:
            clearSpotifySections()
            if let index = federatedSections.firstIndex(where: { $0.service == .spotify }) {
                federatedSections[index].items = []
                federatedSections[index].state = .error(String(localized: "Failed to load Spotify"))
            }
        }
    }

    public func items(for service: FederatedService) -> [FederatedSearchItem] {
        federatedSections.first(where: { $0.service == service })?.items ?? []
    }

    /// - Warning: Always returns `nil`. Kept only to satisfy `SearchViewModelInterface`.
    ///
    /// Stream resolution moved to `PlaybackResolver` in PlaybackCore during the architecture
    /// reset. Search's job is to produce identities — `FederatedSearchItem.playableRef` — and the
    /// player resolves them, which is what lets the binding be cached so the work happens once.
    ///
    /// Resolving here also meant a Spotify result was matched against YouTube on *every* play,
    /// with nothing persisted, because the result was handed over as a closure rather than an
    /// identity. Remove this method from the protocol once no conformance needs it.
    public func resolveExternalStream(for _: FederatedSearchItem) async throws -> ExternalStreamPayload? {
        nil
    }

    private func resetFederatedSections(state: FederatedSectionState) {
        federatedSections = FederatedSearchSection.defaultSections.map { section in
            var copy = section
            copy.state = state
            copy.items = []
            return copy
        }
    }

    private func applyFederatedSearchResult(
        _ result: Result<[FederatedSearchItem], Error>,
        for service: FederatedService
    ) {
        guard let index = federatedSections.firstIndex(where: { $0.service == service }) else { return }
        switch result {
        case let .success(items):
            federatedSections[index].items = Array(items.prefix(10))
            federatedSections[index].state = .success
        case let .failure(error):
            federatedSections[index].items = []
            federatedSections[index].state = .error(error.localizedDescription)
        }
    }

    public func firstSectionErrorMessage() -> String? {
        for service in SearchRanking.UnifiedTopResultsPolicy.services {
            guard let section = federatedSections.first(where: { $0.service == service }) else {
                continue
            }

            if case let .error(message) = section.state {
                return message
            }
        }
        return nil
    }

    private func upsertCanonicalYouTubeMusicSongs(_ songs: [YouTubeMusicSong]) {
        guard let centralMediaStore else { return }

        Task {
            for song in songs {
                let artistName = SearchRanking.primaryArtistName(from: song.artistsDisplay)
                _ = await centralMediaStore.upsertSong(
                    .init(
                        title: song.title,
                        normalizedTitle: normalizedRankingText(song.title),
                        primaryArtistName: artistName.isEmpty ? nil : artistName,
                        primaryArtistID: nil,
                        albumTitle: song.album,
                        albumID: nil,
                        durationSeconds: song.duration,
                        artworkURLString: song.thumbnailURL?.absoluteString,
                        isExplicit: song.isExplicit,
                        providerFingerprint: songFingerprint(title: song.title, artist: artistName),
                        spotifyTrackID: nil,
                        spotifyTrackURI: nil,
                        spotifyPreviewURLString: nil,
                        youtubeVideoID: nil,
                        youtubeMusicVideoID: song.videoId,
                        appleMusicSongID: nil
                    )
                )
            }
        }
    }

    private func songFingerprint(title: String, artist: String) -> String {
        let normalizedTitle = normalizedRankingText(title)
        let normalizedArtist = normalizedRankingText(artist)
        return normalizedArtist.isEmpty ? normalizedTitle : "\(normalizedTitle)|\(normalizedArtist)"
    }

    private nonisolated func fetchYouTubeMusicSectionItems(query: String, updateUI: Bool) async -> Result<[FederatedSearchItem], Error> {
        do {
            let results = try await youtube.music.search(query)
            // The UI writes belong to the *current* search. A superseded search's fetch may still
            // complete (cancellation is cooperative and the request may already be in flight), and
            // letting it write `musicResults` / `videoResults` here would bypass the guard in
            // `executeSearch` entirely — the results would be replaced by the query the user has
            // already typed past.
            if updateUI, !Task.isCancelled {
                await MainActor.run {
                    self.musicResults = results
                    self.searchCache.setMusicResults(results, for: query)
                }
                await searchCacheHintStore.recordMusicResults(query: query, results: results)

                let topResultsForPrefetch = Array(results.prefix(2))
                let prefetchIDs = topResultsForPrefetch.map(\.videoId)
                await MainActor.run {
                    self.prefetchTopResultIDs(prefetchIDs)
                }

                let topResultsForUI = Array(results.prefix(5))
                await MainActor.run {
                    self.upsertCanonicalYouTubeMusicSongs(topResultsForUI)
                }
            }

            let items = results.prefix(5).map(SearchItems.youtubeMusic)

            return .success(items)
        } catch {
            return .failure(error)
        }
    }

    private nonisolated func fetchYouTubeSectionItems(query: String, updateUI: Bool) async -> Result<[FederatedSearchItem], Error> {
        do {
            let continuation = try await youtube.main.search(query)

            let topVideos: [YouTubeVideo]
            // The UI writes belong to the *current* search. A superseded search's fetch may still
            // complete (cancellation is cooperative and the request may already be in flight), and
            // letting it write `musicResults` / `videoResults` here would bypass the guard in
            // `executeSearch` entirely — the results would be replaced by the query the user has
            // already typed past.
            if updateUI, !Task.isCancelled {
                let videoResults = await MainActor.run {
                    self.resetVideoPagination()
                    self.updateVideoResults(with: continuation, appending: false)
                    let results = self.videoResults
                    self.searchCache.setVideoResults(results, for: query)
                    return results
                }
                await searchCacheHintStore.recordVideoResults(query: query, results: videoResults)

                topVideos = Array(videoResults.compactMap { item -> YouTubeVideo? in
                    if case let .video(video) = item {
                        return video
                    }
                    return nil
                }.prefix(5))
            } else {
                topVideos = Array(continuation.items.compactMap { item -> YouTubeVideo? in
                    if case let .video(video) = item {
                        return video
                    }
                    return nil
                }.prefix(5))
            }

            let items = topVideos.map(SearchItems.youtube)

            return .success(Array(items))
        } catch {
            let fallbackQuery = rawVideoSearchQuery(from: query)
            guard fallbackQuery != query else {
                return .failure(error)
            }

            PerfLog.info("SearchViewModel: video search retrying with raw query '\(fallbackQuery)' after rewritten query '\(query)' failed")

            do {
                let continuation = try await youtube.main.search(fallbackQuery)

                let topVideos: [YouTubeVideo]
                // Same guard as above: this is a retry of a query the user may already have typed
                // past, and it must not write the section state if it is no longer the current one.
                if updateUI, !Task.isCancelled {
                    let videoResults = await MainActor.run {
                        self.resetVideoPagination()
                        self.updateVideoResults(with: continuation, appending: false)
                        let results = self.videoResults
                        self.searchCache.setVideoResults(results, for: fallbackQuery)
                        Task {
                            await self.searchCacheHintStore.recordVideoResults(query: fallbackQuery, results: results)
                        }
                        return results
                    }

                    topVideos = Array(videoResults.compactMap { item -> YouTubeVideo? in
                        if case let .video(video) = item {
                            return video
                        }
                        return nil
                    }.prefix(5))
                } else {
                    topVideos = Array(continuation.items.compactMap { item -> YouTubeVideo? in
                        if case let .video(video) = item {
                            return video
                        }
                        return nil
                    }.prefix(5))
                }

                let items = topVideos.map(SearchItems.youtube)

                return .success(Array(items))
            } catch {
                return .failure(error)
            }
        }
    }

    // MARK: - Apple Music Search

    /// Apple Music's catalogue, through the public iTunes Search API: no account needed, and the
    /// songs only Apple lists. They play by matching title and artist, like Spotify's.
    private nonisolated func fetchAppleMusicSectionItems(query: String) async -> Result<[FederatedSearchItem], Error> {
        do {
            let results = try await SearchService().search(term: query, media: "music", entity: "song", limit: 10).results
            return .success(results.compactMap(SearchItems.appleMusic))
        } catch {
            return .failure(error)
        }
    }

    /// Result type carrying all three Spotify visible sections
    public struct SpotifySearchItems {
        let tracks: [FederatedSearchItem]
        let artists: [FederatedSearchItem]
        let playlists: [FederatedSearchItem]
    }

    private nonisolated func fetchSpotifySectionItems(query: String) async -> Result<SpotifySearchItems, Error> {
        #if canImport(SpotifySDK)
        do {
            let spotify = try await makeSpotifyClient()
            let results = try await spotify.search.search(
                query,
                limit: 8,
                numberOfTopResults: 5,
                includeAudiobooks: false
            )

            let sourceTracks = Array((results.tracks?.items ?? []).prefix(8))
            let sourceArtists = Array((results.artists?.items ?? []).prefix(4))
            let sourcePlaylists = Array((results.playlists?.items ?? []).prefix(4))

            if let centralMediaStore {
                _ = await centralMediaStore.upsertSpotifyTracks(sourceTracks)
                _ = await centralMediaStore.upsertSpotifyArtists(sourceArtists)
                // Playlists are not saved: a Playlist row is the user's Library, and a search
                // result is not something they added. Tapping one imports it.
            }

            let trackItems = sourceTracks.map(SearchItems.spotify)
            let artistItems = sourceArtists.map(SearchItems.spotify)
            let playlistItems = sourcePlaylists.map(SearchItems.spotify)

            return .success(SpotifySearchItems(
                tracks: trackItems,
                artists: artistItems,
                playlists: playlistItems
            ))
        } catch {
            return .failure(error)
        }
        #else
        return .failure(FederatedSearchError.providerUnavailable("SpotifySDK is not linked to this target."))
        #endif
    }

    #if canImport(SpotifySDK)
    private func makeSpotifyClient() async throws -> SpotifySDK {
        let coordinator = SpotifySessionCoordinator.shared
        if !coordinator.didAttemptRestore {
            await coordinator.restoreSessionIfNeeded()
        }

        // Spotify is used here purely as a catalog/metadata source, so always use an anonymous
        // token — search works whether or not the user is signed in, and it never burns the
        // account token. The coordinator keeps a managed anonymous SDK ready; otherwise spin up a
        // stateless one (its anonymous token refreshes headlessly with no account needed).
        if let anonymousSdk = coordinator.anonymousFallbackSdk {
            return anonymousSdk
        }
        return SpotifySDK(mode: .anonymous)
    }

    /// Fetches Spotify search suggestions; returns [] silently on any failure.
    private func fetchSpotifySuggestions(query: String) async -> [String] {
        guard let spotify = try? await makeSpotifyClient() else { return [] }
        let suggestions = try? await spotify.search.searchSuggestions(query, limit: 10, numberOfTopResults: 10)
        return suggestions?.map(\.title) ?? []
    }
    #endif

    public func applySuggestion(_ suggestion: String) {
        let cleaned = suggestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        // Setting the text schedules the debounced search; cancel that one *after* it exists, or
        // it runs the whole search a second time. `executeSearch` records the history entry.
        searchText = cleaned
        searchTask?.cancel()
        searchTask = Task { await executeSearch() }
    }

    /// Prefetch metadata and resolved stream urls for top items.
    private func prefetchTopResultIDs(_ ids: [String]) {
        prefetchTask?.cancel()
        guard !ids.isEmpty else { return }
        let youtube = youtube
        let mode = effectivePrefetchMode
        let concurrency = currentPrefetchConcurrency
        prefetchTask = Task(priority: .utility) {
            await self.metadataCache.prefetch(
                ids: ids,
                maxConcurrent: concurrency,
                mode: mode
            ) { id in
                try await youtube.main.video(id: id)
            }
            // Stream-URL prewarming is gone with PlaybackURLResolver. PlaybackResolver caches a
            // URL on first play and persists it, so the second play of anything is already fast
            // without search speculatively resolving tracks the user may never open.
        }
    }

    private func scheduleInlinePrefetchDrainIfNeeded() {
        guard inlinePrefetchDrainTask == nil else { return }

        let youtube = youtube
        let mode = effectivePrefetchMode
        let concurrency = max(1, min(2, currentPrefetchConcurrency))

        inlinePrefetchDrainTask = Task(priority: .utility) {
            try? await Task.sleep(for: inlinePrefetchCoalesceWindow)
            if Task.isCancelled {
                inlinePrefetchDrainTask = nil
                return
            }

            let ids = Array(inlinePrefetchPendingIDs)
            inlinePrefetchPendingIDs.removeAll(keepingCapacity: true)
            guard !ids.isEmpty else {
                inlinePrefetchDrainTask = nil
                return
            }

            await self.metadataCache.prefetch(
                ids: ids,
                maxConcurrent: concurrency,
                mode: mode
            ) { key in
                try await youtube.main.video(id: key)
            }

            inlinePrefetchDrainTask = nil
            if !inlinePrefetchPendingIDs.isEmpty {
                scheduleInlinePrefetchDrainIfNeeded()
            }
        }
    }

    private func fetchSuggestionsForCurrentQuery() async {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            suggestions = []
            return
        }

        let cacheKey = "\(searchScope)-\(query.lowercased())"
        if let cached = suggestionCache[cacheKey] {
            suggestions = cached
            if settings.suggestionPipelineEnabled {
                await prefetchFromTopSuggestionIfNeeded(cached)
            }
            return
        }

        do {
            // Fetch from Spotify, YouTube, and YouTube Music in parallel
            #if canImport(SpotifySDK)
            async let spotifySuggestionsTask: [String] = fetchSpotifySuggestions(query: query)
            #else
            async let spotifySuggestionsTask: [String] = []
            #endif
            let mainClient = youtube.main
            let musicClient = youtube.music
            async let youtubeSuggestionsTask = mainClient.getSearchSuggestions(query: query)
            async let musicSuggestionsTask = musicClient.getSearchSuggestions(query: query)

            let spotifySuggestions = await spotifySuggestionsTask
            let youtubeSuggestions = await (try? youtubeSuggestionsTask) ?? []
            let musicSuggestions = await (try? musicSuggestionsTask) ?? []

            // Merge: Spotify first (richest), then YouTube deduped
            var seenSuggestionKeys = Set<String>()
            let merged = (spotifySuggestions + youtubeSuggestions + musicSuggestions).filter { suggestion in
                let key = suggestion.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !key.isEmpty else { return false }
                return seenSuggestionKeys.insert(key).inserted
            }
            let remote = merged

            let local = await historyStore.topCandidates(prefix: query, limit: 20)
            var candidates: [SuggestionCandidate] = []

            candidates.append(contentsOf: remote.map {
                SuggestionCandidate(
                    text: $0,
                    frequency: 0,
                    successfulPlays: 0,
                    recency: Date.distantPast,
                    sourceBoost: 0.6
                )
            })

            candidates.append(contentsOf: local.map {
                SuggestionCandidate(
                    text: $0.query,
                    frequency: $0.searchCount,
                    successfulPlays: $0.successfulPlayCount,
                    recency: $0.lastSearchedAt,
                    sourceBoost: 1.0
                )
            })

            let ranked = SuggestionRanker.rank(input: query, candidates: candidates, limit: 8)
            suggestionCache[cacheKey] = ranked
            suggestions = ranked

            if settings.suggestionPipelineEnabled {
                await prefetchFromTopSuggestionIfNeeded(ranked)
            }
        } catch {
            // Keep UI responsive even if suggestions endpoint fails.
            let top = await historyStore.topCandidates(prefix: query, limit: 8).map(\.query)
            await MainActor.run {
                self.suggestions = top
            }
        }
    }

    private func prefetchFromTopSuggestionIfNeeded(_ rankedSuggestions: [String]) async {
        guard let top = rankedSuggestions.first else { return }
        guard top != lastSuggestionPrefetched else { return }
        lastSuggestionPrefetched = top

        let normalizedTop = top.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTop.isEmpty else { return }

        let scope = searchScope
        let mode = effectivePrefetchMode
        let youtube = youtube

        do {
            let ids: [String]
            switch scope {
            case .music:
                let results: [YouTubeMusicSong]
                if let cached = searchCache.getMusicResults(for: normalizedTop), !cached.isStale {
                    results = cached.results
                } else {
                    results = try await youtube.music.search(effectiveSearchQuery(for: normalizedTop, scope: scope))
                    searchCache.setMusicResults(results, for: normalizedTop)
                    await searchCacheHintStore.recordMusicResults(query: normalizedTop, results: results)
                }
                ids = Array(results.prefix(3).map(\.videoId))

            case .video:
                let results: [YouTubeSearchResult]
                if let cached = searchCache.getVideoResults(for: normalizedTop), !cached.isStale {
                    results = cached.results
                } else {
                    let continuation = try await youtube.main.search(effectiveSearchQuery(for: normalizedTop, scope: scope))
                    let mapped = mapSearchResults(from: continuation.items)
                    searchCache.setVideoResults(mapped, for: normalizedTop)
                    await searchCacheHintStore.recordVideoResults(query: normalizedTop, results: mapped)
                    results = mapped
                }
                ids = Array(results.compactMap { item -> String? in
                    if case let .video(v) = item {
                        return v.id
                    }
                    return nil
                }.prefix(3))
            }

            await metadataCache.prefetch(
                ids: ids,
                maxConcurrent: min(3, currentPrefetchConcurrency),
                mode: mode
            ) { id in
                try await youtube.main.video(id: id)
            }
        } catch {
            // Best effort prefetch.
        }
    }

    private var currentPrefetchConcurrency: Int {
        guard settings.adaptivePrefetchEnabled else {
            return max(1, settings.wifiPrefetchConcurrency)
        }
        if networkMonitor.interface == .cellular || networkMonitor.isExpensive || networkMonitor.isConstrained {
            return max(1, settings.cellularPrefetchConcurrency)
        }
        return max(1, settings.wifiPrefetchConcurrency)
    }

    private var effectivePrefetchMode: PrefetchModeOverride {
        if settings.prefetchModeOverride != .auto {
            return settings.prefetchModeOverride
        }
        if networkMonitor.interface == .wifi, !networkMonitor.isExpensive, !networkMonitor.isConstrained {
            return .aggressiveWarmup
        }
        return .metadataOnly
    }

    public func loadMoreVideosIfNeeded(for item: YouTubeSearchResult) {
        guard searchScope == .video else { return }
        // Trigger when the appearing item is within `videoPrefetchThreshold`
        // items from the end so we begin loading earlier and reduce jumps.
        guard let idx = videoResults.firstIndex(where: { $0.id == item.id }) else { return }
        let shouldTrigger = idx >= (videoResults.count - videoPrefetchThreshold)
        guard shouldTrigger else { return }
        guard let token = videoContinuationToken, !token.isEmpty else { return }
        guard !isLoadingMoreVideos else { return }

        if let lastTime = lastPaginationTriggerAt,
           lastPaginationTriggerToken == token,
           Date().timeIntervalSince(lastTime) < paginationTriggerCooldown
        {
            return
        }

        lastPaginationTriggerAt = Date()
        lastPaginationTriggerToken = token

        Task {
            await loadMoreVideos()
        }
    }

    private func loadMoreVideos() async {
        guard let token = videoContinuationToken, !token.isEmpty else { return }
        guard !isLoadingMoreVideos else { return }

        isLoadingMoreVideos = true
        defer { isLoadingMoreVideos = false }

        do {
            let continuation = try await youtube.main.fetchContinuation(token: token)
            updateVideoResults(with: continuation, appending: true)
            // Reset bad-response counter on successful continuation
            videoContinuationBadResponseCount = 0
        } catch {
            if !Task.isCancelled {
                // If the error looks like a repeated bad server response (HTTP 400
                // or NSURLErrorBadServerResponse -1011), increment a counter and
                // defensively clear the continuation token after a couple attempts
                // to avoid spamming failing requests while the user scrolls.
                if let ns = error as NSError? {
                    if ns.code == 400 || (ns.domain == NSURLErrorDomain && ns.code == -1011) {
                        videoContinuationBadResponseCount += 1
                        if videoContinuationBadResponseCount >= 2 {
                            videoContinuationToken = nil
                            state = .error(String(localized: "Pagination temporarily disabled due to server responses."))
                        }
                    } else {
                        videoContinuationBadResponseCount = 0
                    }
                } else {
                    videoContinuationBadResponseCount = 0
                }
            }
        }
    }

    private func updateVideoResults(with continuation: YouTubeContinuation<YouTubeItem>, appending: Bool) {
        let mapped = mapSearchResults(from: continuation.items)
        if appending {
            videoResults.append(contentsOf: mapped)
        } else {
            // Initial load replace without animation to avoid strange layout jumps.
            videoResults = mapped
        }

        videoContinuationToken = continuation.continuationToken
        // Re-arm trigger protection for the next token progression.
        lastPaginationTriggerToken = continuation.continuationToken
        // Successful parse/append — reset any bad-response tracking
        videoContinuationBadResponseCount = 0
    }

    private func mapSearchResults(from items: [YouTubeItem]) -> [YouTubeSearchResult] {
        items.compactMap { item in
            switch item {
            case let .video(v):
                guard shouldKeepVideoResult(v) else { return nil }
                return .video(v)
            case let .channel(c):
                guard isLikelyArtistChannelName(c.title) else { return nil }
                return .channel(c)
            case let .playlist(p):
                guard isLikelyMusicMetadata(title: p.title, secondaryText: p.author) else { return nil }
                return .playlist(p)
            default: return nil
            }
        }
    }

    private nonisolated func effectiveSearchQuery(for query: String, scope: Models.SearchScope) -> String {
        switch scope {
        case .music:
            query
        case .video:
            musicVideoSearchQuery(query)
        }
    }

    private nonisolated func rawVideoSearchQuery(from query: String) -> String {
        query.replacingOccurrences(of: " (Official Music Video)", with: "")
    }

    private func shouldKeepVideoResult(_ video: YouTubeVideo) -> Bool {
        isLikelyMusicMetadata(title: video.title, secondaryText: video.author)
    }

    private func resetVideoPagination() {
        videoContinuationToken = nil
        isLoadingMoreVideos = false
        videoContinuationBadResponseCount = 0
        lastPaginationTriggerAt = nil
        lastPaginationTriggerToken = nil
    }

    public func recordSuccessfulPlayFromCurrentQuery() {
        // Track successful play to improve future search rankings
    }
}
