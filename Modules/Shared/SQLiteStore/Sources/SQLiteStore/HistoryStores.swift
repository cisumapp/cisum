import Foundation
import Models

/// `SearchHistoryEntry` in SQLite: one row per normalized query.
public actor SQLiteSearchHistoryStore: SearchHistoryStoring {
    private let db: SQLiteDatabase

    public init(path: String) throws {
        db = try SQLiteDatabase(path: path)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS search_history (
                normalized_query TEXT PRIMARY KEY,
                query TEXT NOT NULL,
                search_count INTEGER NOT NULL DEFAULT 0,
                successful_play_count INTEGER NOT NULL DEFAULT 0,
                last_searched_at REAL NOT NULL
            )
            """)
    }

    public func recordSearch(query: String) {
        let normalized = SearchHistoryRules.normalize(query)
        guard !normalized.isEmpty else { return }
        try? db.execute("""
            INSERT INTO search_history (normalized_query, query, search_count, last_searched_at) VALUES (?, ?, 1, ?)
            ON CONFLICT(normalized_query) DO UPDATE SET
                search_count = search_count + 1, query = excluded.query, last_searched_at = excluded.last_searched_at
            """, [.text(normalized), .text(query), .date(.now)])
    }

    public func removeSearch(query: String) {
        try? db.execute("DELETE FROM search_history WHERE normalized_query = ?", [.text(SearchHistoryRules.normalize(query))])
    }

    public func topCandidates(prefix: String, limit: Int = 20) -> [SearchHistoryEntrySnapshot] {
        guard limit > 0 else { return [] }
        // instr, not LIKE: `contains` on iOS is a plain substring match, with no wildcards.
        let rows = try? db.query("""
            SELECT query, search_count, successful_play_count, last_searched_at FROM search_history
            WHERE ? = '' OR instr(normalized_query, ?) > 0
            ORDER BY successful_play_count DESC, search_count DESC, last_searched_at DESC
            LIMIT ?
            """, [.text(SearchHistoryRules.normalize(prefix)), .text(SearchHistoryRules.normalize(prefix)), .int(limit)]) {
            SearchHistoryEntrySnapshot(query: $0.text(0) ?? "", searchCount: $0.int(1), successfulPlayCount: $0.int(2), lastSearchedAt: $0.date(3) ?? .distantPast)
        }
        return rows ?? []
    }
}

/// `ListeningHistoryEntry` in SQLite: one row per play.
public actor SQLiteListeningHistoryStore: ListeningHistoryStoring {
    private let db: SQLiteDatabase

    public init(path: String) throws {
        db = try SQLiteDatabase(path: path)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS listening_history (
                id INTEGER PRIMARY KEY,
                media_id TEXT NOT NULL,
                title TEXT NOT NULL,
                artist TEXT NOT NULL,
                album TEXT,
                artwork_url TEXT,
                streaming_service TEXT NOT NULL,
                started_at REAL NOT NULL,
                ended_at REAL,
                listened_seconds REAL NOT NULL DEFAULT 0,
                was_scrobbled INTEGER NOT NULL DEFAULT 0,
                scrobbled_at REAL,
                origin TEXT
            )
            """)
        try db.execute("CREATE INDEX IF NOT EXISTS listening_history_started ON listening_history (started_at DESC)")
    }

    public func recordPlay(_ ref: PlayableRef, startedAt: Date, listenedSeconds: Double) {
        try? db.execute("""
            INSERT INTO listening_history (media_id, title, artist, album, artwork_url, streaming_service, started_at, ended_at, listened_seconds)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, [.text(ref.sourceTrackID), .text(ref.title), .text(ref.artist), .text(ref.album), .text(ref.artworkURL?.absoluteString),
                  .text(ref.sourceID), .date(startedAt), .date(.now), .real(max(listenedSeconds, 0))])
    }

    public func recentPlays(limit: Int = 200, minimumSeconds: Double = 30) -> [PlayableRef] {
        var seen = Set<String>()
        let rows = try? db.query("""
            SELECT streaming_service, media_id, title, artist, artwork_url, album FROM listening_history
            WHERE listened_seconds >= ? ORDER BY started_at DESC LIMIT ?
            """, [.real(minimumSeconds), .int(limit)]) { r -> PlayableRef? in
            let service = r.text(0) ?? "", id = r.text(1) ?? ""
            guard seen.insert("\(service):\(id)").inserted else { return nil }
            return PlayableRef(songID: nil, sourceID: service, sourceTrackID: id, title: r.text(2) ?? "", artist: r.text(3) ?? "",
                               artworkURL: r.text(4).flatMap(URL.init(string:)), album: r.text(5))
        }
        return rows?.compactMap { $0 } ?? []
    }
}
