//
//  HistoryBackfill.swift
//  Models
//
//  Pure rules for importing a provider's own play history into ListeningHistoryEntry.
//

import Foundation

/// One play a provider reports, before it becomes a `ListeningHistoryEntry`.
public struct ImportedPlay: Sendable, Hashable {
    public let mediaID: String
    public let title: String
    public let artist: String
    public let album: String?
    public let artworkURL: String?
    public let streamingService: String
    /// Start of the day the provider says it was played; providers give no clock time.
    public let day: Date
    /// Provider history carries no listen time, so imports estimate it from the track length.
    public let seconds: Double
    /// When playback finished, if the provider says (Spotify does). nil = only the day is known.
    public let playedAt: Date?

    public init(mediaID: String, title: String, artist: String, album: String?, artworkURL: String?, streamingService: String, day: Date, seconds: Double, playedAt: Date? = nil) {
        self.mediaID = mediaID
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkURL = artworkURL
        self.streamingService = streamingService
        self.day = day
        self.seconds = seconds
        self.playedAt = playedAt
    }
}

public enum HistoryBackfill {
    public static let importedOrigin = "imported"
    /// UserDefaults flag for "include my YouTube Music history in Rechords" (off by default).
    public static let youtubeMusicOptInKey = "rechords.import.youtubeMusic"
    /// UserDefaults flag for "include my Spotify recently-played in Rechords" (off by default).
    public static let spotifyOptInKey = "rechords.import.spotify"
    /// UserDefaults flag for "show my Spotify Wrapped in Rechords" (off by default).
    public static let wrappedOptInKey = "rechords.import.wrapped"
    /// JSON of the last decoded Wrapped (the user's own data, on this device only), and a one-line status.
    public static let wrappedCacheKey = "rechords.wrapped.cache"
    public static let wrappedStatusKey = "rechords.wrapped.status"

    /// Loads Wrapped now. Set by the app, which owns the Spotify session; Rechords calls it when the
    /// switch is turned on, since waiting for the next launch left the screen empty.
    @MainActor public static var loadWrapped: (@MainActor () async -> Void)?

    /// Day a history section header names: "Today", "Yesterday", a weekday ("Monday", last 7 days),
    /// or an absolute date ("Dec 1", "1 Dec", "December 1, 2025"). nil for anything else, so an
    /// unrecognised header drops its plays instead of dating them wrong.
    public static func day(
        forLabel label: String,
        now: Date = .now,
        calendar: Calendar = .current,
        locale: Locale = Locale(identifier: "en_US_POSIX")
    ) -> Date? {
        var calendar = calendar
        calendar.locale = locale // English names and parsing regardless of the device language
        let text = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let today = calendar.startOfDay(for: now)
        switch text.lowercased() {
        case "today": return today
        case "yesterday": return calendar.date(byAdding: .day, value: -1, to: today)
        default: break
        }
        let weekdays = calendar.weekdaySymbols.map { $0.lowercased() }
        if let index = weekdays.firstIndex(of: text.lowercased()) {
            return (1...7).lazy
                .compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
                .first { calendar.component(.weekday, from: $0) == index + 1 }
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        for format in ["MMMM d, yyyy", "MMM d, yyyy", "d MMM yyyy", "d MMMM yyyy"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return calendar.startOfDay(for: date) }
        }
        // No year: assume the most recent such date not in the future.
        for format in ["MMM d", "MMMM d", "d MMM", "d MMMM"] {
            formatter.dateFormat = format
            guard let parsed = formatter.date(from: text) else { continue }
            let parts = calendar.dateComponents([.month, .day], from: parsed)
            let year = calendar.component(.year, from: today)
            for y in [year, year - 1] {
                var c = parts
                c.year = y
                if let d = calendar.date(from: c), d <= today { return d }
            }
        }
        return nil
    }

    /// The plays not already stored, so a re-import (or a play cisum itself logged) never counts twice.
    /// Day-only plays: one per service, track and day. Timed plays: skipped when a stored play of the
    /// same track covers that moment (its start to its end, give or take a minute); a back-to-back
    /// repeat finishes a whole track later, so it stays.
    public static func newPlays(
        _ plays: [ImportedPlay],
        existing: [(service: String, mediaID: String, startedAt: Date, endedAt: Date?)],
        calendar: Calendar = .current
    ) -> [ImportedPlay] {
        var seenDays = Set(existing.map { Key(service: $0.service, mediaID: $0.mediaID, day: calendar.startOfDay(for: $0.startedAt)) })
        var spans = Dictionary(grouping: existing, by: { "\($0.service):\($0.mediaID)" })
            .mapValues { $0.map { ($0.startedAt.addingTimeInterval(-60), max($0.endedAt ?? $0.startedAt, $0.startedAt).addingTimeInterval(60)) } }
        return plays.filter { play in
            let id = "\(play.streamingService):\(play.mediaID)"
            guard let end = play.playedAt else {
                return seenDays.insert(Key(service: play.streamingService, mediaID: play.mediaID, day: calendar.startOfDay(for: play.day))).inserted
            }
            if spans[id]?.contains(where: { $0.0 <= end && end <= $0.1 }) == true { return false }
            spans[id, default: []].append((end.addingTimeInterval(-play.seconds - 60), end.addingTimeInterval(60)))
            return true
        }
    }

    private struct Key: Hashable {
        let service: String
        let mediaID: String
        let day: Date
    }
}
