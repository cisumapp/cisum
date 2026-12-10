import AirbudsKit
import Foundation
import Security

/// Tunesimo (Airbuds) as a Rechords source. Opt-in: no token in the Keychain means no network call.
/// Sign-in is pluggable through AirbudsKit's `TokenStorage`; today it is a developer-pasted token.
public struct TunesimoSource: Sendable {
    public struct Result: Sendable {
        public let recap: RechordsRecap?
        public let joinedAt: Date?
    }

    public enum SourceError: Error, CustomStringConvertible {
        case http(Int)
        case graphQL([String])

        public var description: String {
            switch self {
            case let .http(code): code == 401 ? "token rejected (401), paste a fresh one" : "HTTP \(code)"
            case let .graphQL(messages): "graphQL: \(messages.joined(separator: "; "))"
            }
        }
    }

    private let storage: any TokenStorage
    private let endpoint = URL(string: "https://graph2.api.tunesimo.com/query")!

    // ponytail: own query because AirbudsKit's MeProfile query is stale against Tunesimo's current schema
    // (weeklyRecapAggregates now returns { items { … } }). Models still come from AirbudsKit.
    private static let query = """
    query LastWeeklyRecap { me { __typename id createdAt weeklyRecapAggregates(limit: 1) { __typename items { __typename \
    artistsPlayedCount tracksTotalPlayedCount totalMusicDurationMinutes endAt \
    artists { __typename artists { __typename id openable { __typename id name artworkURL } } playCount totalArtistDurationMinutes } \
    songs { __typename tracks { __typename id openable { __typename id name artistName artworkURL } } playCount } \
    albums { __typename albums { __typename id openable { __typename id name artistName artworkURL } } } \
    genres { __typename genres playCount } } } } }
    """

    public init(storage: any TokenStorage = KeychainTunesimoTokenStorage()) {
        self.storage = storage
    }

    public var isConnected: Bool {
        get async { ((try? await storage.load()) ?? nil) != nil }
    }

    /// nil when not connected. Tunesimo only serves weekly aggregates (monthly is paywalled), so this is a `.week` recap.
    public func fetchWeek() async throws -> Result? {
        guard let token = try await storage.load() else { return nil }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(["operationName": "LastWeeklyRecap", "query": Self.query])
        let (data, response) = try await URLSession.shared.data(for: request)
        if let code = (response as? HTTPURLResponse)?.statusCode, code != 200 { throw SourceError.http(code) }
        return try Self.decodeWeek(data)
    }

    static func decodeWeek(_ data: Data) throws -> Result {
        struct Body: Decodable {
            struct Failure: Decodable { let message: String }
            struct Items: Decodable { let items: [MusicAggregate]? }
            struct Me: Decodable { let createdAt: String?; let weeklyRecapAggregates: Items? }
            struct Payload: Decodable { let me: Me? }
            let data: Payload?
            let errors: [Failure]?
        }
        let body = try JSONDecoder().decode(Body.self, from: data)
        if let errors = body.errors, !errors.isEmpty { throw SourceError.graphQL(errors.map(\.message)) }
        let me = body.data?.me
        return Result(
            recap: me?.weeklyRecapAggregates?.items?.first.map(RechordsRecap.init(tunesimo:)),
            joinedAt: me?.createdAt.flatMap(parse)
        )
    }

    static func parse(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
    }
}

extension RechordsRecap {
    /// Maps Tunesimo's weekly/monthly aggregate. Fields Tunesimo does not have (streaks, hour buckets) stay empty.
    init(tunesimo a: MusicAggregate) {
        func objects(_ o: MusicObject?) -> (id: String, name: String, subtitle: String?, art: URL?)? {
            guard let o, let name = o.openable?.name else { return nil }
            return (o.id, name, o.openable?.artistName, o.openable?.artworkURL.flatMap(URL.init(string:)))
        }
        let artists = (a.artists ?? []).compactMap { r -> Ranked? in
            guard let o = objects(r.artists?.first) else { return nil }
            return Ranked(id: o.id, name: o.name, subtitle: nil, artworkURL: o.art, plays: r.playCount ?? 0, minutes: r.totalArtistDurationMinutes ?? 0)
        }
        let tracks = (a.songs ?? []).compactMap { r -> Ranked? in
            guard let o = objects(r.tracks?.first) else { return nil }
            return Ranked(id: o.id, name: o.name, subtitle: o.subtitle, artworkURL: o.art, plays: r.playCount ?? 0, minutes: 0)
        }
        let albums = (a.albums ?? []).compactMap { r -> Ranked? in
            guard let o = objects(r.albums?.first) else { return nil }
            return Ranked(id: o.id, name: o.name, subtitle: o.subtitle, artworkURL: o.art, plays: 0, minutes: 0)
        }
        let genres = (a.genres ?? []).compactMap { r -> Ranked? in
            guard let g = r.genres?.first else { return nil }
            return Ranked(id: g, name: g.replacingOccurrences(of: "_", with: " ").capitalized, subtitle: nil, artworkURL: nil, plays: r.playCount ?? 0, minutes: 0)
        }
        self.init(
            source: .tunesimo, period: .week,
            totalMinutes: a.totalMusicDurationMinutes ?? 0,
            totalPlays: a.tracksTotalPlayedCount ?? 0,
            distinctArtists: a.artistsPlayedCount ?? 0,
            distinctTracks: tracks.count,
            topArtists: artists, topTracks: tracks, topAlbums: albums, topGenres: genres,
            busiestDay: nil, longestStreakDays: 0, playsByHour: []
        )
    }
}

/// Keychain-backed `TokenStorage`. Never logs or prints the token.
public actor KeychainTunesimoTokenStorage: TokenStorage {
    private let service = "com.cisum.rechords.tunesimo"
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
    }

    public init() {}

    public func save(_ token: OAuth2Token) throws {
        let data = try JSONEncoder().encode(token)
        SecItemDelete(query as CFDictionary)
        let status = SecItemAdd(query.merging([kSecValueData as String: data]) { $1 } as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    public func load() throws -> OAuth2Token? {
        var out: CFTypeRef?
        let q = query.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        switch SecItemCopyMatching(q as CFDictionary, &out) {
        case errSecSuccess: return try (out as? Data).map { try JSONDecoder().decode(OAuth2Token.self, from: $0) }
        case errSecItemNotFound: return nil
        case let s: throw NSError(domain: NSOSStatusErrorDomain, code: Int(s))
        }
    }

    public func delete() { SecItemDelete(query as CFDictionary) }
}
