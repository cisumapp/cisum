import Foundation

/// The window a recap covers. `allTime` has no interval.
public enum RechordsPeriod: String, CaseIterable, Identifiable, Sendable {
    case month, year, allTime

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .month: "This month"
        case .year: "This year"
        case .allTime: "All time"
        }
    }

    public func interval(containing date: Date = .now, calendar: Calendar = .current) -> DateInterval? {
        switch self {
        case .month: calendar.dateInterval(of: .month, for: date)
        case .year: calendar.dateInterval(of: .year, for: date)
        case .allTime: nil
        }
    }
}
