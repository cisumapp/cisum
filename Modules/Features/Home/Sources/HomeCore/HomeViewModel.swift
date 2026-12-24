import Utilities

//
//  HomeViewModel.swift
//  cisum
//
//  Created by Aarav Gupta on 29/03/26.
//

import Foundation
import Models
import Observation
import PlaybackCore
import SpotifySDK
import YouTubeSDK

private final class HomeFeedCache: Codable, Sendable {
    let topSongs: [HomeFeedItem]
    let trending: [HomeFeedItem]
    let items: [HomeFeedItem]
    let continuationToken: String?
    let loadedContinuationPages: Int
    let seenItemKeys: Set<String>
    let timestamp: Date
    /// Bumped when the shape or the correctness of what is cached changes, so a file written by
    /// an older build (for example, chart rows the SDK has since learned to parse) is dropped
    /// instead of shown until it expires.
    let version: Int

    // 3: the charts SDK now names artists and reads song/video charts from chart playlists, so feeds
    // cached with "Unknown / N subscribers" rows are dropped instead of shown for up to six hours.
    // 5: Spotify's Home songs join the feed.
    // 6: picks from the user's own plays lead it.
    private static let currentVersion = 6

    /// Chart region the feed was built for; a cache from another region is not reused. Nil in older caches.
    let region: String?

    /// App language the feed was built in: shelf titles are cached as finished text.
    let language: String?

    /// Whether the feed was fetched with a YouTube sign-in, so signing in (or out) does not keep showing the old feed for six hours.
    let signedIn: Bool

    /// "More Like …", and the newest play the picks were made from; nil without any plays.
    let moreLike: HomeShelf?
    let taste: String?

    private static let cacheFileURL: URL = {
        let manager = FileManager.default
        #if os(macOS)
        // ~/Documents is the user's own folder, so the app keeps its files in ~/.cisum instead.
        let directory = manager.homeDirectoryForCurrentUser.appending(path: ".cisum", directoryHint: .isDirectory)
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
        if let documents = manager.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? manager.removeItem(at: documents.appending(path: "home_feed_cache.json"))
        }
        return directory.appending(path: "home_feed_cache.json")
        #elseif os(Android)
        // Foundation's home directory on Android is "/", so documentDirectory is unwritable. The
        // XDG data directory follows $HOME, which the app points at its files directory.
        let directory = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "home_feed_cache.json")
        #else
        let docs = manager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("home_feed_cache.json")
        #endif
    }()

    init(topSongs: [HomeFeedItem], trending: [HomeFeedItem], items: [HomeFeedItem], continuationToken: String?, loadedContinuationPages: Int, seenItemKeys: Set<String>, timestamp: Date, moreLike: HomeShelf?, taste: String?, region: String? = resolvedMusicRegionCode(), signedIn: Bool = OAuthTokenStorage.load() != nil, language: String? = Bundle.main.preferredLocalizations.first) {
        self.region = region
        self.language = language
        self.signedIn = signedIn
        self.moreLike = moreLike
        self.taste = taste
        self.topSongs = topSongs
        self.trending = trending
        self.items = items
        self.continuationToken = continuationToken
        self.loadedContinuationPages = loadedContinuationPages
        self.seenItemKeys = seenItemKeys
        self.timestamp = timestamp
        self.version = Self.currentVersion
    }

    func save() {
        Task.detached { [self] in
            guard let data = try? JSONEncoder().encode(self) else { return }
            try? data.write(to: Self.cacheFileURL, options: .atomic)
        }
    }

    static func load() async -> HomeFeedCache? {
        await Task.detached {
            guard let data = try? Data(contentsOf: cacheFileURL) else { return nil }
            guard let cache = try? JSONDecoder().decode(HomeFeedCache.self, from: data),
                  cache.version == currentVersion
            else { return nil }
            return cache
        }.value
    }

    static func clear() {
        try? FileManager.default.removeItem(at: cacheFileURL)
    }
}

@Observable
@MainActor
public final class HomeViewModel {
    private enum Pagination {
        static let threshold = 8
        static let maxPages = 4
        static let cooldown: TimeInterval = 0.35
        /// Stands for "more from the user's own plays" where a page of YouTube's feed has its token.
        static let listenerToken = "listener"
    }

