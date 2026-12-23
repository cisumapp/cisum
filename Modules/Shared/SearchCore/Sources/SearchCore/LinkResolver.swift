//
//  LinkResolver.swift
//  SearchCore
//
//  What a shared link is: cisum's own links, and Spotify, YouTube, YouTube Music and Apple Music
//  ones looked up by id. Opening a link, sharing one to cisum and pasting one into search all
//  come here, on iOS and Android.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import iTunesKit
import Models
import SpotifySDK
import YouTubeSDK

public enum ResolvedLink: Sendable {
    case song(SharedSong)
    /// To be asked about, then imported.
    case playlist(SharedPlaylist)
}

public struct LinkResolver: Sendable {
    public enum Failure: Error { case unsupported, notFound }

    private let music: YouTubeMusicClient
    private let spotify: SpotifyPathfinderClient
    private let playlists: SpotifyPlaylistClient

    /// `playlists` reads with the account when there is one, for the user's private playlists.
    public init(music: YouTubeMusicClient, spotify: SpotifyPathfinderClient, playlists: SpotifyPlaylistClient) {
        self.music = music
        self.spotify = spotify
        self.playlists = playlists
    }

    public func resolve(_ text: String) async throws -> ResolvedLink {
        guard var url = MusicLink.url(in: text) else { throw Failure.unsupported }
        switch CisumLink.parse(url) {
        case let .song(song): return .song(song)
        case let .playlist(playlist): return .playlist(playlist)
        case .artist, .album: throw Failure.unsupported // nothing makes these links yet
        case nil: break
        }
        if MusicLink.isShort(url) {
            url = try await URLSession.shared.data(from: url).1.url ?? url
        }
        guard let link = MusicLink.parse(url) else { throw Failure.unsupported }

        switch (link.provider, link.kind) {
        case (.spotify, .song):
            let track = try await SpotifySearchClient(pathfinder: spotify).track(id: link.id)
            // A missing song or playlist comes back empty, not as an error.
            guard !track.id.isEmpty else { throw Failure.notFound }
            return .song(Self.shared(track, from: track.album))
        case (.spotify, .album):
            var album = try await spotify.fetchAlbum(id: link.id)
            var tracks = album.tracks?.items ?? []
            while tracks.count < album.totalTracks {
                let page = try await spotify.fetchAlbum(id: link.id, offset: tracks.count).tracks?.items ?? []
                if page.isEmpty { break }
                tracks += page
            }
            guard !tracks.isEmpty else { throw Failure.notFound }
            album.tracks = nil
            return .playlist(.embedded(
                name: album.name, author: album.artists.first?.name, sharedBy: nil, tracks: tracks.map { Self.shared($0, from: album) }
            ))
        case (.spotify, _):
            let playlist = try await playlists.details(id: link.id)
            guard playlist.tracks?.items.isEmpty == false else { throw Failure.notFound }
            return .playlist(.imported(provider: .spotify, sourceID: link.id, name: playlist.name))
        case (.appleMusic, _):
            return try await AppleMusicCatalog.resolve(link)
        case (_, .song):
            guard let song = try await music.getSong(videoId: link.id).song else { throw Failure.notFound }
            return .song(SharedSong(
                provider: link.provider, id: link.id, title: song.title, artist: song.artistsDisplay, album: song.album,
                artworkURL: song.thumbnailURL, durationSeconds: song.duration, isExplicit: song.isExplicit
            ))
        default:
            let playlist = try await music.getPlaylistDetail(browseId: link.id.hasPrefix("VL") ? link.id : "VL\(link.id)")
            guard !playlist.songs.isEmpty else { throw Failure.notFound }
            return .playlist(.imported(provider: link.provider, sourceID: link.id, name: playlist.title ?? "YouTube Playlist"))
        }
    }

    private static func shared(_ track: SpotifyTrack, from album: SpotifyAlbum?) -> SharedSong {
        SharedSong(
            provider: .spotify, id: track.id, title: track.name, artist: track.artists.map(\.name).joined(separator: ", "),
            album: album?.name, artworkURL: album?.images.first?.url,
            durationSeconds: TimeInterval(track.durationMS) / 1000, isExplicit: track.isExplicit ?? false, isrc: track.isrc
        )
    }
}

