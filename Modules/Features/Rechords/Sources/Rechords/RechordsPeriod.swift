import Foundation

/// The window a recap covers. `allTime` has no interval.
public enum RechordsPeriod: String, CaseIterable, Identifiable, Sendable {
    case week, month, year, allTime

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .week: String(localized: "Week")
        case .month: String(localized: "Month")
        case .year: String(localized: "Year")
        case .allTime: String(localized: "All time")
        }
    }

    public func interval(containing date: Date = .now, calendar: Calendar = .current) -> DateInterval? {
        switch self {
        case .week: calendar.dateInterval(of: .weekOfYear, for: date)
        case .month: calendar.dateInterval(of: .month, for: date)
        case .year: calendar.dateInterval(of: .year, for: date)
        case .allTime: nil
        }
    }
}
