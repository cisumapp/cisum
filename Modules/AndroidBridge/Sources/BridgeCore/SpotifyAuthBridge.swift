import Foundation
import Models
import SpotifySDK
import YouTubeSDK

/// `spotify.session.*` and `spotify.library.*`: Spotify connect and import, what
/// SpotifySessionCoordinator and SpotifyImportService do on iOS. iOS logs in with a WKWebView
/// that also mints the tokens; here Kotlin's WebView hands over the cookies and the SDK's headless
/// path (`/api/token` + TOTP with `sp_dc`) mints and refreshes the tokens.
///
/// - `session.signIn` (spDc, spKey?, spT?): checks the cookies with Spotify, saves them,
///   `{"connected": true, "name": String}`; `session.status`: `{"connected": Bool, "name"?}`;
///   `session.signOut`: forgets them.
/// - `library.playlists`: Liked Songs, then the user's playlists (folders flattened), as iOS's
///   import picker lists them; `library.tracks` (id): every track of one, with ISRCs.
extension Bridge {
    static func spotifyCall(_ method: String, _ args: [String: String]) async throws -> String {
        switch method {
        case "session.signIn":
            guard let spDc = args["spDc"], !spDc.isEmpty else { throw Failure("spotify.session.signIn: missing 'spDc'") }
            let cookies = ["sp_dc": spDc, "sp_key": args["spKey"], "sp_t": args["spT"]].compactMapValues { $0 }
            let account = SpotifySession.account(cookies)
            // Throws tokenExpired when Spotify answers anonymously: the cookie isn't a login.
            let profile = try await account.profile()
            SpotifySession.save(cookies)
            return try json(["connected": true, "name": profile.name])
        case "session.status":
            guard let account = SpotifySession.account() else { return try json(["connected": false]) }
            do {
                return try json(["connected": true, "name": try await account.profile().name])
            } catch SpotifySDKError.tokenExpired {
                // Spotify no longer takes the cookie (signed out elsewhere, or expired).
                SpotifySession.save(nil)
                return try json(["connected": false])
            }
        case "session.signOut":
            SpotifySession.save(nil)
            return try json(["connected": false])

        case "library.playlists":
            guard let account = SpotifySession.account() else { throw Failure("spotify: not connected") }
            async let liked = try? account.likedSongs(limit: 1)
            let playlists = try await account.playlists(limit: 500)
            var likedRow: [String: Any] = ["id": likedSongsID, "title": "Liked Songs"]
            likedRow["trackCount"] = await liked?.totalCount
            var rows = [likedRow]
            for p in playlists {
                var row: [String: Any] = ["id": p.uri.split(separator: ":").last.map(String.init) ?? p.uri, "title": p.name]
                row["owner"] = p.ownerDisplayName ?? p.ownerUsername
                row["artworkUrl"] = p.artworkURL?.absoluteString
                row["trackCount"] = p.trackCount
                rows.append(row)
            }
            return try json(rows)
        case "library.tracks":
            let id = try { guard let v = args["id"], !v.isEmpty else { throw Failure("spotify.library.tracks: missing 'id'") }; return v }()
            var tracks: [SpotifyTrack] = []
            if id == likedSongsID {
                guard let account = SpotifySession.account() else { throw Failure("spotify: not connected") }
                while true {
                    let page = try await account.likedSongs(offset: tracks.count, limit: 100)
                    tracks += page.items.map(\.track)
                    if page.items.isEmpty || tracks.count >= (page.totalCount ?? tracks.count) { break }
                }
            } else {
                tracks = try await SpotifyPlaylistClient(pathfinder: spotifyReader).detailsWithAllTracks(id: id).tracks?.items ?? []
            }
            return try json(tracks.map { t -> [String: Any] in
                var row: [String: Any] = ["id": t.id, "title": t.name, "durationMs": t.durationMS, "explicit": t.isExplicit ?? false]
                row["artist"] = t.artists.map(\.name).joined(separator: ", ")
                row["album"] = t.album?.name
                row["isrc"] = t.externalIDs?["isrc"]
                row["artworkUrl"] = t.album?.images.first?.url.absoluteString
                return row
            })
        case "library.import":
            // ImportDownloadManager.run on iOS, for one Spotify playlist: rows marked matched with
            // their Spotify id and ISRC; the player resolves each to a stream when played.
            let id = try { guard let v = args["id"], !v.isEmpty else { throw Failure("spotify.library.import: missing 'id'") }; return v }()
            let rows = try JSONSerialization.jsonObject(with: Data(try await spotifyCall("library.tracks", ["id": id]).utf8)) as? [[String: Any]] ?? []
            let items = rows.enumerated().map { index, t -> PlaylistItemSnapshot in
                let title = t["title"] as? String ?? "", artist = t["artist"] as? String
                return PlaylistItemSnapshot(
                    sortIndex: index, sourceTrackID: t["id"] as? String,
                    sourceTrackFingerprint: "\(title)|\(artist ?? "")".lowercased(),
                    title: title, artistName: artist, albumName: t["album"] as? String, isrc: t["isrc"] as? String,
                    durationSeconds: (t["durationMs"] as? NSNumber).map { $0.doubleValue / 1000 }, artworkURLString: t["artworkUrl"] as? String,
                    spotifyID: t["id"] as? String, isExplicit: t["explicit"] as? Bool, resolutionConfidence: 1, importStatus: .matched)
            }
            let owner = args["owner"].flatMap { $0.isEmpty ? nil : $0 }
            let dest = await (try playlists.get()).importPlaylist(PlaylistSnapshot(
                title: args["title"] ?? "Playlist", subtitle: owner.map { "by \($0)" },
                artworkURLString: args["artworkUrl"].flatMap { $0.isEmpty ? nil : $0 }, sourceProvider: .spotify,
                sourcePlaylistID: id, sourceOwnerName: owner), items: items)
            return try json(["id": dest, "count": items.count])
        default:
            throw Failure("unknown method 'spotify.\(method)'")
        }
    }