    private let youtube: YouTube
    /// The signed-in Spotify session, or `.anonymous`.
    private let spotify: @MainActor () -> SpotifyAuthService
    /// What the user played in cisum, newest first.
    private let recentPlays: @MainActor () async -> [PlayableRef]
    private let picks: ListenerPicks
    /// The newest play the feed was built from; nil when it was built without any.
    private var taste: String?
    private var continuationToken: String?
    private var loadedContinuationPages = 0
    private var seenItemKeys = Set<String>()
    private var lastPaginationTriggerAt: Date?
    private var lastPaginationTriggerToken: String?

    public private(set) var topSongs: [HomeFeedItem] = [] {
        didSet {
            topSongsWithDisplay = topSongs.map { .init(item: $0, display: $0.displayItem()) }
        }
    }

    public private(set) var trending: [HomeFeedItem] = [] {
        didSet {
            trendingWithDisplay = trending.map { .init(item: $0, display: $0.displayItem()) }
        }
    }

    public private(set) var items: [HomeFeedItem] = [] {
        didSet {
            updateDisplayItems()
        }
    }

    public private(set) var moreLike: HomeShelf? {
        didSet {
            moreLikeWithDisplay = (moreLike?.items ?? []).map { .init(item: $0, display: $0.displayItem()) }
        }
    }

    public private(set) var moreLikeWithDisplay: [HomeFeedItemWithDisplay] = []
    public private(set) var topSongsWithDisplay: [HomeFeedItemWithDisplay] = []
    public private(set) var trendingWithDisplay: [HomeFeedItemWithDisplay] = []
    public private(set) var displayItems: [HomeFeedItemWithDisplay] = []

    public private(set) var isLoading = false
    public private(set) var isLoadingMore = false
    public private(set) var didLoadInitialFeed = false
    /// When the chart lists and first page were fetched. Loading more pages re-saves the cache but
    /// must not make that old data look new, or it would never expire.
    private var feedFetchedAt = Date()
    public private(set) var errorMessage: String?
    public private(set) var footerMessage: String?

    public var canLoadMore: Bool {
        continuationToken != nil && loadedContinuationPages < Pagination.maxPages
    }

    public init(
        youtube: YouTube,
        spotify: @escaping @MainActor () -> SpotifyAuthService = { .anonymous },
        recentPlays: @escaping @MainActor () async -> [PlayableRef] = { [] }
    ) {
        self.youtube = youtube
        self.spotify = spotify
        self.recentPlays = recentPlays
        self.picks = ListenerPicks(youtube: youtube)
    }

    /// The feed's playlists and albums, which have their own cards and shelves, and everything else.
    public private(set) var playlists: [HomeFeedItemWithDisplay] = []
    public private(set) var albums: [HomeFeedItemWithDisplay] = []
    public private(set) var recommended: [HomeFeedItemWithDisplay] = []

    private func updateDisplayItems() {
        displayItems = items.map { .init(item: $0, display: $0.displayItem()) }
        playlists = displayItems.filter { $0.item.playlistID != nil }
        albums = displayItems.filter { $0.item.album != nil }
        recommended = displayItems.filter { $0.item.playlistID == nil && $0.item.album == nil }
    }

    public func loadIfNeeded() async {
        guard !didLoadInitialFeed else { return }
        await loadInitialFeed(force: false)
    }

    /// Rebuilds the feed in place once the user has played something new: right away if it was built
    /// without any plays, otherwise at most every half hour, so it does not move while in use.
    public func freshen() async {
        guard didLoadInitialFeed, !isLoading, !isLoadingMore,
              taste == nil || Date().timeIntervalSince(feedFetchedAt) > 1800,
              let newest = await recentPlays().first.map(PlaybackQueue.songKey), newest != taste, !isLoading
        else { return }
        isLoading = true
        defer { isLoading = false }
        await buildFeed()
    }

    public func refresh() async {
        await loadInitialFeed(force: true)
    }

