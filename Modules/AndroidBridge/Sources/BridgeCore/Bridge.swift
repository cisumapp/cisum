import Foundation
import YouTubeSDK
import iTunesKit
import LyricsKit
import SpotifySDK

/// One entry point for every bridged call: a method name, string arguments, a JSON reply.
///
/// ponytail: one string-keyed dispatch instead of one JNI export per call. Adding a call is
/// one `case` here plus one Kotlin wrapper. Move to swift-java jextract if the API grows typed.
public enum Bridge {
    public struct Failure: Error, CustomStringConvertible {
        public let description: String
        init(_ d: String) { description = d }
    }

    // Not `YouTube.shared`: that facade is @MainActor, and on Android nothing drains the main
    // queue (no Looper integration), so any main-actor hop from a JNI thread hangs forever.
    /// YouTube Music, signed in when a YouTube account is connected (see YouTubeAuthBridge).
    static var music: YouTubeMusicClient { YouTubeSession.music }
    static let charts = YouTubeChartsClient()
    static let spotify = SpotifyPathfinderClient(auth: .headless())

    public static func call(_ method: String, _ args: [String: String]) async throws -> String {
        func arg(_ k: String) throws -> String {
            guard let v = args[k], !v.isEmpty else { throw Failure("\(method): missing '\(k)'") }
            return v
        }

        switch method {
        case "youtube.search":
            return try encode(try await music.search(try arg("query")))

        case "youtube.searchSongs":
            return try encode(try await music.searchSongs(try arg("query")))

        case "youtube.searchArtists":
            return try encode(try await music.searchArtists(try arg("query")))

        case "youtube.searchPlaylists":
            return try encode(try await music.searchPlaylists(try arg("query")))

        case "youtube.suggestions":
            return try encode(try await music.getSearchSuggestions(query: try arg("query")))

        // Charts: Discover and Home. kind = topSongs | topVideos | topArtists | trending.
        case "youtube.charts":
            let country = args["country"] ?? "US"
            let items: [YouTubeChartItem]
            switch try arg("kind") {
            case "topSongs": items = try await charts.getTopSongs(country: country)
            case "topVideos": items = try await charts.getTopVideos(country: country)
            case "topArtists": items = try await charts.getTopArtists(country: country)
            case "trending": items = try await charts.getTrending(country: country)
            case let kind: throw Failure("youtube.charts: unknown kind '\(kind)'")
            }
            return try encode(items)

        case "youtube.resolve":
            let info = try await YouTubeStreamResolver.shared.resolve(
                videoId: try arg("videoId"), preferAudio: args["preferAudio"] == "true")
            // Audio-only first. ExoPlayer starts a single audio file in one request; the HLS manifest
            // (preferredStreamURL, what AVPlayer wants) costs a master + variant + segment round trip
            // and carries video too. Measured on the emulator: 7.5 s from buffering to ready on HLS.
            let url = info.bestAdaptiveAudioURL ?? info.preferredStreamURL
            let playing = info.formats.first { $0.url != nil && $0.url == url }
            return try json([
                "videoId": info.video.id,
                "title": info.video.title,
                "channel": info.video.channelTitle,
                "duration": info.video.duration ?? 0,
                "url": url?.absoluteString ?? NSNull(),
                "hls": info.hlsURL?.absoluteString ?? NSNull(),
                "formats": info.formats.count,
                // The player's source line, "audio/mp4 · mp4a.40.2" on iOS: what is playing.
                "mimeType": playing.map { String($0.mimeType.prefix { $0 != ";" }) } ?? (url == info.hlsURL && url != nil ? "HLS" : NSNull()),
                "codec": playing.flatMap { $0.mimeType.split(separator: "\"").dropFirst().first.map(String.init) } ?? NSNull(),
            ] as [String: Any])

        // Session state every resolve needs (visitorData, signature timestamp): at launch, not on first tap.
        case "youtube.warmUp":
            await YouTubeStreamResolver.shared.warmUp()
            return "true"

        case "youtube.solveN":
            // Throttle-token solve; on Android this runs in SwiftJS's WebView.
            let solved = await YouTubeJSResolver.shared.solveN(playerID: try arg("playerID"), n: try arg("n"))
            return try json(["n": args["n"]!, "solved": solved as Any? ?? NSNull()] as [String: Any])

        case "itunes.search":
            return try encode(try await iTunesKit().searchSongs(term: try arg("term")))

        case "itunes.lookup":
            return try encode(try await SearchService().lookup(id: try arg("id")))

        case "lyrics.best":
            let record = try await LyricsKit.shared.bestLyrics(
                trackName: try arg("track"), artistName: try arg("artist"),
                albumName: args["album"] ?? "", durationInSeconds: Int(args["duration"] ?? "") ?? 0)
            return record.map { try? encode($0) }.flatMap { $0 } ?? "null"

        case "spotify.search":
            return try encode(try await SpotifySearchClient(pathfinder: spotify).search(try arg("query")))

        case "spotify.canvas":
            // By id, or by "title artist" — the way the app looks Canvas up for any song.
            var trackID = args["trackId"] ?? ""
            if trackID.isEmpty {
                let hits = try await SpotifySearchClient(pathfinder: spotify)
                    .search("\(try arg("title")) \(args["artist"] ?? "")", limit: 1)
                guard let id = hits.tracks?.items.first?.id else { return #"{"url":null}"# }
                trackID = id
            }
            let url = try await spotify.canvasURL(trackID: trackID)
            return try json(["trackId": trackID, "url": url?.absoluteString ?? NSNull()])

        case "search.federated":
            return try await federatedSearch(try arg("query"))

        case let m where m.hasPrefix("listen.") || m.hasPrefix("history.") || m.hasPrefix("search."):
            return try await historyCall(m, args)

        case let m where m.hasPrefix("catalog."):
            return try await catalogCall(m, args)
        case let m where m.hasPrefix("library."):
            return try await libraryCall(m, args)
        case let m where m.hasPrefix("link."):
            return try await linkCall(m, args)
        case let m where m.hasPrefix("home."):
            return try await homeCall(String(m.dropFirst("home.".count)), args)

        case let m where m.hasPrefix("spotify.session.") || m.hasPrefix("spotify.library."):
            return try await spotifyCall(String(m.dropFirst("spotify.".count)), args)

        case let m where m.hasPrefix("youtube.auth."):
            return try await youtubeAuthCall(String(m.dropFirst("youtube.auth.".count)), args)

        case let m where m.hasPrefix("match."):
            return try await matchCall(m, args)
        case "radio.next":
            return try await radioCall(args)
        case let m where m.hasPrefix("queue."):
            return try await queueCall(String(m.dropFirst("queue.".count)), args)

        default:
            throw Failure("unknown method '\(method)'")
        }
    }

    static func encode<T: Encodable>(_ value: T) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }

    static func json(_ object: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), as: UTF8.self)
    }
}
