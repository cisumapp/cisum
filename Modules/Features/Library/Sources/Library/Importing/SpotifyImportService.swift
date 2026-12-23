//
//  SpotifyImportService.swift
//  Library
//
//  ImportService conformance for Spotify. Wraps the same SpotifySDK calls the legacy
//  SpotifyPlaylistImportService used, but emits neutral IncomingTrack DTOs.
//

import Foundation
import Models
import Utilities

#if canImport(SpotifySDK)
import Playlists // SpotifyPlaylistURLParser
import SpotifySDK



public final class SpotifyImportService: ImportService {
    /// Stable synthetic id for the user's Liked Songs collection.
    public static let likedSongsPlaylistID = "spotify:collection:tracks"

    public let provider: ImportProvider = .spotify
    public let capabilities: ImportCapabilities = [.listsUserPlaylists, .importByLink, .likedSongs, .carriesISRC]

    // SDK is session-dependent (nil before auth, replaced on re-auth), so fetch it lazily.
    private let sdkProvider: @MainActor @Sendable () -> SpotifySDK?
    private let authCheck: @Sendable () async -> Bool

    public init(
        sdkProvider: @escaping @MainActor @Sendable () -> SpotifySDK?,
        isAuthorized: @escaping @Sendable () async -> Bool
    ) {
        self.sdkProvider = sdkProvider
        self.authCheck = isAuthorized
    }

    public func isAuthorized() async -> Bool {
        await authCheck()
    }

    private func currentSDK() async throws -> SpotifySDK {
        guard let sdk = await sdkProvider() else { throw ImportError.notAuthorized }
        return sdk
    }

    /// Public playlists need no account; Liked Songs does.
    private func sdk(reading playlistID: String) async throws -> SpotifySDK {
        if playlistID != Self.likedSongsPlaylistID, await sdkProvider() == nil { return await SpotifySDK(mode: .anonymous) }
        return try await currentSDK()
    }

    public func listImportablePlaylists(limit: Int) async throws -> [ImportablePlaylistRef] {
        PerfLog.info("SpotifyImportService: listImportablePlaylists(limit: \(limit))")
        let sdk = try await currentSDK()
        // Liked Songs count fetched concurrently so it doesn't add latency to the list.
        async let summariesTask = sdk.account.playlists(limit: max(1, limit))
        async let likedTask = sdk.account.likedSongs(limit: 1)
        let summaries = try await summariesTask
        let likedCount = await (try? likedTask)?.totalCount // nil hides the number; never a fake 0
        PerfLog.info("SpotifyImportService: SDK returned \(summaries.count) playlists")

        // ponytail: heart fallback (nil artwork) rendered by the picker row; Liked Songs has no cover URL.
        let liked = ImportablePlaylistRef(
            id: Self.likedSongsPlaylistID,
            title: "Liked Songs",
            ownerName: nil,
            artworkURL: nil,
            trackCount: likedCount
        )
        return [liked] + summaries.map { s in
            ImportablePlaylistRef(
                id: SpotifyPlaylistURLParser.extractPlaylistID(from: s.uri) ?? s.uri,
                title: s.name,
                subtitle: nil,
                ownerName: s.ownerDisplayName ?? s.ownerUsername,
                artworkURL: s.artworkURL,
                trackCount: s.trackCount // ponytail: nil if Spotify GraphQL `count` unset; SDK follow-up if so
            )
        }
    }

    public func resolve(link: String) async throws -> ImportablePlaylistRef {
        PerfLog.info("SpotifyImportService: resolve(link:)")
        guard let id = SpotifyPlaylistURLParser.extractPlaylistID(from: link) else {
            throw ImportError.badLink(link)
        }
        let meta = try await fetchMetadata(playlistID: id)
        return ImportablePlaylistRef(
            id: id, title: meta.title, subtitle: nil,
            ownerName: meta.ownerName, artworkURL: meta.artworkURL, trackCount: meta.totalTrackCount
        )
    }