    /// Returns the page load it started, so a caller without SwiftUI's observation (the Android
    /// bridge) can wait for it.
    @discardableResult
    public func loadMoreIfNeeded(currentItem: HomeFeedItem) -> Task<Void, Never>? {
        guard let currentIndex = items.firstIndex(where: { $0.id == currentItem.id }) else { return nil }
        let totalCount = items.count
        guard totalCount > 0 else { return nil }
        let triggerIndex = max(totalCount - Pagination.threshold, 0)
        guard currentIndex >= triggerIndex else { return nil }
        guard canLoadMore else {
            if loadedContinuationPages >= Pagination.maxPages {
                footerMessage = String(localized: "Showing the latest music recommendations for now.")
            }
            return nil
        }
        guard !isLoadingMore else { return nil }

        if let token = continuationToken,
           let lastTime = lastPaginationTriggerAt, lastPaginationTriggerToken == token, Date().timeIntervalSince(lastTime) < Pagination.cooldown
        {
            return nil
        }

        lastPaginationTriggerAt = Date()
        lastPaginationTriggerToken = continuationToken

        return Task {
            await loadMore()
        }
    }

    private func loadInitialFeed(force: Bool) async {
        if isLoading {
            return
        }
        if didLoadInitialFeed, !force {
            return
        }

        if !force, let cache = await HomeFeedCache.load(), Date().timeIntervalSince(cache.timestamp) < 21600,
           cache.region == resolvedMusicRegionCode(),
           cache.language == Bundle.main.preferredLocalizations.first,
           cache.signedIn == (OAuthTokenStorage.load() != nil)
        {
            moreLike = cache.moreLike
            taste = cache.taste
            topSongs = cache.topSongs
            trending = cache.trending
            items = cache.items
            continuationToken = cache.continuationToken
            loadedContinuationPages = cache.loadedContinuationPages
            seenItemKeys = cache.seenItemKeys
            feedFetchedAt = cache.timestamp
            isLoading = false
            didLoadInitialFeed = true
            return
        }

        isLoading = true
        errorMessage = nil
        if force {
            footerMessage = nil
            loadedContinuationPages = 0
            continuationToken = nil
            seenItemKeys.removeAll(keepingCapacity: true)
            topSongs.removeAll(keepingCapacity: true)
            trending.removeAll(keepingCapacity: true)
            moreLike = nil
            HomeFeedCache.clear()
        }

        defer {
            isLoading = false
            didLoadInitialFeed = true
        }
        await buildFeed()
    }

    private func buildFeed() async {
        // A stored token reaches the clients asynchronously at launch; without this the first feed can go out signed out.
        _ = await youtube.ensureAccessToken()

        var mergedItems: [HomeFeedItem] = []
        var latestError: Error?

        async let musicSectionsResult = fetchMusicSections()
        async let mainHomeResult = fetchMainHomeContinuation()
        async let topSongsResult = fetchTopSongs()
        async let trendingResult = fetchTrending()
        async let spotifyResult = fetchSpotifyHome()
        let plays = await recentPlays()
        picks.restart()
        async let listenerResult = picks.nextPage(plays: plays, leadsWithShelf: true)

        switch await musicSectionsResult {
        case let .success(musicSections):
            PerfLog.info("Home: music sections (signedIn=\(OAuthTokenStorage.load() != nil)): \(musicSections.prefix(6).map { "\($0.title) [\($0.items.count)]" }.joined(separator: " | "))")
            mergedItems.append(contentsOf: mapMusicSections(musicSections))
        case let .failure(error):
            PerfLog.error("Home: music sections load failed: \(error.localizedDescription)")
            latestError = error
        }

        switch await mainHomeResult {
        case let .success(homeContinuation):
            continuationToken = homeContinuation.continuationToken
            // Signed in, the main feed is the personal one, so it leads; signed out it is only a regional fallback.
            let mainItems = mapMainItems(homeContinuation.items)
            if OAuthTokenStorage.load() != nil { mergedItems.insert(contentsOf: mainItems, at: 0) } else { mergedItems.append(contentsOf: mainItems) }
        case let .failure(error):
            PerfLog.error("Home: main feed load failed: \(error.localizedDescription)")
            continuationToken = nil
            latestError = latestError ?? error
        }

        switch await topSongsResult {
        case let .success(songs):
            topSongs = songs.map(\.asHomeFeedItem)
        case let .failure(error):
            PerfLog.warning("Home: top songs chart failed: \(error.localizedDescription)")
        }

        var trendingItems: [HomeFeedItem] = []
        switch await trendingResult {
        case let .success(trends):
            trendingItems = trends.map(\.asHomeFeedItem)
        case let .failure(error):
            PerfLog.warning("Home: trending chart failed: \(error.localizedDescription)")
        }

        // Spotify's Home: signed in, its rows are the user's own and lead the feed; anonymously they
        // are the region's ("Trending songs") and join YouTube's trending chart, alternating.
        let (spotifySections, spotifySignedIn) = await spotifyResult
        let spotifyTracks = spotifySections.flatMap(\.tracks).map(HomeFeedItem.spotifyTrack)
        PerfLog.info("Home: Spotify (signedIn=\(spotifySignedIn)): \(spotifySections.map { "\($0.title) [\($0.tracks.count)]" }.joined(separator: " | "))")
        if spotifySignedIn {
            mergedItems.insert(contentsOf: spotifyTracks, at: 0)
        } else {
            trendingItems = Self.alternate(trendingItems, spotifyTracks)
        }
        // What they play leads. An account's own feed is theirs too and takes turns with it. Without the
        // account that service only has the region's, kept for people who have not played anything yet.
        let listener = await listenerResult
        if let listener {
            let youtubeSignedIn = OAuthTokenStorage.load() != nil
            let accounts = youtubeSignedIn ? mergedItems : spotifySignedIn ? spotifyTracks : []
            mergedItems = Self.alternate(Self.alternate(listener.songs, listener.playlists), accounts)
            if !youtubeSignedIn { continuationToken = Pagination.listenerToken }
        }

        // Offline while showing a feed: keep it.
        if mergedItems.isEmpty, !items.isEmpty { return }

        moreLike = listener?.like
        taste = listener == nil ? nil : plays.first.map(PlaybackQueue.songKey)
        loadedContinuationPages = 0
        trending = trendingItems

        let hasItems = mergeItems(mergedItems, replacing: true)

        if !hasItems {
            errorMessage = latestError?.localizedDescription ?? String(localized: "No music items were returned from Home.")
            footerMessage = nil
            return
        }

        if continuationToken == nil {
            footerMessage = String(localized: "No more Home pages are available right now.")
        }

        feedFetchedAt = Date()

        HomeFeedCache(
            topSongs: topSongs,
            trending: trending,
            items: items,
            continuationToken: continuationToken,
            loadedContinuationPages: loadedContinuationPages,
            seenItemKeys: seenItemKeys,
            timestamp: feedFetchedAt,
            moreLike: moreLike,
            taste: taste
        ).save()
    }

