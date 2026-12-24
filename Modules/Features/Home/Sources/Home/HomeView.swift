import Aesthetics
import Albums
import Catalog
import HomeCore
import Library
import Models
import Player
import Playlists
import Rechords
import SpotifySDK
import SwiftData
import SwiftUI
import Tracks
import Utilities
import YouTubeSDK

public struct HomeView: View {
    @Environment(\.router) private var router
    @State private var viewModel: HomeViewModel

    @Environment(\.playbackCommands) private var playbackCommands
    @Environment(\.searchViewModel) private var searchViewModel
    @Environment(\.catalog) private var catalog
    @Environment(\.modelContext) private var modelContext
    @Environment(\.importDownloadManager) private var importDownloadManager
    @Environment(PlayerPresentationController.self) private var playerPresentationController

    /// Capped: only the newest 15 distinct tracks are shown, and an unbounded query re-read every
    /// play ever recorded each time one was saved.
    // ponytail: 200 rows; a listener looping under 15 tracks for 200 plays sees a shorter shelf.
    @Query(HomeView.recentHistoryDescriptor) private var recentHistory: [ListeningHistoryEntry]

    private static var recentHistoryDescriptor: FetchDescriptor<ListeningHistoryEntry> {
        var descriptor = FetchDescriptor<ListeningHistoryEntry>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 200
        return descriptor
    }

    @State private var scrollOffset: CGFloat = 0
    @State private var showRechords = false
    @AppStorage(musicRegionOverrideKey) private var regionOverride = ""

    @State private var uniqueHistoryItemsWithDisplay: [HomeFeedItemWithDisplay] = []

    private func updateUniqueHistoryItems() {
        var seenMediaIDs = Set<String>()
        uniqueHistoryItemsWithDisplay = recentHistory
            .filter { entry in
                seenMediaIDs.insert(entry.mediaID).inserted
            }
            .prefix(15)
            .map { entry in
                let item = entry.asHomeFeedItem
                return .init(item: item, display: item.displayItem())
            }
    }

    init(viewModel: HomeViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    public var body: some View {
        #if os(iOS)
        NavigationBarView(title: String(localized: "Home"), scrollOffset: $scrollOffset) {
            content
        }
        #elseif os(macOS)
        // `NavigationBarView` supplies the ScrollView on iOS. There is no nav bar on macOS,
        // so `content` needs its own or the sections overflow the window and are clipped.
        ScrollView {
            content
                .contentMargins(.top, 8)
        }
        #endif
    }

    var content: some View {
        LazyVStack(alignment: .leading, spacing: 24) {
            #if os(macOS)
            Text(String(localized: "Home"))
                .font(.system(size: 30, weight: .bold))
                .padding(.horizontal, ResponsiveLayout.pageMargin())
            #endif

            if let errorMessage = viewModel.errorMessage, viewModel.items.isEmpty {
                ContentUnavailableView(
                    "Unable to Load Home",
                    systemImage: "wifi.exclamationmark",
                    description: Text(errorMessage)
                )
                .foregroundStyle(.primary)

                Button("Retry") {
                    Task {
                        await viewModel.refresh()
                    }
                }
                .buttonStyle(.cisumProminent)
                .frame(maxWidth: .infinity)
            }

            #if os(macOS)
            if viewModel.recommended.count > Self.topPickCount {
                MacTopPicks(items: Array(viewModel.recommended.prefix(Self.topPickCount)), onPlay: playItem)
            }
            #endif

            // Hidden until Rechords is finished.
            // RechordsBanner { showRechords = true }

            // Horizontal Sections
            if !uniqueHistoryItemsWithDisplay.isEmpty {
                HorizontalTrackSection(title: String(localized: "Jump Back In"), items: uniqueHistoryItemsWithDisplay, onPlay: playItem)
            }

            if let moreLike = viewModel.moreLike {
                HorizontalTrackSection(title: moreLike.title, items: viewModel.moreLikeWithDisplay, onPlay: playItem)
            }

            if !viewModel.topSongsWithDisplay.isEmpty {
                HorizontalTrackSection(title: String(localized: "Top Songs"), items: viewModel.topSongsWithDisplay, onPlay: playItem)
            }

            if !viewModel.trendingWithDisplay.isEmpty {
                HorizontalTrackSection(title: String(localized: "Trending"), items: viewModel.trendingWithDisplay, onPlay: playItem)
            }

            cardShelf(String(localized: "Playlists"), viewModel.playlists, card: playlistCard)
            cardShelf(String(localized: "Albums"), viewModel.albums, card: albumCard)

            // Vertical generic recommendations
            if !recommended.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Recommended for You")
                        .font(.title2.bold())
                        .padding(.horizontal, ResponsiveLayout.pageMargin())

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                        ForEach(recommended) { wrapped in
                            Button {
                                playItem(wrapped.item)
                            } label: {
                                TrackCard(
                                    trackName: wrapped.display.title,
                                    artistName: wrapped.display.subtitle,
                                    duration: wrapped.display.duration ?? "",
                                    artworkURL: wrapped.display.artworkURL,
                                    artworkColor: .cisumAccent,
                                    isExplicit: wrapped.display.isExplicit
                                )
                            }
                            .buttonStyle(.cisumPlain)
                            .onAppear {
                                // The last card stands for the end of the feed, which may be playlists shown above.
                                let isLast = wrapped.id == recommended.last?.id
                                viewModel.loadMoreIfNeeded(currentItem: isLast ? viewModel.items.last ?? wrapped.item : wrapped.item)
                            }
                        }
                    }
                    .padding(.horizontal, ResponsiveLayout.pageMargin())
                }
            }

