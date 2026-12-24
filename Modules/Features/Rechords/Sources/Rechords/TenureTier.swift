import Foundation
import Models

/// How long someone has been a cisum listener: "You joined cisum N days ago" plus a tier badge.
public enum TenureTier: Int, CaseIterable, Comparable, Sendable {
    case bronze, silver, gold, platinum, diamond

    /// First day count (inclusive) of each tier. ponytail: constants Aarav can tune; unconfirmed.
    public var minimumDays: Int {
        switch self {
        case .bronze: 0
        case .silver: 30
        case .gold: 90
        case .platinum: 180
        case .diamond: 365
        }
    }

    public var title: String { String(describing: self).capitalized }

    public init(days: Int) {
        self = Self.allCases.last { days >= $0.minimumDays } ?? .bronze
    }

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    /// The next tier and how many days away it is, nil at diamond.
    public func next(afterDays days: Int) -> (tier: TenureTier, daysAway: Int)? {
        Self(rawValue: rawValue + 1).map { ($0, $0.minimumDays - days) }
    }
}

public struct Tenure: Sendable, Equatable {
    public let joinedAt: Date
    public let days: Int
    public var tier: TenureTier { TenureTier(days: days) }
    public var line: String {
        switch days {
        case 0: String(localized: "You joined cisum today")
        case 1: String(localized: "You joined cisum 1 day ago")
        default: String(localized: "You joined cisum \(days) days ago")
        }
    }

    public init(joinedAt: Date, now: Date = .now, calendar: Calendar = .current) {
        self.joinedAt = joinedAt
        self.days = max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: joinedAt), to: calendar.startOfDay(for: now)).day ?? 0)
    }

    /// Join date proxy: the oldest play made in cisum. Imported history predates cisum, so it doesn't count.
    /// ponytail: a reinstall resets it; store with the account when there is one.
    public init?(entries: [ListeningHistoryEntry], now: Date = .now, calendar: Calendar = .current) {
        guard let first = entries.filter({ $0.origin != HistoryBackfill.importedOrigin }).map(\.startedAt).min() else { return nil }
        self.init(joinedAt: first, now: now, calendar: calendar)
    }
}
