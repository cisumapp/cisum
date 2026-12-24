import Foundation
import Models

/// A burst of listening: a short window where one artist took over. Found from cisum's own history.
public struct Flashback: Sendable, Equatable, Identifiable {
    public let artist: String
    public let startDay: Date
    public let endDay: Date
    public let plays: Int
    /// Share of all plays in the window, 0...1.
    public let share: Double
    public let topTracks: [String]
    public let artworkURL: URL?
    public var id: String { "\(artist.lowercased())|\(startDay.timeIntervalSince1970)" }

    /// Window length and thresholds. ponytail: constants to tune against real histories.
    public static let windowDays = 7
    public static let minimumPlays = 8
    public static let minimumShare = 0.25
    /// A burst that ended within this many days is still happening, not a flashback.
    public static let settleDays = 14

    public static func detect(
        from entries: [ListeningHistoryEntry],
        now: Date = .now,
        calendar: Calendar = .current,
        limit: Int = 10
    ) -> [Flashback] {
        let plays = entries.filter { $0.listenedSeconds >= RechordsRecap.minimumListenSeconds }
        let day: (ListeningHistoryEntry) -> Date = { calendar.startOfDay(for: $0.startedAt) }
        let perDayAll = Dictionary(grouping: plays, by: day).mapValues(\.count)
        let byArtist = Dictionary(grouping: plays) { $0.artist.lowercased() }
        let cutoff = calendar.date(byAdding: .day, value: -settleDays, to: calendar.startOfDay(for: now)) ?? now

        func total(from start: Date) -> Int {
            (0 ..< windowDays).reduce(0) { $0 + (perDayAll[calendar.date(byAdding: .day, value: $1, to: start) ?? start] ?? 0) }
        }

        var candidates: [Flashback] = []
        for (_, list) in byArtist where list.count >= minimumPlays {
            let days = Dictionary(grouping: list, by: day)
            // Best window starts on one of the artist's own play days.
            var best: (start: Date, count: Int)?
            for start in days.keys {
                let end = calendar.date(byAdding: .day, value: windowDays - 1, to: start) ?? start
                let count = days.filter { $0.key >= start && $0.key <= end }.reduce(0) { $0 + $1.value.count }
                if best == nil || count > best!.count || (count == best!.count && start < best!.start) { best = (start, count) }
            }
            guard let best, best.count >= minimumPlays else { continue }
            let end = calendar.date(byAdding: .day, value: windowDays - 1, to: best.start) ?? best.start
            let inside = days.filter { $0.key >= best.start && $0.key <= end }
            guard let first = inside.keys.min(), let last = inside.keys.max(), last <= cutoff else { continue }
            let share = Double(best.count) / Double(max(total(from: best.start), 1))
            guard share >= minimumShare else { continue }
            let windowEntries = inside.values.flatMap { $0 }
            let titles = Dictionary(grouping: windowEntries, by: \.title).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.prefix(3).map(\.key)
            candidates.append(Flashback(
                artist: windowEntries.first?.artist ?? "",
                startDay: first,
                endDay: last,
                plays: best.count,
                share: share,
                topTracks: titles,
                artworkURL: windowEntries.compactMap(\.artworkURL).first.flatMap(URL.init(string:))
            ))
        }

        // Strongest first, keeping only windows that don't overlap one already kept.
        var kept: [Flashback] = []
        for c in candidates.sorted(by: { ($0.plays, $1.artist) > ($1.plays, $0.artist) }) where !kept.contains(where: { $0.startDay <= c.endDay && c.startDay <= $0.endDay }) {
            kept.append(c)
        }
        return Array(kept.prefix(limit)).sorted { $0.startDay > $1.startDay }
    }

    /// "Last week", "3 weeks ago", "4 months ago", "1 year ago".
    public func ago(now: Date = .now, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .weekOfYear], from: endDay, to: now)
        if let y = c.year, y >= 1 { return y == 1 ? String(localized: "1 year ago") : String(localized: "\(y) years ago") }
        if let m = c.month, m >= 1 { return m == 1 ? String(localized: "1 month ago") : String(localized: "\(m) months ago") }
        let w = max(c.weekOfYear ?? 1, 1)
        return w == 1 ? String(localized: "Last week") : String(localized: "\(w) weeks ago")
    }
}
