//
//  PlaylistHistoryStore.swift
//  Playlists
//
//  Spotify keeps only the current version of Daylist, Discover Weekly and the like, so cisum saves
//  its own copy each time one changes. One JSON file per playlist, one entry per day (the latest
//  version that day wins), so the history starts the day the playlist was first imported.
//

import Foundation
import Models

public actor PlaylistHistoryStore {
    public static let shared = PlaylistHistoryStore()

    public struct Track: Codable, Sendable, Hashable {
        public let sourceTrackID: String?
        public let fingerprint: String
        public let title: String
        public let artistName: String?
        public let albumName: String?
        public let isrc: String?
        public let durationSeconds: Double?
        public let artworkURLString: String?
        public let spotifyID: String?
        public let isExplicit: Bool?
    }

    public struct Entry: Codable, Sendable, Identifiable {
        /// Local calendar day, `yyyy-MM-dd`.
        public let day: String
        public let savedAt: Date
        public let tracks: [Track]
        public var id: String { day }
    }

    /// Entries kept per playlist; older days are dropped.
    private static let keepDays = 90

    private let directory: URL

    public init(directory: URL? = nil) {
        self.directory = directory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("cisum/playlist-history", isDirectory: true)
    }

    /// The Sendable copy of a playlist's rows, taken where the SwiftData objects live.
    public static func tracks(from items: [PlaylistItem]) -> [Track] {
        items.sorted { $0.sortIndex < $1.sortIndex }.map {
            Track(
                sourceTrackID: $0.sourceTrackID,
                fingerprint: $0.sourceTrackFingerprint,
                title: $0.title,
                artistName: $0.artistName,
                albumName: $0.albumName,
                isrc: $0.isrc,
                durationSeconds: $0.durationSeconds,
                artworkURLString: $0.artworkURLString,
                spotifyID: $0.spotifyID,
                isExplicit: $0.isExplicit
            )
        }
    }

    /// Saves today's version of the playlist unless it matches the newest saved one.
    @discardableResult
    public func record(playlistID: String, tracks: [Track], now: Date = .now) -> Bool {
        guard !tracks.isEmpty else { return false }
        var entries = load(playlistID)
        // Same tracks in the same order as the newest entry: nothing changed.
        if entries.last?.tracks.map(\.fingerprint) == tracks.map(\.fingerprint) { return false }
        let day = Self.dayString(now)
        entries.removeAll { $0.day == day }
        entries.append(Entry(day: day, savedAt: now, tracks: tracks))
        entries.sort { $0.day < $1.day }
        if entries.count > Self.keepDays { entries.removeFirst(entries.count - Self.keepDays) }
        save(entries, playlistID)
        return true
    }

    /// Saved versions, oldest first.
    public func entries(for playlistID: String) -> [Entry] {
        load(playlistID)
    }

    public static func dayString(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func date(fromDay day: String) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    private func file(_ playlistID: String) -> URL {
        // Ids are UUIDs or Spotify ids; strip anything that could leave the folder.
        let safe = playlistID.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return directory.appendingPathComponent("\(safe).json")
    }

    private func load(_ playlistID: String) -> [Entry] {
        guard let data = try? Data(contentsOf: file(playlistID)) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    private func save(_ entries: [Entry], _ playlistID: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: file(playlistID), options: .atomic) }
    }
}
