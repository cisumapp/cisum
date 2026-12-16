import Aesthetics
import HomeCore
import Models
import Player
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
        NavigationBarView(title: "Home", scrollOffset: $scrollOffset) {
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
            Text("Home")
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
            if viewModel.displayItems.count > Self.topPickCount {
                MacTopPicks(items: Array(viewModel.displayItems.prefix(Self.topPickCount)), onPlay: playItem)
            }
            #endif

            // Hidden until Rechords is finished.
            // RechordsBanner { showRechords = true }

            // Horizontal Sections
            if !uniqueHistoryItemsWithDisplay.isEmpty {
                HorizontalTrackSection(title: "Jump Back In", items: uniqueHistoryItemsWithDisplay, onPlay: playItem)
            }

            if !viewModel.topSongsWithDisplay.isEmpty {
                HorizontalTrackSection(title: "Top Songs", items: viewModel.topSongsWithDisplay, onPlay: playItem)
            }

            if !viewModel.trendingWithDisplay.isEmpty {
                HorizontalTrackSection(title: "Trending", items: viewModel.trendingWithDisplay, onPlay: playItem)
            }

            // Vertical generic recommendations
            if !viewModel.items.isEmpty {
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
                                viewModel.loadMoreIfNeeded(currentItem: wrapped.item)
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
        viewModel.displayItems.count > Self.topPickCount ? Array(viewModel.displayItems.dropFirst(Self.topPickCount)) : viewModel.displayItems
    }
    #else
    private var recommended: [HomeFeedItemWithDisplay] { viewModel.displayItems }
    #endif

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
        case let .musicPlaylist(playlist):
            router.navigate(to: .playlist(id: playlist.id))
        case let .main(.playlist(playlist)):
            router.navigate(to: .playlist(id: playlist.id))
        case let .musicAlbum(album):
            router.navigate(to: .album(id: album.id))
        case let .musicArtist(artist):
            router.navigate(to: .artist(id: artist.id))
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
            Text("Top Picks for You")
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
