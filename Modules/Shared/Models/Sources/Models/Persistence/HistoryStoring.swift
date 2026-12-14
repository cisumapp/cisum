//
//  HistoryStoring.swift
//  Models
//
//  What the app asks of its search and listening history, apart from where it is kept: SwiftData
//  on Apple (`SearchHistoryStore`, `ListeningHistoryStore`), SQLite on Android (`SQLiteStore`).
//  The rules both share live here, so the two stores answer the same way.
//

import Foundation

/// One remembered search, as the ranking reads it.
public struct SearchHistoryEntrySnapshot: Sendable, Codable {
    public let query: String
    public let searchCount: Int
    public let successfulPlayCount: Int
    public let lastSearchedAt: Date

    public init(query: String, searchCount: Int, successfulPlayCount: Int, lastSearchedAt: Date) {
        self.query = query
        self.searchCount = searchCount
        self.successfulPlayCount = successfulPlayCount
        self.lastSearchedAt = lastSearchedAt
    }
}

public protocol SearchHistoryStoring: Actor {
    /// Counts a search; repeats of the same query (case and outer spaces ignored) share one entry.
    func recordSearch(query: String)
    func removeSearch(query: String)
    /// Entries containing `prefix`, most played from first, then most searched, then newest.
    func topCandidates(prefix: String, limit: Int) -> [SearchHistoryEntrySnapshot]
}

public enum SearchHistoryRules {
    /// The key one query is remembered under.
    public static func normalize(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

public protocol ListeningHistoryStoring: Actor {
    /// Records one finished play of `ref`: the recording that actually played.
    func recordPlay(_ ref: PlayableRef, startedAt: Date, listenedSeconds: Double)
    /// Tracks the user listened to for at least `minimumSeconds`, most recent first, one per
    /// recording (service and track id).
    func recentPlays(limit: Int, minimumSeconds: Double) -> [PlayableRef]
}

public extension ListeningHistoryStoring {
    /// Home's "Jump Back In": the newest distinct recordings, skips included, as HomeView reads
    /// its 200-row query.
    func jumpBackIn() -> [PlayableRef] {
        Array(recentPlays(limit: 200, minimumSeconds: 0).prefix(15))
    }
}
