import Foundation
import Models

/// One recap: everything Rechords shows for a period, derived from `ListeningHistoryEntry`.
/// Mirrors the shape of Tunesimo's weekly/monthly aggregate so a remote source can fill the same type.
public struct RechordsRecap: Sendable, Equatable {
    public struct Ranked: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        public let subtitle: String?
        public let artworkURL: URL?
        public let plays: Int
        public let minutes: Int
    }

    public struct Day: Sendable, Equatable {
        public let date: Date
        public let plays: Int
    }

    public let source: RechordsSource
    public let period: RechordsPeriod
    public let totalMinutes: Int
    public let totalPlays: Int
    public let distinctArtists: Int
    public let distinctTracks: Int
    public let topArtists: [Ranked]
    public let topTracks: [Ranked]
    public let topAlbums: [Ranked]
    /// Empty for cisum-local recaps: plays carry no genre yet.
    public let topGenres: [Ranked]
    public let busiestDay: Day?
    public let longestStreakDays: Int
    /// Plays per hour of day, index 0...23.
    public let playsByHour: [Int]
    /// Plays that came from a provider's own history, not played in cisum. They carry a day, not a time.
    public var importedPlays = 0

    /// A play under this many seconds is a skip, not a listen (Spotify Wrapped uses 30 s too).
    public static let minimumListenSeconds: Double = 30

    public static func make(
        from entries: [ListeningHistoryEntry],
        period: RechordsPeriod,
        now: Date = .now,
        calendar: Calendar = .current,
        topCount: Int = 5
    ) -> RechordsRecap {
        let interval = period.interval(containing: now, calendar: calendar)
        let plays = entries.filter {
            $0.listenedSeconds >= minimumListenSeconds && (interval?.contains($0.startedAt) ?? true)
        }

        func ranked(
            key: (ListeningHistoryEntry) -> String?,
            name: (ListeningHistoryEntry) -> String,
            subtitle: (ListeningHistoryEntry) -> String?,
            by score: (Ranked) -> Int
        ) -> [Ranked] {
            var groups: [String: (first: ListeningHistoryEntry, plays: Int, seconds: Double)] = [:]
            for entry in plays {
                guard let k = key(entry) else { continue }
                var g = groups[k] ?? (entry, 0, 0)
                g.plays += 1
                g.seconds += entry.listenedSeconds
                groups[k] = g
            }
            return groups
                .map { k, g in
                    Ranked(
                        id: k,
                        name: name(g.first),
                        subtitle: subtitle(g.first),
                        artworkURL: g.first.artworkURL.flatMap(URL.init(string:)),
                        plays: g.plays,
                        minutes: Int(g.seconds / 60)
                    )
                }
                .sorted { (score($0), $0.id) > (score($1), $1.id) }
                .prefix(topCount)
                .map { $0 }
        }

        let topArtists = ranked(key: { $0.artist.lowercased() }, name: { $0.artist }, subtitle: { _ in nil }, by: \.minutes)
        let topTracks = ranked(
            key: { "\($0.streamingService):\($0.mediaID)" },
            name: { $0.title },
            subtitle: { $0.artist },
            by: \.plays
        )
        let topAlbums = ranked(
            key: { $0.album.map { "\($0.lowercased())|\($0.isEmpty ? "" : $0)" } },
            name: { $0.album ?? "" },
            subtitle: { $0.artist },
            by: \.minutes
        )

        let perDay = Dictionary(grouping: plays) { calendar.startOfDay(for: $0.startedAt) }
        let busiest = perDay.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }
            .map { Day(date: $0.key, plays: $0.value.count) }

        var byHour = [Int](repeating: 0, count: 24)
        // Imports have no clock time (they sit at noon), so they stay out of the hour chart.
        for entry in plays where entry.origin != HistoryBackfill.importedOrigin {
            byHour[calendar.component(.hour, from: entry.startedAt)] += 1
        }

        return RechordsRecap(
            source: .cisum,
            period: period,
            totalMinutes: Int(plays.reduce(0) { $0 + $1.listenedSeconds } / 60),
            totalPlays: plays.count,
            distinctArtists: Set(plays.map { $0.artist.lowercased() }).count,
            distinctTracks: Set(plays.map { "\($0.streamingService):\($0.mediaID)" }).count,
            topArtists: topArtists,
            topTracks: topTracks,
            topAlbums: topAlbums,
            topGenres: [],
            busiestDay: busiest,
            longestStreakDays: longestStreak(days: perDay.keys.sorted(), calendar: calendar),
            playsByHour: byHour,
            importedPlays: plays.filter { $0.origin == HistoryBackfill.importedOrigin }.count
        )
    }

    private static func longestStreak(days: [Date], calendar: Calendar) -> Int {
        var best = 0, run = 0
        var previous: Date?
        for day in days {
            if let p = previous, calendar.date(byAdding: .day, value: 1, to: p) == day { run += 1 } else { run = 1 }
            best = max(best, run)
            previous = day
        }
        return best
    }
}
