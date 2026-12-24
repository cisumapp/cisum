//
//  SearchItems.swift
//  SearchCore
//
//  Each service's results as `FederatedSearchItem`s, the shape every search list and the
//  ranking work on. Moved out of SearchViewModel unchanged.
//

import Foundation
import iTunesKit
import Models
import SpotifySDK
import Utilities
import YouTubeSDK

public enum SearchItems {
    public static func youtubeMusic(_ song: YouTubeMusicSong) -> FederatedSearchItem {
        FederatedSearchItem(
            id: "ytm-\(song.videoId)",
            title: normalizedMusicDisplayTitle(song.title, artist: song.artistsDisplay),
            subtitle: "\(normalizedMusicDisplayArtist(song.artistsDisplay, title: song.title)) • \(song.album ?? "Single")",
            artworkURL: song.thumbnailURL,
            durationSeconds: song.duration,
            isPlayable: true,
            isExplicit: song.isExplicit,
            audioQualityLabel: nil,
            audioCodecLabel: nil,
            payload: .youtube(YouTubeMediaRef(videoID: song.videoId, title: song.title, artist: song.artistsDisplay, album: song.album, artworkURL: song.thumbnailURL, durationSeconds: song.duration, isExplicit: song.isExplicit, isMusic: true))
        )
    }

    public static func youtube(_ video: YouTubeVideo) -> FederatedSearchItem {
        let artwork = normalizedArtworkURL(from: video.thumbnailURL)
        let duration = parseVideoDurationSeconds(video.lengthInSeconds)
        return FederatedSearchItem(
            id: "yt-\(video.id)",
            title: normalizedMusicDisplayTitle(video.title, artist: video.author),
            subtitle: normalizedMusicDisplayArtist(video.author, title: video.title),
            artworkURL: artwork,
            durationSeconds: duration,
            isPlayable: true,
            isExplicit: false,
            audioQualityLabel: nil,
            audioCodecLabel: nil,
            payload: .youtube(YouTubeMediaRef(videoID: video.id, title: video.title, artist: video.author, artworkURL: artwork, durationSeconds: duration, isExplicit: false, isMusic: false, viewCount: video.viewCount))
        )
    }

    /// The videos a search keeps: the ones that look like music.
    public static func musicVideos(in items: [YouTubeItem]) -> [YouTubeVideo] {
        items.compactMap { item in
            guard case let .video(video) = item, isLikelyMusicMetadata(title: video.title, secondaryText: video.author) else { return nil }
            return video
        }
    }

    /// Apple Music's catalogue, through the public iTunes Search API: no account needed, and the
    /// songs only Apple lists. They play by matching title and artist, like Spotify's.
    public static func appleMusic(_ result: iTunesSearchResult) -> FederatedSearchItem? {
        guard let trackID = result.trackId.map(String.init), let title = result.trackName else { return nil }
        let artist = result.artistName ?? ""
        let artwork = result.artworkUrl100.flatMap { URL(string: $0.replacingOccurrences(of: "100x100bb", with: "600x600bb")) }
        let duration = result.trackTimeMillis.map { TimeInterval($0) / 1000 }
        let representation = MediaRepresentation(
            providerID: "apple_music", providerTrackID: trackID, title: title, artist: artist,
            album: result.collectionName, durationSeconds: duration, isrc: nil, artworkURL: artwork
        )
        return FederatedSearchItem(
            id: "apple-\(trackID)",
            title: title,
            subtitle: result.collectionName.map { "\(artist) • \($0)" } ?? artist,
            artworkURL: artwork,
            durationSeconds: duration,
            isPlayable: true,
            isExplicit: result.trackExplicitness == "explicit",
            audioQualityLabel: nil,
            audioCodecLabel: nil,
            payload: .providerSDK(ProviderMediaRef(
                canonicalID: trackID, title: title, artist: artist, album: result.collectionName,
                artworkURL: artwork, durationSeconds: duration, representations: [representation]
            ))
        )
    }

