import Foundation
import Models

/// Which track on another service a song is, once the matcher has decided: the part of iOS's
/// `SongSource` Android needs. A Spotify or Apple Music song is matched against YouTube Music
/// once, ever, and every later play reads the answer here, as the resolver's step 2 does on iOS.
///
/// ponytail: keyed by the ref the song was played as, not a canonical Song. The canonical
/// song graph (one Song, every service's SongSource) comes when Android imports libraries.
public actor SQLiteSongBindingStore {
    private let db: SQLiteDatabase

    public init(path: String) throws {
        db = try SQLiteDatabase(path: path)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS song_bindings (
                ref_source TEXT NOT NULL,
                ref_track TEXT NOT NULL,
                source_id TEXT NOT NULL,
                source_track_id TEXT NOT NULL,
                created_at REAL NOT NULL,
                PRIMARY KEY (ref_source, ref_track, source_id)
            )
            """)
    }

    /// The track on `sourceID` this ref was matched to, if it has been.
    public func binding(for ref: PlayableRef, on sourceID: String) -> String? {
        let rows = try? db.query(
            "SELECT source_track_id FROM song_bindings WHERE ref_source = ? AND ref_track = ? AND source_id = ?",
            [.text(ref.sourceID), .text(ref.sourceTrackID), .text(sourceID)]
        ) { $0.text(0) }
        return rows?.first ?? nil
    }

    public func bind(_ ref: PlayableRef, on sourceID: String, to trackID: String) {
        try? db.execute("""
            INSERT INTO song_bindings (ref_source, ref_track, source_id, source_track_id, created_at) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(ref_source, ref_track, source_id) DO UPDATE SET source_track_id = excluded.source_track_id
            """, [.text(ref.sourceID), .text(ref.sourceTrackID), .text(sourceID), .text(trackID), .date(.now)])
    }

    /// Forgets a match, so the next play matches again (the track stopped playing).
    public func unbind(_ ref: PlayableRef, on sourceID: String) {
        try? db.execute(
            "DELETE FROM song_bindings WHERE ref_source = ? AND ref_track = ? AND source_id = ?",
            [.text(ref.sourceID), .text(ref.sourceTrackID), .text(sourceID)]
        )
    }
}
