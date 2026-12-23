import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Models
import SearchCore
import SpotifySDK

/// `link.*`: links opened in cisum or shared to it, read by the `LinkResolver` iOS uses: cisum's own,
/// and Spotify, YouTube and Apple Music ones.
///
/// - `link.open` (url, or text with one in it): `{"kind": "song", "ref": PlayableRef}` or
///   `{"kind": "playlist", "title", "message"}`, to ask about before importing.
/// - `link.import` (url): cisum's `importSharedPlaylist`; `{"id": playlist}`.
/// - `link.song` (ref), `link.playlist` (browseId and name) and `link.library` (id): cisum links to
///   share, `{"url": String}`.
extension Bridge {
    static var links: LinkResolver {
        LinkResolver(music: music, spotify: spotify, playlists: SpotifyPlaylistClient(pathfinder: spotifyReader))
    }

    static func linkCall(_ method: String, _ args: [String: String]) async throws -> String {
        func arg(_ k: String) throws -> String {
            guard let v = args[k], !v.isEmpty else { throw Failure("\(method): missing '\(k)'") }
            return v
        }
        switch method {
        case "link.open":
            switch try await links.resolve(try arg("url")) {
            case let .song(song):
                struct Song: Encodable { let kind = "song"; let ref: PlayableRef }
                return try encode(Song(ref: song.playableRef))
            case let .playlist(playlist):
                return try json(["kind": "playlist", "title": playlist.displayName, "message": message(playlist)])
            }
        case "link.import":
            guard case let .playlist(playlist) = try await links.resolve(try arg("url")) else { throw Failure("link.import: not a playlist link") }
            return try json(["id": try await importShared(playlist)])
        case "link.song":
            let ref = try JSONDecoder().decode(PlayableRef.self, from: Data(try arg("ref").utf8))
            guard let provider = MediaProvider(rawValue: ref.sourceID), let url = CisumLink.song(SharedSong(
                provider: provider, id: ref.sourceTrackID, title: ref.title, artist: ref.artist, album: ref.album,
                artworkURL: ref.artworkURL, durationSeconds: ref.durationSeconds, isrc: ref.isrc)).webURL()
            else { throw Failure("link.song: nothing to share") }
            return try json(["url": url.absoluteString])
        case "link.playlist":
            let id = try arg("browseId")
            return try await share(.imported(provider: .youtubeMusic, sourceID: id.hasPrefix("VL") ? String(id.dropFirst(2)) : id, name: args["name"]))
        case "link.library":
            let id = try arg("id"), store = try playlists.get()
            let playlist = await store.playlistSnapshots().first { $0.playlistID == id }
            return try await share(.library(
                title: playlist?.title ?? "Playlist", source: playlist?.sourceProvider, sourceID: playlist?.sourcePlaylistID,
                owner: nil, tracks: await store.itemSnapshots(for: id)))
        default:
            throw Failure("unknown method '\(method)'")
        }
    }

    private static func share(_ playlist: SharedPlaylist?) async throws -> String {
        guard let playlist, let url = await PlaylistShareLink.makeShareURL(for: playlist) else { throw Failure("nothing to share") }
        return try json(["url": url.absoluteString])
    }

    /// RootView.sharedPlaylistMessage on iOS.
    private static func message(_ playlist: SharedPlaylist) -> String {
        switch playlist {
        case let .embedded(_, author, sharedBy, tracks):
            let count = "\(tracks.count) \(tracks.count == 1 ? "song" : "songs")"
            if let sharedBy, !sharedBy.isEmpty { return "\(count) · shared by \(sharedBy)" }
            if let author, !author.isEmpty { return "\(count) · by \(author)" }
            return count
        case .imported: return "Imported playlist"
        case .shortened: return "Shared playlist"
        }
    }

    private static func importShared(_ playlist: SharedPlaylist) async throws -> String {
        let store = try playlists.get()
        switch playlist {
        case let .shortened(id, _, _):
            guard let url = URL(string: "https://\(CisumLink.webHost)/api/share/\(id)") else { throw Failure("link.import: bad id") }
            let (data, _) = try await URLSession.shared.data(from: url)
            // The payload is only ever embedded or imported, so this goes one level deep.
            guard let resolved = try JSONDecoder().decode(SharedPlaylistPayload.self, from: data).toSharedPlaylist() else {
                throw Failure("link.import: empty share")
            }
            return try await importShared(resolved)

        case let .embedded(name, _, _, tracks):
            let id = await store.createLocalPlaylist(title: name, source: .shared)
            for t in tracks { await store.appendItem(t.itemSnapshot(), to: id) }
            return id

        case let .imported(.spotify, id, name):
            let details = try await SpotifyPlaylistClient(pathfinder: spotifyReader).details(id: id)
            // A missing or private playlist comes back empty, not as an error.
            guard details.tracks?.items.isEmpty == false else { throw Failure("link.import: playlist not found") }
            let reply = try await spotifyCall("library.import", [
                "id": id, "title": details.name.isEmpty ? name ?? "Playlist" : details.name,
                "owner": details.owner?.displayName ?? "", "artworkUrl": details.images.first?.url.absoluteString ?? "",
            ])
            guard let dest = (try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])?["id"] as? String else {
                throw Failure("link.import: import failed")
            }
            return dest

        case let .imported(provider, id, name) where provider == .youtube || provider == .youtubeMusic:
            let playlist = try await music.getPlaylistDetail(browseId: id.hasPrefix("VL") ? id : "VL\(id)")
            let songs = playlist.songs
            guard !songs.isEmpty else { throw Failure("link.import: playlist not found") }
            let items = songs.enumerated().map { index, s in
                PlaylistItemSnapshot(
                    sortIndex: index, sourceTrackID: s.videoId,
                    sourceTrackFingerprint: "\(s.title)|\(s.artistsDisplay)".lowercased(),
                    title: s.title, artistName: s.artistsDisplay, albumName: s.album, durationSeconds: s.duration,
                    artworkURLString: s.thumbnailURL?.absoluteString, youtubeMusicID: s.videoId, importStatus: .matched)
            }
            return await store.importPlaylist(PlaylistSnapshot(
                title: name ?? playlist.title ?? "YouTube Playlist", artworkURLString: items.first?.artworkURLString,
                sourceProvider: .youtube, sourcePlaylistID: id), items: items)

        case let .imported(provider, _, _):
            throw Failure("link.import: can't import from \(provider.rawValue)")
        }
    }
}