    public static func spotify(_ track: SpotifyTrack) -> FederatedSearchItem {
        let spotifyTrack = SpotifySearchTrack(
            id: track.id,
            title: track.name,
            artistName: track.artists.first?.name ?? "Unknown Artist",
            albumName: track.album?.name,
            artworkURL: track.album?.images.first?.url,
            durationSeconds: TimeInterval(track.durationMS) / 1000,
            previewURL: track.previewURL,
            isrc: track.isrc
        )
        return FederatedSearchItem(
            id: "spotify-\(track.id)",
            title: spotifyTrack.title,
            subtitle: "\(spotifyTrack.artistName) • \(spotifyTrack.albumName ?? "Spotify")",
            artworkURL: spotifyTrack.artworkURL,
            durationSeconds: spotifyTrack.durationSeconds,
            isPlayable: true, // resolved via hidden providers
            isExplicit: track.isExplicit ?? false,
            audioQualityLabel: nil,
            audioCodecLabel: nil,
            payload: .spotify(spotifyTrack)
        )
    }

    public static func spotify(_ artist: SpotifyArtist) -> FederatedSearchItem {
        let artworkURL = artist.images.first?.url
        return FederatedSearchItem(
            id: "spotify-artist-\(artist.id)",
            title: artist.name,
            subtitle: "Artist",
            artworkURL: artworkURL,
            durationSeconds: nil,
            isPlayable: false,
            isExplicit: false,
            audioQualityLabel: nil,
            audioCodecLabel: nil,
            payload: .spotifyArtist(SpotifySearchArtist(id: artist.id, name: artist.name, artworkURL: artworkURL, genres: artist.genres))
        )
    }

    public static func spotify(_ playlist: SpotifyPlaylist) -> FederatedSearchItem {
        let artworkURL = playlist.images.first?.url
        let ownerName = playlist.owner?.displayName ?? "Spotify"
        return FederatedSearchItem(
            id: "spotify-playlist-\(playlist.id)",
            title: playlist.name,
            subtitle: String(localized: "Playlist • \(ownerName)"),
            artworkURL: artworkURL,
            durationSeconds: nil,
            isPlayable: false,
            isExplicit: false,
            audioQualityLabel: nil,
            audioCodecLabel: nil,
            payload: .spotifyPlaylist(SpotifySearchPlaylist(
                id: playlist.id, uri: playlist.uri, name: playlist.name, ownerName: ownerName,
                artworkURL: artworkURL, totalTracks: playlist.totalTracks
            ))
        )
    }

    public static func youtubeMusic(_ artist: YouTubeMusicArtist) -> FederatedSearchItem {
        collection(id: artist.id, title: artist.name, subtitle: artist.subscriberCount ?? "Artist",
                   artworkURL: largeArtwork(artist.thumbnailURL), payload: .youtubeArtist(browseID: artist.id))
    }

    public static func youtubeMusic(_ playlist: YouTubeMusicPlaylist) -> FederatedSearchItem {
        collection(id: playlist.id, title: playlist.title, subtitle: playlist.author ?? "",
                   artworkURL: playlist.thumbnailURL, payload: .youtubePlaylist(browseID: playlist.id))
    }

    private static func collection(id: String, title: String, subtitle: String, artworkURL: URL?, payload: FederatedSearchPayload) -> FederatedSearchItem {
        FederatedSearchItem(
            id: "ytm:\(id)", title: title, subtitle: subtitle, artworkURL: artworkURL, durationSeconds: nil,
            isPlayable: false, isExplicit: false, audioQualityLabel: nil, audioCodecLabel: nil, payload: payload
        )
    }

    /// Artist rows come with 120px photos (`…=w120-h120-…`); the same URL serves any size.
    public static func largeArtwork(_ url: URL?) -> URL? {
        guard let url else { return nil }
        let string = url.absoluteString.replacingOccurrences(of: "=w120-h120", with: "=w544-h544")
        return URL(string: string) ?? url
    }

    public static func parseVideoDurationSeconds(_ value: String?) -> TimeInterval? {
        guard let value, !value.isEmpty else { return nil }
        if let numeric = Double(value) {
            return numeric
        }
        let parts = value.split(separator: ":").compactMap { Int($0) }
        switch parts.count {
        case 2: return TimeInterval(parts[0] * 60 + parts[1])
        case 3: return TimeInterval(parts[0] * 3600 + parts[1] * 60 + parts[2])
        default: return nil
        }
    }
}
