//
//  PlaylistSnapshots.swift
//  Models
//
//  Playlists and their rows as values: what crosses actor boundaries, and what Android's SQLite
//  store keeps (`SQLiteStore`).
//

import Foundation

public struct PlaylistSnapshot: Sendable, Codable {
    public let playlistID: String
    public let title: String
    public let subtitle: String?
    public let descriptionText: String?
    public let artworkURLString: String?
    public let sourceProvider: PlaylistSource
    public let sourcePlaylistID: String?
    public let sourceURLString: String?
    public let sourceOwnerName: String?
    public let sourceChecksum: String?
    public let itemCount: Int
    public let importedAt: Date
    public let updatedAt: Date
    public let lastPlayedAt: Date?

    public init(
        playlistID: String = UUID().uuidString,
        title: String,
        subtitle: String? = nil,
        descriptionText: String? = nil,
        artworkURLString: String? = nil,
        sourceProvider: PlaylistSource,
        sourcePlaylistID: String? = nil,
        sourceURLString: String? = nil,
        sourceOwnerName: String? = nil,
        sourceChecksum: String? = nil,
        itemCount: Int = 0,
        importedAt: Date = .now,
        updatedAt: Date = .now,
        lastPlayedAt: Date? = nil
    ) {
        self.playlistID = playlistID
        self.title = title
        self.subtitle = subtitle
        self.descriptionText = descriptionText
        self.artworkURLString = artworkURLString
        self.sourceProvider = sourceProvider
        self.sourcePlaylistID = sourcePlaylistID
        self.sourceURLString = sourceURLString
        self.sourceOwnerName = sourceOwnerName
        self.sourceChecksum = sourceChecksum
        self.itemCount = itemCount
        self.importedAt = importedAt
        self.updatedAt = updatedAt
        self.lastPlayedAt = lastPlayedAt
    }
}

public struct PlaylistItemSnapshot: Sendable, Codable, PlaylistTrack {
    public var playlistID: String
    public var createdAt: Date
    public var sortIndex: Int
    public let sourceTrackID: String?
    public let sourceTrackFingerprint: String
    public let title: String
    public let artistName: String?
    public let albumName: String?
    public let isrc: String?
    public let durationSeconds: Double?
    public let artworkURLString: String?
    public let youtubeID: String?
    public let youtubeMusicID: String?
    public let spotifyID: String?
    public let tidalID: String?
    public var qobuzID: String?
    public let soundcloudID: String?
    public let deezerID: String?
    public let appleMusicID: String?
    public let isExplicit: Bool?
    public let resolutionConfidence: Double?
    public let canonicalSongID: String?
    public let importStatus: PlaylistItemImportStatus
    public let importErrorCode: String?
    public let importErrorMessage: String?

    public init(
        sortIndex: Int,
        sourceTrackID: String? = nil,
        sourceTrackFingerprint: String,
        title: String,
        artistName: String? = nil,
        albumName: String? = nil,
        isrc: String? = nil,
        durationSeconds: Double? = nil,
        artworkURLString: String? = nil,
        youtubeID: String? = nil,
        youtubeMusicID: String? = nil,
        spotifyID: String? = nil,
        tidalID: String? = nil,
        qobuzID: String? = nil,
        soundcloudID: String? = nil,
        deezerID: String? = nil,
        appleMusicID: String? = nil,
        isExplicit: Bool? = nil,
        resolutionConfidence: Double? = nil,
        canonicalSongID: String? = nil,
        importStatus: PlaylistItemImportStatus = .pending,
        importErrorCode: String? = nil,
        importErrorMessage: String? = nil,
        playlistID: String = "",
        createdAt: Date = .now
    ) {
        self.playlistID = playlistID
        self.createdAt = createdAt
        self.sortIndex = sortIndex
        self.sourceTrackID = sourceTrackID
        self.sourceTrackFingerprint = sourceTrackFingerprint
        self.title = title
        self.artistName = artistName
        self.albumName = albumName
        self.isrc = isrc
        self.durationSeconds = durationSeconds
        self.artworkURLString = artworkURLString
        self.youtubeID = youtubeID
        self.youtubeMusicID = youtubeMusicID
        self.spotifyID = spotifyID
        self.tidalID = tidalID
        self.qobuzID = qobuzID
        self.soundcloudID = soundcloudID
        self.deezerID = deezerID
        self.appleMusicID = appleMusicID
        self.isExplicit = isExplicit
        self.resolutionConfidence = resolutionConfidence
        self.canonicalSongID = canonicalSongID
        self.importStatus = importStatus
        self.importErrorCode = importErrorCode
        self.importErrorMessage = importErrorMessage
    }
}