            // Below the sections, not above them: the feed arriving removes this, and above the
            // sections that pushed everything already on screen up by the spinner's height.
            if viewModel.isLoading, viewModel.items.isEmpty {
                ProgressView("Loading Home Feed...")
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 16)
                    .tint(.primary)
            }

            if viewModel.isLoadingMore {
                ProgressView("Loading More...")
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
                    .tint(.primary)
            }

            if let footerMessage = viewModel.footerMessage, !viewModel.items.isEmpty {
                Text(footerMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 6)
            }
        }
        #if os(iOS)
        // Clears the floating mini player, which sits over the content on iOS. The macOS
        // transport lives in the band above the content, so nothing floats here.
        .padding(.bottom, 120)
        #endif
        .padding(.top, 16)
        .task {
            updateUniqueHistoryItems()
            await viewModel.loadIfNeeded()
            await viewModel.freshen()
        }
        // The newest entry, not the count: the count stops changing once the query is at its cap.
        .onChange(of: regionOverride) {
            Task { await viewModel.refresh() } // Top Songs and Trending follow Discover's region
        }
        .onChange(of: recentHistory.first?.persistentModelID) { _, _ in
            updateUniqueHistoryItems()
        }
        .pullToRefresh(scrollOffset: scrollOffset) {
            await viewModel.refresh()
        }
        .sheet(isPresented: $showRechords) {
            RechordsScreen()
        }
    }

    #if os(macOS)
    /// The first few recommendations lead the page as big cards; the grid below holds the rest.
    private static let topPickCount = 3
    private var recommended: [HomeFeedItemWithDisplay] {
        viewModel.recommended.count > Self.topPickCount ? Array(viewModel.recommended.dropFirst(Self.topPickCount)) : viewModel.recommended
    }
    #else
    private var recommended: [HomeFeedItemWithDisplay] { viewModel.recommended }
    #endif

    @ViewBuilder
    private func cardShelf(_ title: String, _ items: [HomeFeedItemWithDisplay], card: @escaping (HomeFeedItemWithDisplay) -> some View) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(.title2.bold())
                    .padding(.horizontal, ResponsiveLayout.pageMargin())

                // No margin: each card carries its own, for the covers fanned behind a playlist's.
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(items) { card($0) }
                    }
                }
                .scrollClipDisabled()
            }
        }
    }

    /// Opens in place like an artist page's albums.
    @ViewBuilder
    private func albumCard(_ wrapped: HomeFeedItemWithDisplay) -> some View {
        if let album = wrapped.item.album {
            AlbumCard(remote: RemoteAlbum(
                title: wrapped.display.title, artist: album.artist, year: album.year,
                artworkURL: album.thumbnailURL, sourceID: album.id,
                loadTracks: { [catalog] in
                    await catalog?.albumTracks(CatalogAlbum(title: album.title, artworkURL: album.thumbnailURL, youtubeBrowseID: album.id)) ?? []
                }
            ), songSized: true)
        }
    }

    /// Opens in place like Search's: the tracks load then, and nothing is saved unless asked.
    @ViewBuilder
    private func playlistCard(_ wrapped: HomeFeedItemWithDisplay) -> some View {
        if let id = wrapped.item.playlistID {
            let title = wrapped.display.title
            PlaylistCard(remote: RemotePlaylist(
                title: title, owner: wrapped.display.subtitle, artworkURL: wrapped.display.artworkURL,
                source: .youtubeMusic, sourceID: id,
                loadTracks: { [catalog] in
                    await (catalog?.playlistTracks(youtubeBrowseID: id) ?? []).map(\.incoming)
                },
                onAddToLibrary: { [importDownloadManager, router] in
                    let ref = ImportablePlaylistRef(id: id, title: title)
                    if let saved = await importDownloadManager?.importAndWait(provider: .youtube, playlistRef: ref) {
                        router.navigate(to: .playlist(id: saved))
                    }
                }
            ), songSized: true)
        }
    }

    private func playItem(_ item: HomeFeedItem) {
        switch item {
        case let .musicSong(song):
            searchViewModel?.recordSuccessfulPlayFromCurrentQuery()
            playbackCommands?.load(
                PlayableRef.youtubeMusic(
                    videoID: song.videoId,
                    title: song.title,
                    artist: song.artists.joined(separator: ", "),
                    artworkURL: song.thumbnailURL,
                    durationSeconds: song.duration
                ),
                preserveQueue: false
            )
            playerPresentationController.expand()
        case let .main(.song(song)):
            searchViewModel?.recordSuccessfulPlayFromCurrentQuery()
            playbackCommands?.load(
                PlayableRef.youtubeMusic(
                    videoID: song.videoId,
                    title: song.title,
                    artist: song.artists.joined(separator: ", "),
                    artworkURL: song.thumbnailURL,
                    durationSeconds: song.duration
                ),
                preserveQueue: false
            )
            playerPresentationController.expand()
        case let .main(.video(video)):
            searchViewModel?.recordSuccessfulPlayFromCurrentQuery()
            playbackCommands?.load(
                PlayableRef.youtubeVideo(
                    videoID: video.id,
                    title: video.title,
                    artist: video.author,
                    artworkURL: video.thumbnailURL.flatMap(URL.init(string:)),
                    durationSeconds: TimeInterval(video.lengthInSeconds)
                ),
                preserveQueue: false
            )
            playerPresentationController.expand()
        case let .spotifyTrack(track):
            // Played like a tapped Spotify search result: the player resolves it to a stream.
            searchViewModel?.recordSuccessfulPlayFromCurrentQuery()
            playbackCommands?.load(
                PlayableRef(
                    songID: nil,
                    sourceID: "spotify",
                    sourceTrackID: track.id,
                    title: track.name,
                    artist: track.artists.map(\.name).joined(separator: ", "),
                    artworkURL: track.album?.images.first?.url,
                    durationSeconds: track.durationMS > 0 ? Double(track.durationMS) / 1000 : nil,
                    isrc: track.isrc,
                    album: track.album?.name
                ),
                preserveQueue: false
            )
            playerPresentationController.expand()
        case let .musicArtist(artist):
            // The page reads a saved artist, so it is added the first time, as from Search.
            let saved = Artist.findOrInsert(youtubeBrowseID: artist.id, name: artist.name, artworkURL: artist.thumbnailURL, in: modelContext)
            router.navigate(to: .artist(id: saved.artistID))
        default:
            break
        }
    }
}

