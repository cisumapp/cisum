//
//  SongEndpoint.swift
//  PlaybackCore
//
//  A web address that is told what is playing, and what it is told. See docs/SONG_ENDPOINTS.md.
//

#if !os(Android)
import Foundation

/// What is playing, as sent to an endpoint.
public struct SongUpdate: Encodable, Equatable, Sendable {
    public enum Event: String, Encodable, Sendable { case playing, paused, stopped }

    public let event: Event
    public let title: String?
    public let artist: String?
    public let album: String?
    public let artworkURL: URL?
    /// Seconds.
    public let duration: Double?
    public let position: Double?

    public init(
        event: Event, title: String, artist: String, album: String? = nil,
        artworkURL: URL? = nil, duration: Double? = nil, position: Double = 0
    ) {
        self.event = event
        self.title = title
        self.artist = artist
        self.album = album
        // A file on this device means nothing to anyone else.
        self.artworkURL = artworkURL?.scheme == "https" ? artworkURL : nil
        self.duration = duration
        self.position = position
    }

    private init() {
        self.event = .stopped
        (self.title, self.artist, self.album, self.artworkURL, self.duration, self.position) = (nil, nil, nil, nil, nil, nil)
    }

    public static let stopped = SongUpdate()

    /// Whether an endpoint that was told this `elapsed` seconds ago already knows about `next`.
    func covers(_ next: SongUpdate, after elapsed: Double) -> Bool {
        guard (event, title, artist, album) == (next.event, next.title, next.artist, next.album),
              artworkURL == next.artworkURL,
              abs((duration ?? 0) - (next.duration ?? 0)) < 1
        else { return false }
        let expected = (position ?? 0) + (event == .playing ? elapsed : 0)
        return abs((next.position ?? 0) - expected) < 3
    }
}

/// A web address the listener added. Kept on the device and never sent to cisum's own servers.
public struct SongEndpoint: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let url: URL
    /// Sent as `Authorization: Bearer …` when the address needs one.
    public let key: String?
    public var isOn = true
    /// The one Discord message that is kept up to date, instead of a new one per song.
    var messageID: String?

    /// `nil` unless the text is a full https address. Without https, the key could be read on the way.
    public init?(address: String, key: String = "") {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: text.contains("://") ? text : "https://" + text),
              parts.scheme?.lowercased() == "https", parts.user == nil, parts.password == nil,
              let host = parts.host, host.contains("."), let url = parts.url
        else { return nil }
        self.init(url: url, key: key)
    }

    init(url: URL, key: String = "") {
        self.id = UUID()
        self.url = url
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        self.key = key.isEmpty ? nil : key
    }

    public var isDiscord: Bool {
        guard let host = url.host()?.lowercased() else { return false }
        return ["discord.com", "discordapp.com"].contains { host == $0 || host.hasSuffix("." + $0) }
            && url.path().contains("/webhooks/")
    }

    public var name: String { isDiscord ? "Discord" : url.host() ?? url.absoluteString }

    func request(for song: SongUpdate) throws -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard isDiscord else {
            if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
            request.httpBody = try JSONEncoder().encode(song)
            return request
        }
        if let messageID {
            request.httpMethod = "PATCH"
            request.url = url.appending(path: "messages/\(messageID)")
        } else {
            // Without `wait`, Discord doesn't say which message it made.
            request.url = url.appending(queryItems: [URLQueryItem(name: "wait", value: "true")])
        }
        request.httpBody = try JSONEncoder().encode(DiscordMessage(song))
        return request
    }
}

private struct DiscordMessage: Encodable {
    struct Embed: Encodable {
        struct Image: Encodable { let url: URL }
        struct Footer: Encodable { let text: String }
        let title: String
        let description: String?
        let thumbnail: Image?
        let footer: Footer
    }

    let embeds: [Embed]
    /// A song called "@everyone" must not ping anyone.
    let allowed_mentions = ["parse": [String]()]

    init(_ song: SongUpdate) {
        let state = switch song.event {
        case .playing: "Playing in cisum"
        case .paused: "Paused in cisum"
        case .stopped: "cisum"
        }
        self.embeds = [Embed(
            title: String((song.title ?? "Nothing playing").prefix(256)),
            description: song.artist.map { String($0.prefix(1000)) },
            thumbnail: song.artworkURL.map(Embed.Image.init),
            footer: .init(text: state)
        )]
    }
}
#endif
