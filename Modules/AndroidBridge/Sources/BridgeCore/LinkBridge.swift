import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Models
import SpotifySDK

/// `link.*`: cisum share links (`cisum://…`, `https://www.cisum.studio/…`), read by iOS's `CisumLink`.
///
/// - `link.open` (url): `{"kind": "song", "ref": PlayableRef}`, `{"kind": "playlist", "title", "message"}`
///   to ask about before importing, or `{"kind": "none"}`.
/// - `link.import` (url): cisum's `importSharedPlaylist`; `{"id": playlist}`.
extension Bridge {
    static func linkCall(_ method: String, _ args: [String: String]) async throws -> String {
        guard let url = args["url"].flatMap(URL.init(string:)) else { throw Failure("\(method): missing 'url'") }
        let link = CisumLink.parse(url)
        switch method {
        case "link.open":
            switch link {
            case let .song(song):
                struct Song: Encodable { let kind = "song"; let ref: PlayableRef }
                return try encode(Song(ref: PlayableRef(
                    songID: nil, sourceID: song.provider.rawValue, sourceTrackID: song.id, title: song.title,
                    artist: song.artist, artworkURL: song.artworkURL, durationSeconds: song.durationSeconds)))
            case let .playlist(playlist):
                return try json(["kind": "playlist", "title": playlist.displayName, "message": message(playlist)])
            case .artist, .album, nil:
                return try json(["kind": "none"])
            }
        case "link.import":
            guard case let .playlist(playlist) = link else { throw Failure("link.import: not a playlist link") }
            return try json(["id": try await importShared(playlist)])
        default:
            throw Failure("unknown method '\(method)'")
        }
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
            for t in tracks {
                await store.appendItem(SavableTrack(
                    title: t.title, artist: t.artist, album: t.album, artworkURL: t.artworkURL,
                    durationSeconds: t.durationSeconds, isExplicit: t.isExplicit, sourceTrackID: t.id,
                    youtubeID: t.provider == .youtube ? t.id : nil,
                    youtubeMusicID: t.provider == .youtubeMusic ? t.id : nil,
                    spotifyID: t.provider == .spotify ? t.id : nil).itemSnapshot(), to: id)
            }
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
            let songs = try await music.getPlaylist(browseId: id.hasPrefix("VL") ? id : "VL\(id)")
            guard !songs.isEmpty else { throw Failure("link.import: playlist not found") }
            let items = songs.enumerated().map { index, s in
                PlaylistItemSnapshot(
                    sortIndex: index, sourceTrackID: s.videoId,
                    sourceTrackFingerprint: "\(s.title)|\(s.artistsDisplay)".lowercased(),
                    title: s.title, artistName: s.artistsDisplay, albumName: s.album, durationSeconds: s.duration,
                    artworkURLString: s.thumbnailURL?.absoluteString, youtubeMusicID: s.videoId, importStatus: .matched)
            }
            return await store.importPlaylist(PlaylistSnapshot(
                title: name ?? "YouTube Playlist", artworkURLString: items.first?.artworkURLString,
                sourceProvider: .youtube, sourcePlaylistID: id), items: items)

        case let .imported(provider, _, _):
            throw Failure("link.import: can't import from \(provider.rawValue)")
        }
    }
}