// MARK: - Subviews & Extensions

private struct HorizontalTrackSection: View {
    let title: String
    let items: [HomeFeedItemWithDisplay]
    let onPlay: (HomeFeedItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())
                .lineLimit(1)
                .padding(.horizontal, ResponsiveLayout.pageMargin())

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { wrapped in
                        Button {
                            onPlay(wrapped.item)
                        } label: {
                            TrackCard(
                                trackName: wrapped.display.title,
                                artistName: wrapped.display.subtitle,
                                duration: wrapped.display.duration ?? "",
                                artworkURL: wrapped.display.artworkURL,
                                artworkColor: .cisumAccent,
                                isExplicit: wrapped.display.isExplicit
                            )
                        }
                        .buttonStyle(.cisumPlain)
                    }
                }
                .padding(.horizontal, ResponsiveLayout.pageMargin())
            }
        }
    }
}

#if os(macOS)
/// "Top Picks for You": a few large cards with the title laid over the artwork, as the desktop
/// design opens its Home.
private struct MacTopPicks: View {
    let items: [HomeFeedItemWithDisplay]
    let onPlay: (HomeFeedItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Top Picks for You"))
                .font(.title2.bold())
                .padding(.horizontal, ResponsiveLayout.pageMargin())

            HStack(spacing: 16) {
                ForEach(items) { wrapped in
                    Button { onPlay(wrapped.item) } label: {
                        ZStack(alignment: .bottomLeading) {
                            Color.white.opacity(0.08)
                            ArtworkImage(url: wrapped.display.artworkURL, size: 500)
                                .scaledToFill()
                            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(wrapped.display.title)
                                    .font(.system(size: 15, weight: .semibold))
                                    .lineLimit(1)
                                Text(wrapped.display.subtitle)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.white.opacity(0.75))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(.white)
                            .padding(14)
                        }
                        .aspectRatio(1.25, contentMode: .fit)
                        .frame(maxWidth: 340)
                        .clipShape(.rect(cornerRadius: 18, style: .continuous))
                        .contentShape(.rect(cornerRadius: 18))
                    }
                    .buttonStyle(.cisumPlain)
                }
            }
            .padding(.horizontal, ResponsiveLayout.pageMargin())
        }
    }
}
#endif

extension ListeningHistoryEntry {
    var asHomeFeedItem: HomeFeedItem {
        let song = YouTubeMusicSong(
            id: mediaID,
            title: title,
            artists: [artist],
            album: album,
            duration: nil,
            thumbnailURL: artworkURL.flatMap { URL(string: $0) },
            videoId: mediaID,
            isExplicit: false
        )
        return .musicSong(song)
    }
}
