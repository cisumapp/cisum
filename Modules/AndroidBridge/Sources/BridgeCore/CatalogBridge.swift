import Catalog
import Foundation
import Models

/// `catalog.*`: artist, album and playlist pages from iOS's `Catalog` (YouTube Music for the page,
/// Apple's public iTunes catalog for the full discography, years, genres and large artwork).
extension Bridge {
    static let catalog = Catalog(youtube: music)

    static func catalogCall(_ method: String, _ args: [String: String]) async throws -> String {
        func arg(_ k: String) throws -> String {
            guard let v = args[k], !v.isEmpty else { throw Failure("\(method): missing '\(k)'") }
            return v
        }
        switch method {
        case "catalog.artist":
            return try encode(await catalog.artist(named: args["name"] ?? "", youtubeBrowseID: args["browseId"].flatMap { $0.isEmpty ? nil : $0 }))
        case "catalog.playlistTracks":
            return try encode(await catalog.playlistTracks(youtubeBrowseID: try arg("browseId")))
        case "catalog.albumTracks":
            // An album as the artist page returned it (CatalogAlbum JSON); tracks as playable refs.
            let album = try JSONDecoder().decode(CatalogAlbum.self, from: Data(try arg("album").utf8))
            return try encode(await catalog.albumTracks(album).map(CatalogRow.init))
        default:
            throw Failure("unknown method '\(method)'")
        }
    }

    /// An album track, flattened for Kotlin: the id to play and its source.
    struct CatalogRow: Encodable {
        let id: String, title: String, artist: String?, album: String?, artworkURL: String?
        let durationSeconds: Double?, isExplicit: Bool, sourceID: String
        init(_ t: IncomingTrack) {
            id = t.providerTrackID; title = t.title; artist = t.artistName; album = t.albumName
            artworkURL = t.artworkURLString; durationSeconds = t.durationSeconds; isExplicit = t.isExplicit
            sourceID = t.provider.rawValue
        }
    }
}
