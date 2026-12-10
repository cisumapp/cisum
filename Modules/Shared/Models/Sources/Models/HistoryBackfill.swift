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

    public init(mediaID: String, title: String, artist: String, album: String?, artworkURL: String?, streamingService: String, day: Date, seconds: Double) {
        self.mediaID = mediaID
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkURL = artworkURL
        self.streamingService = streamingService
        self.day = day
        self.seconds = seconds
    }
}

public enum HistoryBackfill {
    public static let importedOrigin = "imported"
    /// UserDefaults flag for "include my YouTube Music history in Rechords" (off by default).
    public static let youtubeMusicOptInKey = "rechords.import.youtubeMusic"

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

    /// The plays not already stored: one stored entry per service, track and day blocks a re-import
    /// (and a play cisum itself logged that day, so nothing counts twice).
    public static func newPlays(
        _ plays: [ImportedPlay],
        existing: [(service: String, mediaID: String, startedAt: Date)],
        calendar: Calendar = .current
    ) -> [ImportedPlay] {
        var seen = Set(existing.map { Key(service: $0.service, mediaID: $0.mediaID, day: calendar.startOfDay(for: $0.startedAt)) })
        return plays.filter { seen.insert(Key(service: $0.streamingService, mediaID: $0.mediaID, day: calendar.startOfDay(for: $0.day))).inserted }
    }

    private struct Key: Hashable {
        let service: String
        let mediaID: String
        let day: Date
    }
}