    /// Spotify's rows of songs, and whether they are the signed-in user's. A signed-in session that
    /// cannot load Home (no `sp_t` cookie) falls back to the anonymous one.
    private func fetchSpotifyHome() async -> ([SpotifyHomeSection], Bool) {
        let auth = spotify()
        let signedIn = auth !== SpotifyAuthService.anonymous
        do {
            return (try await SpotifyPathfinderClient(auth: auth).fetchHomeTrackSections(), signedIn)
        } catch {
            PerfLog.warning("Home: Spotify home failed (signedIn=\(signedIn)): \(error.localizedDescription)")
            guard signedIn else { return ([], false) }
            let sections = (try? await SpotifyPathfinderClient(auth: .anonymous).fetchHomeTrackSections()) ?? []
            return (sections, false)
        }
    }

    private static func alternate(_ first: [HomeFeedItem], _ second: [HomeFeedItem]) -> [HomeFeedItem] {
        var merged: [HomeFeedItem] = []
        for index in 0 ..< max(first.count, second.count) {
            if index < first.count { merged.append(first[index]) }
            if index < second.count { merged.append(second[index]) }
        }
        return merged
    }

    private func fetchMusicSections() async -> Result<[YouTubeMusicSection], Error> {
        do {
            let sections = try await youtube.music.getHome()
            return .success(sections)
        } catch {
            return .failure(error)
        }
    }

    private func fetchMainHomeContinuation() async -> Result<YouTubeContinuation<YouTubeItem>, Error> {
        do {
            let continuation = try await youtube.main.getHome()
            return .success(continuation)
        } catch {
            return .failure(error)
        }
    }

    private func fetchTopSongs() async -> Result<[YouTubeChartItem], Error> {
        do {
            let songs = try await youtube.charts.getTopSongs(country: resolvedMusicRegionCode())
            return .success(songs)
        } catch {
            return .failure(error)
        }
    }

    private func fetchTrending() async -> Result<[YouTubeChartItem], Error> {
        do {
            let items = try await youtube.charts.getTrending(country: resolvedMusicRegionCode())
            return .success(items)
        } catch {
            return .failure(error)
        }
    }