public extension SearchItems {
    /// A link's song as the search result it would have been.
    static func shared(_ song: SharedSong) -> FederatedSearchItem {
        let subtitle = "\(song.artist) • \(song.album ?? "Single")"
        let payload: FederatedSearchPayload = switch song.provider {
        case .spotify:
            .spotify(SpotifySearchTrack(
                id: song.id, title: song.title, artistName: song.artist, albumName: song.album, artworkURL: song.artworkURL,
                durationSeconds: song.durationSeconds ?? 0, previewURL: nil, isrc: song.isrc
            ))
        case .youtube, .youtubeMusic:
            .youtube(YouTubeMediaRef(
                videoID: song.id, title: song.title, artist: song.artist, album: song.album, artworkURL: song.artworkURL,
                durationSeconds: song.durationSeconds, isExplicit: song.isExplicit, isMusic: song.isMusic
            ))
        default:
            .providerSDK(ProviderMediaRef(
                canonicalID: song.id, title: song.title, artist: song.artist, album: song.album,
                artworkURL: song.artworkURL, durationSeconds: song.durationSeconds,
                representations: [MediaRepresentation(
                    providerID: song.provider.rawValue, providerTrackID: song.id, title: song.title, artist: song.artist,
                    album: song.album, durationSeconds: song.durationSeconds, isrc: song.isrc, artworkURL: song.artworkURL
                )]
            ))
        }
        return FederatedSearchItem(
            id: "link-\(song.provider.rawValue)-\(song.id)", title: song.title, subtitle: subtitle, artworkURL: song.artworkURL,
            durationSeconds: song.durationSeconds, isPlayable: true, isExplicit: song.isExplicit,
            audioQualityLabel: nil, audioCodecLabel: nil, payload: payload
        )
    }
}

/// Apple Music's web catalogue: songs, albums and playlists by id, from the link's own store.
private enum AppleMusicCatalog {
    struct Page: Decodable { let data: [Resource]; let next: String? }
    struct Resource: Decodable {
        struct Artwork: Decodable { let url: String? }
        struct Attributes: Decodable {
            let name: String?, artistName: String?, albumName: String?, curatorName: String?
            let durationInMillis: Double?, isrc: String?, contentRating: String?, artwork: Artwork?
        }
        struct Relationships: Decodable { let tracks: Page? }
        let id: String, attributes: Attributes?, relationships: Relationships?

        var song: SharedSong? {
            guard let a = attributes, let name = a.name else { return nil }
            let artwork = a.artwork?.url.flatMap {
                URL(string: $0.replacingOccurrences(of: "{w}", with: "600").replacingOccurrences(of: "{h}", with: "600"))
            }
            return SharedSong(
                provider: .appleMusic, id: id, title: name, artist: a.artistName ?? "", album: a.albumName, artworkURL: artwork,
                durationSeconds: a.durationInMillis.map { $0 / 1000 }, isExplicit: a.contentRating == "explicit", isrc: a.isrc
            )
        }
    }

    static let client = iTunesWebServiceClient()

    static func resolve(_ link: MusicLink) async throws -> ResolvedLink {
        let kind = switch link.kind { case .song: "songs"; case .album: "albums"; case .playlist: "playlists" }
        let page: Page = try await client.send("catalog/\(link.storefront)/\(kind)/\(link.id)")
        guard let item = page.data.first else { throw LinkResolver.Failure.notFound }
        if link.kind == .song {
            guard let song = item.song else { throw LinkResolver.Failure.notFound }
            return .song(song)
        }
        var tracks = item.relationships?.tracks?.data ?? []
        var next = item.relationships?.tracks?.next
        while let path = next, path.hasPrefix("/v1/"), tracks.count < 5000 {
            let more: Page = try await client.send(String(path.dropFirst("/v1/".count)))
            tracks += more.data
            next = more.next
        }
        let songs = tracks.compactMap(\.song)
        guard !songs.isEmpty else { throw LinkResolver.Failure.notFound }
        let by = item.attributes?.artistName ?? item.attributes?.curatorName
        return .playlist(.embedded(name: item.attributes?.name ?? "Apple Music", author: by, sharedBy: nil, tracks: songs))
    }
}
