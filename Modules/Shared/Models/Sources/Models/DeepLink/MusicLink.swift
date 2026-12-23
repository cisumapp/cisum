import Foundation

/// A song, playlist or album on Spotify, YouTube, YouTube Music or Apple Music, read from its share
/// link. `SearchCore.LinkResolver` looks it up by id.
public struct MusicLink: Equatable, Sendable {
    public enum Kind: Sendable { case song, playlist, album }

    public let provider: MediaProvider
    public let kind: Kind
    public let id: String
    /// Apple Music's country, from the link: a song's id is only sure to exist in that store.
    public let storefront: String

    public init(provider: MediaProvider, kind: Kind, id: String, storefront: String = "us") {
        self.provider = provider
        self.kind = kind
        self.id = id
        self.storefront = storefront
    }

    /// The first link in shared text: apps share a bare link or a sentence with one in it.
    /// `cisum://open?url=…`, what the share extension opens the app with, gives the link it carries.
    public static func url(in text: String) -> URL? {
        guard let range = text.range(of: #"(https?://|cisum://|spotify:)\S+"#, options: [.regularExpression, .caseInsensitive]),
              let url = URL(string: String(text[range]))
        else { return nil }
        if url.scheme == "cisum", url.host == "open" {
            return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .first { $0.name == "url" }?.value.flatMap(self.url(in:))
        }
        return url
    }

    /// Whether `text` is a link cisum opens, its own or a music service's.
    public static func opens(_ text: String) -> Bool {
        guard let url = url(in: text) else { return false }
        return CisumLink.parse(url) != nil || parse(url) != nil || isShort(url)
    }

    /// Spotify's short share links, which only say what they are by redirecting.
    public static func isShort(_ url: URL) -> Bool {
        ["spotify.link", "spotify.app.link"].contains(url.host?.lowercased())
    }

    public static func parse(_ url: URL) -> MusicLink? {
        if url.scheme?.lowercased() == "spotify" {
            // spotify:track:<id>
            let parts = url.absoluteString.split(separator: ":").map(String.init)
            return parts.count >= 3 ? spotify(parts[1], parts[2]) : nil
        }
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              var host = url.host?.lowercased()
        else { return nil }
        for prefix in ["www.", "m."] where host.hasPrefix(prefix) { host.removeFirst(prefix.count) }
        let path = url.pathComponents.filter { $0 != "/" }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func query(_ name: String) -> String? { items.first { $0.name == name }?.value }

        switch host {
        case "open.spotify.com":
            // /track/<id>, or /intl-de/track/<id>
            guard path.count >= 2 else { return nil }
            return spotify(path[path.count - 2], path[path.count - 1])
        case "youtu.be":
            return path.first.flatMap { make(.youtube, .song, $0) }
        case "youtube.com", "music.youtube.com":
            let provider: MediaProvider = host.hasPrefix("music") ? .youtubeMusic : .youtube
            switch path.first {
            case "watch": return query("v").flatMap { make(provider, .song, $0) }
            case "playlist": return query("list").flatMap { make(provider, .playlist, $0) }
            case "shorts", "live": return path.count > 1 ? make(provider, .song, path[1]) : nil
            default: return nil
            }
        case "music.apple.com", "geo.music.apple.com":
            // /us/album/<name>/<album id>?i=<song id>, /us/song/<name>/<id>, /us/playlist/<name>/pl.<id>
            guard let country = path.first, country.count == 2, path.count >= 3, let last = path.last else { return nil }
            if path[1] == "album", let song = query("i") { return make(.appleMusic, .song, song, country) }
            let kinds: [String: Kind] = ["song": .song, "album": .album, "playlist": .playlist]
            return kinds[path[1]].flatMap { make(.appleMusic, $0, last, country) }
        default:
            return nil
        }
    }

    private static func spotify(_ kind: String, _ id: String) -> MusicLink? {
        let kinds: [String: Kind] = ["track": .song, "playlist": .playlist, "album": .album]
        return kinds[kind].flatMap { make(.spotify, $0, id) }
    }

    /// Links are untrusted, and ids go into request paths.
    private static func make(_ provider: MediaProvider, _ kind: Kind, _ id: String, _ storefront: String = "us") -> MusicLink? {
        guard id.range(of: #"^[A-Za-z0-9._-]{1,128}$"#, options: .regularExpression) != nil, !id.contains("..") else { return nil }
        return MusicLink(provider: provider, kind: kind, id: id, storefront: storefront.lowercased())
    }
}