    private func loadMore() async {
        guard let token = continuationToken, !token.isEmpty else {
            footerMessage = String(localized: "You're all caught up.")
            return
        }
        guard loadedContinuationPages < Pagination.maxPages else {
            footerMessage = String(localized: "Showing the latest music recommendations for now.")
            return
        }

        isLoadingMore = true
        defer { isLoadingMore = false }

        do {
            let incoming: [HomeFeedItem]
            if token == Pagination.listenerToken {
                let page = await picks.nextPage(plays: recentPlays(), leadsWithShelf: false)
                incoming = Self.alternate(page?.songs ?? [], page?.playlists ?? [])
                if page == nil { continuationToken = nil }
            } else {
                let continuation = try await youtube.main.getHome()
                continuationToken = continuation.continuationToken
                incoming = mapMainItems(continuation.items)
            }
            loadedContinuationPages += 1

            let appended = mergeItems(incoming, replacing: false)
            if !appended, continuationToken == nil {
                footerMessage = String(localized: "You're all caught up.")
            }

            if loadedContinuationPages >= Pagination.maxPages {
                footerMessage = String(localized: "Showing the latest music recommendations for now.")
            }

            HomeFeedCache(
                topSongs: topSongs,
                trending: trending,
                items: items,
                continuationToken: continuationToken,
                loadedContinuationPages: loadedContinuationPages,
                seenItemKeys: seenItemKeys,
                timestamp: feedFetchedAt,
                moreLike: moreLike,
                taste: taste
            ).save()
        } catch {
            PerfLog.warning("Home: load more failed: \(error.localizedDescription)")
            continuationToken = nil
            if items.isEmpty {
                errorMessage = error.localizedDescription
            } else {
                footerMessage = String(localized: "Unable to load more Home items right now.")
            }
        }
    }

    private func mapMusicSections(_ sections: [YouTubeMusicSection]) -> [HomeFeedItem] {
        sections.flatMap(\.items).compactMap { item in
            switch item {
            case let .song(song):
                .musicSong(song)
            case let .album(album):
                .musicAlbum(album)
            case let .artist(artist):
                .musicArtist(artist)
            case let .playlist(playlist):
                .musicPlaylist(playlist)
            }
        }
    }

    private func mapMainItems(_ sourceItems: [YouTubeItem]) -> [HomeFeedItem] {
        sourceItems
            .filter { shouldKeepMusicHomeItem($0) }
            .map { HomeFeedItem.main($0) }
    }

    @discardableResult
    private func mergeItems(_ incomingItems: [HomeFeedItem], replacing: Bool) -> Bool {
        // Built locally and assigned once: `items.didSet` re-maps the whole feed, so appending
        // one at a time re-normalised every title once per new item.
        var merged = replacing ? [] : items
        if replacing {
            seenItemKeys.removeAll(keepingCapacity: true)
        }

        let countBefore = merged.count
        for item in incomingItems where seenItemKeys.insert(item.stableKey).inserted {
            merged.append(item)
        }

        items = merged
        return merged.count > countBefore
    }
}

public enum HomeFeedItem: Identifiable, Codable, Sendable {
    case musicSong(YouTubeMusicSong)
    case musicAlbum(YouTubeMusicAlbum)
    case musicArtist(YouTubeMusicArtist)
    case musicPlaylist(YouTubeMusicPlaylist)
    case main(YouTubeItem)
    case spotifyTrack(SpotifyTrack)

    public var id: String {
        stableKey
    }