    /// The connected account, or an anonymous session, which can still read public playlists.
    static var spotifyReader: SpotifyPathfinderClient { SpotifySession.auth().map { SpotifyPathfinderClient(auth: $0) } ?? spotify }

    /// iOS's SpotifyImportService.likedSongsPlaylistID.
    static let likedSongsID = "spotify:collection:tracks"
}

/// The signed-in Spotify client, built from the saved `sp_dc` cookies.
///
/// Cookies kept by YouTubeSDK's Keychain (a private file on Android), where YouTube's token
/// lives too; iOS keeps them in the Keychain. One client per cookie set, rebuilt on change.
enum SpotifySession {
    private static let key = "cisum.spotify.cookies"
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cached: (cookies: [String: String], auth: SpotifyAuthService)?

    static func save(_ cookies: [String: String]?) {
        lock.lock(); defer { lock.unlock() }
        if let cookies, let data = try? JSONEncoder().encode(cookies) {
            Keychain.save(String(decoding: data, as: UTF8.self), key: key)
        } else {
            Keychain.delete(key: key)
        }
        cached = nil
    }

    static func auth(_ cookies: [String: String]? = nil) -> SpotifyAuthService? {
        lock.lock(); defer { lock.unlock() }
        guard let cookies = cookies ?? Keychain.load(key: key).flatMap({ try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) }),
              let spDc = cookies["sp_dc"] else { return nil }
        if let cached, cached.cookies == cookies { return cached.auth }
        // An already-expired token: the first call mints a real one from the cookies.
        let seed = SpotifySessionTokens(
            accessToken: SpotifyAccessToken(value: "", expiresAt: .distantPast),
            spotifyWebPlayerCookie: cookies["sp_t"], spDcCookie: spDc, spKeyCookie: cookies["sp_key"],
            isAnonymous: false)
        let auth = SpotifyAuthService.headless(mode: .privateWebPlayer, store: InMemorySpotifyTokenStore(tokens: seed))
        cached = (cookies, auth)
        return auth
    }

    static func account(_ cookies: [String: String]) -> SpotifyAccountClient {
        let auth = auth(cookies)!
        return SpotifyAccountClient(pathfinder: SpotifyPathfinderClient(auth: auth), auth: auth, transport: URLSessionSpotifyTransport())
    }

    static func account() -> SpotifyAccountClient? {
        auth().map { SpotifyAccountClient(pathfinder: SpotifyPathfinderClient(auth: $0), auth: $0, transport: URLSessionSpotifyTransport()) }
    }
}
