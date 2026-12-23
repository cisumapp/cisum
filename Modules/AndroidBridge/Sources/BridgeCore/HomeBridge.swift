import Foundation
import HomeCore
import SpotifySDK
import YouTubeSDK

/// `home.*`: the Home feed, run by the same `HomeViewModel` iOS uses (charts, YouTube Music
/// sections, the main feed, its cache and paging). Kotlin only draws what comes back.
///
/// Every op awaits its work and replies with the whole state, so Kotlin needs no push channel:
/// `home.loadMore` waits for the page the view model started.
extension Bridge {
    @MainActor static let home = makeHome()

    // A function, as `makeStation`: the compiler rejects an actor call inside a main-actor default value.
    @MainActor private static func makeHome() -> HomeViewModel {
        HomeViewModel(
            youtube: .shared,
            spotify: { SpotifySession.auth() ?? .anonymous },
            recentPlays: { (try? await listeningHistory.get().recentPlays(limit: 200, minimumSeconds: 30)) ?? [] }
        )
    }

    /// What a row needs to be drawn and tapped. `play` is set for songs and videos; other kinds
    /// open by `kind` and `id` (album, artist, playlist, channel, shelf). A Spotify song's `play`
    /// has `sourceID` "spotify" and its Spotify id in `videoId`: the player resolves it to a stream.
    struct HomeEntry: Encodable {
        struct Play: Encodable {
            let videoId: String
            let title: String
            let artist: String
            let artworkURL: String?
            let durationSeconds: Double?
            let isVideo: Bool
            var sourceID: String?
        }

        let key: String
        let kind: String
        let id: String
        let title: String
        let subtitle: String
        let artworkURL: String?
        let duration: String?
        let isExplicit: Bool
        let play: Play?

        init(_ wrapped: HomeFeedItemWithDisplay) {
            let d = wrapped.display
            key = d.id
            let parts = d.id.split(separator: ":", maxSplits: 1)
            kind = String(parts.first ?? "")
            id = parts.count > 1 ? String(parts[1]) : ""
            title = d.title
            subtitle = d.subtitle
            artworkURL = d.artworkURL?.absoluteString
            duration = d.duration
            isExplicit = d.isExplicit
            // As HomeView.playItem builds its PlayableRef: raw title, artists joined.
            func song(_ s: YouTubeMusicSong) -> Play {
                Play(videoId: s.videoId, title: s.title, artist: s.artists.joined(separator: ", "),
                     artworkURL: s.thumbnailURL?.absoluteString, durationSeconds: s.duration, isVideo: false)
            }
            switch wrapped.item {
            case let .musicSong(s), let .main(.song(s)): play = song(s)
            case let .main(.video(v)):
                play = Play(videoId: v.id, title: v.title, artist: v.author, artworkURL: v.thumbnailURL,
                            durationSeconds: Double(v.lengthInSeconds), isVideo: true)
            case let .spotifyTrack(t):
                play = Play(videoId: t.id, title: t.name, artist: t.artists.map(\.name).joined(separator: ", "),
                            artworkURL: t.album?.images.first?.url.absoluteString,
                            durationSeconds: t.durationMS > 0 ? Double(t.durationMS) / 1000 : nil, isVideo: false, sourceID: "spotify")
            default: play = nil
            }
        }
    }

    struct HomeState: Encodable {
        let moreLikeTitle: String?
        let moreLike: [HomeEntry]
        let topSongs: [HomeEntry]
        let trending: [HomeEntry]
        let items: [HomeEntry]
        let isLoading: Bool
        let isLoadingMore: Bool
        let errorMessage: String?
        let footerMessage: String?
        let canLoadMore: Bool
    }

    static func homeCall(_ op: String, _ args: [String: String]) async throws -> String {
        try encode(try await run(op, args))
    }

    @MainActor private static func run(_ op: String, _ args: [String: String]) async throws -> HomeState {
        let vm = home
        switch op {
        case "load": await vm.loadIfNeeded()
        case "freshen": await vm.freshen()
        case "refresh": await vm.refresh()
        case "loadMore":
            guard let key = args["key"], let item = vm.items.first(where: { $0.stableKey == key }) else {
                throw Failure("home.loadMore: unknown 'key'")
            }
            await vm.loadMoreIfNeeded(currentItem: item)?.value
        case "state": break
        default: throw Failure("unknown method 'home.\(op)'")
        }
        return HomeState(
            moreLikeTitle: vm.moreLike?.title,
            moreLike: vm.moreLikeWithDisplay.map(HomeEntry.init),
            topSongs: vm.topSongsWithDisplay.map(HomeEntry.init),
            trending: vm.trendingWithDisplay.map(HomeEntry.init),
            items: vm.displayItems.map(HomeEntry.init),
            isLoading: vm.isLoading, isLoadingMore: vm.isLoadingMore,
            errorMessage: vm.errorMessage, footerMessage: vm.footerMessage,
            canLoadMore: vm.canLoadMore
        )
    }
}