    public func fetchMetadata(playlistID: String) async throws -> ImportPlaylistMetadata {
        PerfLog.info("SpotifyImportService: fetchMetadata(\(playlistID))")
        let sdk = try await sdk(reading: playlistID)
        if playlistID == Self.likedSongsPlaylistID {
            let page = try await sdk.account.likedSongs(limit: 1)
            return ImportPlaylistMetadata(
                sourcePlaylistID: Self.likedSongsPlaylistID,
                title: "Liked Songs",
                totalTrackCount: page.totalCount ?? page.items.count
            )
        }
        let playlist = try await sdk.playlists.details(id: playlistID)
        return ImportPlaylistMetadata(
            sourcePlaylistID: playlist.id,
            title: playlist.name,
            ownerName: playlist.owner?.displayName,
            descriptionText: playlist.description,
            artworkURL: playlist.images.first?.url,
            sourceURLString: playlist.uri.isEmpty ? nil : playlist.uri,
            totalTrackCount: playlist.totalTracks ?? playlist.tracks?.items.count
        )
    }

    public func fetchTrackPage(playlistID: String, cursor _: String?, offset: Int) async throws -> ImportTrackPage {
        PerfLog.info("SpotifyImportService: fetchTrackPage(\(playlistID), offset: \(offset))")
        let sdk = try await sdk(reading: playlistID)

        // Liked Songs is genuinely paged (cursor = next offset as string).
        if playlistID == Self.likedSongsPlaylistID {
            let pageSize = 100
            let page = try await sdk.account.likedSongs(offset: offset, limit: pageSize)
            let tracks = page.items.map(\.track).map(Self.incoming(from:))
            let nextOffset = offset + tracks.count
            let total = page.totalCount ?? nextOffset
            let hasMore = !page.items.isEmpty && nextOffset < total
            return ImportTrackPage(
                tracks: tracks,
                nextCursor: hasMore ? String(nextOffset) : nil,
                startOffset: offset
            )
        }

        // Normal playlists: detailsWithAllTracks fetches the full track list in one shot.
        let playlist = try await sdk.playlists.detailsWithAllTracks(id: playlistID)
        let tracks = (playlist.tracks?.items ?? []).map(Self.incoming(from:))
        return PerfLog.measure("SpotifyImportService.page(\(tracks.count))") {
            ImportTrackPage(tracks: tracks, nextCursor: nil, startOffset: offset)
        }
    }

    private static func incoming(from track: SpotifyTrack) -> IncomingTrack {
        IncomingTrack(
            provider: .spotify,
            providerTrackID: track.id,
            title: track.name,
            artistName: track.artists.first?.name,
            albumName: track.album?.name,
            isrc: track.externalIDs?["isrc"],
            durationSeconds: track.durationMS > 0 ? Double(track.durationMS) / 1000.0 : nil,
            artworkURLString: track.album?.images.first?.url.absoluteString,
            isExplicit: track.isExplicit ?? false,
            spotifyTrackURI: track.uri,
            spotifyPreviewURLString: track.previewURL?.absoluteString
        )
    }
}


// MARK: - Spotify Playlist URL Parser

enum SpotifyPlaylistURLParser {
    /// Extracts a Spotify playlist ID from any supported format:
    /// - https://open.spotify.com/playlist/{id}
    /// - spotify:playlist:{id}
    /// - Raw playlist ID (22-char base62)
    public static func extractPlaylistID(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)

        // spotify:playlist:{id}
        if trimmed.hasPrefix("spotify:playlist:") {
            let id = String(trimmed.dropFirst("spotify:playlist:".count))
                .components(separatedBy: "?").first ?? ""
            return id.isEmpty ? nil : id
        }

        // https://open.spotify.com/playlist/{id}?...
        if let url = URL(string: trimmed),
           let host = url.host,
           host.contains("spotify.com")
        {
            let pathComponents = url.pathComponents
            if let idx = pathComponents.firstIndex(of: "playlist"),
               idx + 1 < pathComponents.count
            {
                let id = pathComponents[idx + 1]
                return id.isEmpty ? nil : id
            }
        }

        // Raw ID: 20–28 base62 characters
        let base62 = CharacterSet.alphanumerics
        if trimmed.count >= 20, trimmed.count <= 28,
           trimmed.unicodeScalars.allSatisfy({ base62.contains($0) })
        {
            return trimmed
        }

        return nil
    }
}
#endif
