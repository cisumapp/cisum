//
//  PlaylistStoring.swift
//  Models
//
//  What the app asks of its playlists, apart from where they are kept: SwiftData on Apple
//  (`PlaylistLibraryStore`), SQLite on Android (`SQLiteStore`). Saving a song is a rule both
//  share, so it lives here.
//

import Foundation

public enum PlaylistRules {
    /// The cisum-local "Saved" collection, kept apart from imported liked playlists.
    public static let savedPlaylistID = "cisum.saved"
}

public protocol PlaylistStoring: Actor {
    /// Most recently updated first.
    func playlistSnapshots() -> [PlaylistSnapshot]
    /// In playlist order.
    func itemSnapshots(for playlistID: String) -> [PlaylistItemSnapshot]
    /// Every playlist's rows: what `LibraryIndex` is built from.
    func allItemSnapshots() -> [PlaylistItemSnapshot]
    func ensureSavedPlaylist()
    func createLocalPlaylist(title: String, source: PlaylistSource) -> String
    /// Appends at the end, skipping a song the playlist already has (by fingerprint).
    func appendItem(_ snapshot: PlaylistItemSnapshot, to playlistID: String)
    /// Removes the song and closes the gap in the order.
    func removeItem(fingerprint: String, from playlistID: String)
    func isSaved(fingerprint: String) -> Bool
    func renamePlaylist(playlistID: String, title: String)
    func deletePlaylist(playlistID: String)
    func localPlaylistRefs() -> [LocalPlaylistRef]
}

public extension PlaylistStoring {
    /// Saves the song, or unsaves it if it is saved. Returns whether it is saved now.
    @discardableResult
    func toggleSaved(_ track: SavableTrack) -> Bool {
        ensureSavedPlaylist()
        if isSaved(fingerprint: track.fingerprint) {
            removeItem(fingerprint: track.fingerprint, from: PlaylistRules.savedPlaylistID)
            return false
        }
        appendItem(track.itemSnapshot(), to: PlaylistRules.savedPlaylistID)
        return true
    }
}

public extension SavableTrack {
    /// The row this song becomes in a playlist. `sortIndex` is a placeholder: `appendItem` puts it
    /// at the end.
    func itemSnapshot() -> PlaylistItemSnapshot {
        PlaylistItemSnapshot(
            sortIndex: 0,
            sourceTrackID: sourceTrackID,
            sourceTrackFingerprint: fingerprint,
            title: title,
            artistName: artist,
            albumName: album,
            durationSeconds: durationSeconds,
            artworkURLString: artworkURL?.absoluteString,
            youtubeID: youtubeID,
            youtubeMusicID: youtubeMusicID,
            spotifyID: spotifyID,
            isExplicit: isExplicit,
            importStatus: .matched
        )
    }
}