    public var stableKey: String {
        switch self {
        case let .musicSong(song):
            "media:\(song.videoId)"
        case let .musicAlbum(album):
            "album:\(album.id)"
        case let .musicArtist(artist):
            "artist:\(artist.id)"
        case let .musicPlaylist(playlist):
            "playlist:\(playlist.id)"
        case let .spotifyTrack(track):
            "spotify:\(track.id)"
        case let .main(item):
            switch item {
            case let .video(video):
                "media:\(video.id)"
            case let .song(song):
                "media:\(song.videoId)"
            case let .playlist(playlist):
                "playlist:\(playlist.id)"
            case let .channel(channel):
                "channel:\(channel.id)"
            case let .shelf(shelf):
                "shelf:\(shelf.title.lowercased())"
            }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type, payload
    }

    private enum ItemType: String, Codable {
        case musicSong, musicAlbum, musicArtist, musicPlaylist, main, spotifyTrack
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .musicSong(song):
            try container.encode(ItemType.musicSong, forKey: .type)
            try container.encode(song, forKey: .payload)
        case let .musicAlbum(album):
            try container.encode(ItemType.musicAlbum, forKey: .type)
            try container.encode(album, forKey: .payload)
        case let .musicArtist(artist):
            try container.encode(ItemType.musicArtist, forKey: .type)
            try container.encode(artist, forKey: .payload)
        case let .musicPlaylist(playlist):
            try container.encode(ItemType.musicPlaylist, forKey: .type)
            try container.encode(playlist, forKey: .payload)
        case let .main(item):
            try container.encode(ItemType.main, forKey: .type)
            try container.encode(item, forKey: .payload)
        case let .spotifyTrack(track):
            try container.encode(ItemType.spotifyTrack, forKey: .type)
            try container.encode(track, forKey: .payload)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(ItemType.self, forKey: .type)
        switch type {
        case .musicSong:
            self = try .musicSong(container.decode(YouTubeMusicSong.self, forKey: .payload))
        case .musicAlbum:
            self = try .musicAlbum(container.decode(YouTubeMusicAlbum.self, forKey: .payload))
        case .musicArtist:
            self = try .musicArtist(container.decode(YouTubeMusicArtist.self, forKey: .payload))
        case .musicPlaylist:
            self = try .musicPlaylist(container.decode(YouTubeMusicPlaylist.self, forKey: .payload))
        case .main:
            self = try .main(container.decode(YouTubeItem.self, forKey: .payload))
        case .spotifyTrack:
            self = try .spotifyTrack(container.decode(SpotifyTrack.self, forKey: .payload))
        }
    }
}

public struct HomeFeedDisplayItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let symbolName: String
    public let artworkURL: URL?
    public let duration: String?
    public var isExplicit = false

    public static func == (lhs: HomeFeedDisplayItem, rhs: HomeFeedDisplayItem) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title && lhs.subtitle == rhs.subtitle
    }
}

public struct HomeFeedItemWithDisplay: Identifiable, Equatable, Sendable {
    public let item: HomeFeedItem
    public let display: HomeFeedDisplayItem
    public init(item: HomeFeedItem, display: HomeFeedDisplayItem) {
        self.item = item
        self.display = display
    }

    public var id: String {
        item.id
    }

    public static func == (lhs: HomeFeedItemWithDisplay, rhs: HomeFeedItemWithDisplay) -> Bool {
        lhs.display == rhs.display
    }
}

extension HomeFeedItem {
    /// YouTube's id for a playlist; nil for everything else.
    public var playlistID: String? {
        switch self {
        case let .musicPlaylist(playlist): playlist.id
        case let .main(.playlist(playlist)): playlist.id
        default: nil
        }
    }

    public var album: YouTubeMusicAlbum? {
        if case let .musicAlbum(album) = self { album } else { nil }
    }

