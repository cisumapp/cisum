import Foundation
import Models
import SearchCore
import SpotifySDK
import YouTubeSDK

/// `search.federated`: iOS's search (Spotify, YouTube Music, YouTube, Apple Music at once,
/// ranked by `SearchRanking`) with the results list's own choices (`SearchSelection`) applied,
/// so Kotlin only draws it.
extension Bridge {
    static let youtube = YouTubeClient()

    static func federatedSearch(_ query: String) async throws -> String {
        let results = await FederatedSearch(
            music: music, youtube: youtube, spotify: SpotifySearchClient(pathfinder: spotify), links: links
        ).search(query)
        let songs = results.topResults
        let artists = SearchSelection.artists(query: query, songs: songs, spotify: results.spotifyArtists, youtube: results.youtubeArtists)
        let topArtist = SearchSelection.namedArtist(in: artists, query: query)
        return try encode(SearchPage(
            songs: songs.map(SearchRow.init),
            artists: artists.map(SearchRow.init),
            playlists: SearchSelection.playlists(youtube: results.youtubePlaylists, spotify: results.spotifyPlaylists).map(SearchRow.init),
            youMightLike: results.youMightLike.map(SearchRow.init),
            topArtist: topArtist.map(SearchRow.init),
            topArtistSongs: topArtist.map { SearchSelection.songs(by: $0, in: songs).prefix(4).map(SearchRow.init) } ?? [],
            errorMessage: results.errorMessage,
            opensPlaylist: results.sharedPlaylist != nil
        ))
    }

    struct SearchPage: Encodable {
        let songs, artists, playlists, youMightLike: [SearchRow]
        let topArtist: SearchRow?
        let topArtistSongs: [SearchRow]
        let errorMessage: String?
        /// The query is a playlist's link: `link.open` asks about it.
        let opensPlaylist: Bool
    }

    /// One result, flattened: `kind` is song, artist or playlist; songs carry the `PlayableRef`
    /// the player takes, YouTube Music artists and playlists their browse id.
    struct SearchRow: Encodable {
        let id, title, subtitle, artist, service, kind: String
        let artworkURL: String?
        let duration: String?
        let isExplicit: Bool
        let browseId: String?
        let ref: PlayableRef?

        init(_ item: FederatedSearchItem) {
            id = item.id; title = item.title; subtitle = item.subtitle; artist = item.displayArtist
            service = item.service.rawValue; artworkURL = item.artworkURL?.absoluteString
            duration = item.displayDuration; isExplicit = item.isExplicit; ref = item.playableRef
            switch item.payload {
            case .spotifyArtist: kind = "artist"; browseId = nil
            case let .youtubeArtist(id): kind = "artist"; browseId = id
            case .spotifyPlaylist: kind = "playlist"; browseId = nil
            case let .youtubePlaylist(id): kind = "playlist"; browseId = id
            default: kind = "song"; browseId = nil
            }
        }
    }
}
