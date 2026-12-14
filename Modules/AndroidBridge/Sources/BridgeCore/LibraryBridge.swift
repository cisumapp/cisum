import Foundation
import Models
import SQLiteStore

/// `library.*`: playlists, Saved, and the Library's songs, albums and artists (`LibraryIndex`,
/// worked out from every playlist's rows exactly as on iOS), kept in SQLite behind `PlaylistStoring`.
extension Bridge {
    static let playlists: Result<SQLitePlaylistStore, Error> = Result { try SQLitePlaylistStore(path: databasePath) }

    struct LibrarySong: Encodable {
        let id: String, title: String, artist: String, album: String?, artworkURL: String?
        let durationSeconds: Double?, isExplicit: Bool, fingerprint: String, addedAt: Date, ref: PlayableRef?
        init(id: String, item: any PlaylistTrack, addedAt: Date) {
            self.id = id
            title = item.title
            artist = item.artistName ?? ""
            album = item.albumName.flatMap { $0.isEmpty ? nil : $0 }
            artworkURL = item.artworkURLString
            durationSeconds = item.durationSeconds
            isExplicit = item.isExplicit ?? false
            fingerprint = item.sourceTrackFingerprint
            self.addedAt = addedAt
            ref = item.playableRef()
        }
        init(_ s: LibraryIndex.Song) { self.init(id: s.id, item: s.item, addedAt: s.addedAt) }
    }
    struct LibraryAlbum: Encodable {
        let id: String, title: String, artist: String, artworkURL: String?, songs: [LibrarySong]
        init(_ a: LibraryIndex.Album) {
            id = a.id; title = a.title; artist = a.artist
            artworkURL = a.artworkURL?.absoluteString; songs = a.songs.map(LibrarySong.init)
        }
    }
    struct LibraryArtist: Encodable {
        let id: String, name: String, artworkURL: String?, songs: [LibrarySong], albums: [LibraryAlbum]
    }
    struct LibraryState: Encodable {
        let playlists: [PlaylistSnapshot]
        let songs: [LibrarySong]
        let albums: [LibraryAlbum]
        let artists: [LibraryArtist]
    }

    static func libraryCall(_ method: String, _ args: [String: String]) async throws -> String {
        func arg(_ k: String) throws -> String {
            guard let v = args[k] else { throw Failure("\(method): missing '\(k)'") }
            return v
        }
        /// The Kotlin track, sent as a PlayableRef, as a song to save.
        func track() throws -> SavableTrack {
            let r = try JSONDecoder().decode(PlayableRef.self, from: Data(try arg("ref").utf8))
            return SavableTrack(
                title: r.title, artist: r.artist, album: r.album, artworkURL: r.artworkURL,
                durationSeconds: r.durationSeconds, isExplicit: args["isExplicit"] == "true", sourceTrackID: r.sourceTrackID,
                youtubeID: r.sourceID == "youtube" ? r.sourceTrackID : nil,
                youtubeMusicID: r.sourceID == "youtube_music" ? r.sourceTrackID : nil,
                spotifyID: r.sourceID == "spotify" ? r.sourceTrackID : nil)
        }
        let store = try playlists.get()

        switch method {
        case "library.state":
            let index = LibraryIndex(items: await store.allItemSnapshots())
            return try encode(LibraryState(
                playlists: await store.playlistSnapshots(),
                songs: index.songs.map(LibrarySong.init),
                albums: index.albums.map(LibraryAlbum.init),
                artists: index.artists.map {
                    LibraryArtist(id: $0.id, name: $0.name, artworkURL: $0.artworkURL?.absoluteString,
                                  songs: $0.songs.map(LibrarySong.init), albums: $0.albums.map(LibraryAlbum.init))
                }))
        case "library.items":
            return try encode(await store.itemSnapshots(for: try arg("playlistID")).map {
                LibrarySong(id: $0.sourceTrackFingerprint, item: $0, addedAt: $0.createdAt)
            })
        case "library.isSaved": return try json(["saved": await store.isSaved(fingerprint: try track().fingerprint)])
        case "library.toggleSaved": return try json(["saved": await store.toggleSaved(try track())])
        case "library.add": await store.appendItem(try track().itemSnapshot(), to: try arg("playlistID"))
        case "library.remove": await store.removeItem(fingerprint: try arg("fingerprint"), from: try arg("playlistID"))
        case "library.create": return try json(["id": await store.createLocalPlaylist(title: try arg("title"), source: .local)])
        case "library.rename": await store.renamePlaylist(playlistID: try arg("playlistID"), title: try arg("title"))
        case "library.delete": await store.deletePlaylist(playlistID: try arg("playlistID"))
        case "library.local": return try encode(await store.localPlaylistRefs().map { ["id": $0.id, "title": $0.title] })
        default: throw Failure("unknown method '\(method)'")
        }
        return "{}"
    }
}