    public func displayItem() -> HomeFeedDisplayItem {
        let title: String
        let subtitle: String
        let symbolName: String
        let artworkURL: URL?
        var formattedDuration: String?

        switch self {
        case let .musicSong(song):
            title = normalizedMusicDisplayTitle(song.title, artist: song.artistsDisplay)
            let album = song.album ?? String(localized: "Single")
            subtitle = "\(normalizedMusicDisplayArtist(song.artistsDisplay, title: song.title)) • \(album)"
            symbolName = "music.note"
            artworkURL = song.thumbnailURL
            formattedDuration = song.duration.map { Self.formatDuration($0) }

        case let .musicAlbum(album):
            title = normalizedMusicDisplayTitle(album.title, artist: album.artist)
            let artist = album.artist ?? String(localized: "Album")
            if let year = album.year, !year.isEmpty {
                subtitle = "\(artist) • \(year)"
            } else {
                subtitle = artist
            }
            symbolName = "square.stack.fill"
            artworkURL = album.thumbnailURL
            formattedDuration = nil

        case let .musicArtist(artist):
            title = normalizedMusicDisplayTitle(artist.name)
            subtitle = artist.subscriberCount ?? String(localized: "Artist")
            symbolName = "person.crop.square"
            artworkURL = artist.thumbnailURL
            formattedDuration = nil

        case let .musicPlaylist(playlist):
            title = normalizedMusicDisplayTitle(playlist.title, artist: playlist.author)
            let author = playlist.author ?? String(localized: "Playlist")
            if let count = playlist.count, !count.isEmpty {
                subtitle = "\(author) • \(count)"
            } else {
                subtitle = author
            }
            symbolName = "music.note.list"
            artworkURL = playlist.thumbnailURL
            formattedDuration = nil

        case let .spotifyTrack(track):
            let artist = track.artists.map(\.name).joined(separator: ", ")
            title = normalizedMusicDisplayTitle(track.name, artist: artist)
            subtitle = "\(normalizedMusicDisplayArtist(artist, title: track.name)) • \(track.album?.name ?? String(localized: "Single"))"
            symbolName = "music.note"
            artworkURL = track.album?.images.first?.url
            formattedDuration = track.durationMS > 0 ? Self.formatDuration(Double(track.durationMS) / 1000) : nil

        case let .main(sourceItem):
            switch sourceItem {
            case let .video(video):
                title = normalizedMusicDisplayTitle(video.title, artist: video.author)
                subtitle = normalizedMusicDisplayArtist(video.author, title: video.title)
                symbolName = "play.rectangle.fill"
                artworkURL = video.thumbnailURL.flatMap { URL(string: $0) }
                if let secs = Double(video.lengthInSeconds) {
                    formattedDuration = Self.formatDuration(secs)
                } else {
                    formattedDuration = nil
                }

            case let .song(song):
                title = normalizedMusicDisplayTitle(song.title, artist: song.artistsDisplay)
                let album = song.album ?? String(localized: "Single")
                subtitle = "\(normalizedMusicDisplayArtist(song.artistsDisplay, title: song.title)) • \(album)"
                symbolName = "music.note"
                artworkURL = song.thumbnailURL
                formattedDuration = song.duration.map { Self.formatDuration($0) }

            case let .playlist(playlist):
                title = normalizedMusicDisplayTitle(playlist.title, artist: playlist.author)
                subtitle = playlist.author ?? String(localized: "Playlist")
                symbolName = "music.note.list"
                artworkURL = playlist.thumbnailURL
                formattedDuration = nil

            case let .channel(channel):
                title = normalizedMusicDisplayTitle(channel.title)
                subtitle = channel.subscriberCount ?? String(localized: "Channel")
                symbolName = "person.crop.circle"
                artworkURL = channel.thumbnailURL
                formattedDuration = nil

            case let .shelf(shelf):
                title = normalizedMusicDisplayTitle(shelf.title)
                subtitle = shelf.items.count == 1 ? String(localized: "1 item") : String(localized: "\(shelf.items.count) items")
                symbolName = "square.grid.2x2.fill"
                artworkURL = nil
                formattedDuration = nil
            }
        }

        return HomeFeedDisplayItem(
            id: stableKey,
            title: title,
            subtitle: subtitle,
            symbolName: symbolName,
            artworkURL: artworkURL,
            duration: formattedDuration,
            isExplicit: isExplicitSong
        )
    }

    /// The flag the song carries; albums, artists and playlists are not labelled.
    private var isExplicitSong: Bool {
        if case let .musicSong(song) = self { return song.isExplicit }
        if case let .main(.song(song)) = self { return song.isExplicit }
        if case let .spotifyTrack(track) = self { return track.isExplicit ?? false }
        return false
    }

    private static func formatDuration(_ seconds: TimeInterval) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return "\(mins):\(String(format: "%02d", secs))"
    }
}

extension YouTubeChartItem {
    public var asHomeFeedItem: HomeFeedItem {
        let song = YouTubeMusicSong(
            id: id,
            title: title,
            artists: [subtitle],
            album: nil,
            duration: nil,
            thumbnailURL: thumbnailURL,
            videoId: id,
            isExplicit: false
        )
        return .musicSong(song)
    }
}

/// Whether a YouTube home-feed entry is music rather than a podcast, trailer or interview.
private nonisolated func shouldKeepMusicHomeItem(_ item: YouTubeItem) -> Bool {
    switch item {
    case .song:
        true
    case let .video(video):
        isLikelyMusicMetadata(title: video.title, secondaryText: video.author)
    case let .channel(channel):
        isLikelyArtistChannelName(channel.title)
    case let .playlist(playlist):
        isLikelyMusicMetadata(title: playlist.title, secondaryText: playlist.author)
    case let .shelf(shelf):
        isLikelyMusicMetadata(title: shelf.title, secondaryText: nil)
    }
}
