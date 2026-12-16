import Foundation
import Models

/// Playlists and their rows in SQLite. Each row's value is kept as JSON beside the columns the
/// queries need (ponytail: add columns when a query needs another field).
public actor SQLitePlaylistStore: PlaylistStoring {
    private let db: SQLiteDatabase
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(path: String) throws {
        db = try SQLiteDatabase(path: path)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS playlist (
                id TEXT PRIMARY KEY,
                source TEXT NOT NULL,
                updated_at REAL NOT NULL,
                data TEXT NOT NULL
            )
            """)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS playlist_item (
                playlist_id TEXT NOT NULL,
                sort_index INTEGER NOT NULL,
                fingerprint TEXT NOT NULL,
                data TEXT NOT NULL,
                PRIMARY KEY (playlist_id, sort_index)
            )
            """)
    }

    public func playlistSnapshots() -> [PlaylistSnapshot] {
        decode(try? db.query("SELECT data FROM playlist ORDER BY updated_at DESC") { $0.text(0) })
    }

    public func itemSnapshots(for playlistID: String) -> [PlaylistItemSnapshot] {
        decode(try? db.query("SELECT data FROM playlist_item WHERE playlist_id = ? ORDER BY sort_index", [.text(playlistID)]) { $0.text(0) })
    }

    public func allItemSnapshots() -> [PlaylistItemSnapshot] {
        decode(try? db.query("SELECT data FROM playlist_item") { $0.text(0) })
    }

    public func ensureSavedPlaylist() {
        guard playlist(PlaylistRules.savedPlaylistID) == nil else { return }
        save(PlaylistSnapshot(playlistID: PlaylistRules.savedPlaylistID, title: "Saved", sourceProvider: .local))
    }

    @discardableResult
    public func createLocalPlaylist(title: String, source: PlaylistSource = .local) -> String {
        let id = "\(source == .shared ? "shared" : "local").\(UUID().uuidString)"
        save(PlaylistSnapshot(playlistID: id, title: title, sourceProvider: source))
        return id
    }

    public func appendItem(_ snapshot: PlaylistItemSnapshot, to playlistID: String) {
        let existing = itemSnapshots(for: playlistID)
        guard !existing.contains(where: { $0.sourceTrackFingerprint == snapshot.sourceTrackFingerprint }) else { return }
        var item = snapshot
        item.playlistID = playlistID
        item.createdAt = .now
        insert(item, at: (existing.map(\.sortIndex).max() ?? -1) + 1)
        touch(playlistID, itemCount: existing.count + 1)
    }

    public func removeItem(fingerprint: String, from playlistID: String) {
        let remaining = itemSnapshots(for: playlistID).filter { $0.sourceTrackFingerprint != fingerprint }
        try? db.execute("BEGIN")
        try? db.execute("DELETE FROM playlist_item WHERE playlist_id = ?", [.text(playlistID)])
        for (index, item) in remaining.enumerated() { insert(item, at: index) }
        try? db.execute("COMMIT")
        touch(playlistID, itemCount: remaining.count)
    }

    public func isSaved(fingerprint: String) -> Bool {
        let rows = try? db.query("SELECT 1 FROM playlist_item WHERE playlist_id = ? AND fingerprint = ? LIMIT 1",
                                 [.text(PlaylistRules.savedPlaylistID), .text(fingerprint)]) { $0.int(0) }
        return !(rows ?? []).isEmpty
    }

    public func renamePlaylist(playlistID: String, title: String) {
        guard let p = playlist(playlistID) else { return }
        save(p.with(title: title, updatedAt: .now))
    }

    public func deletePlaylist(playlistID: String) {
        try? db.execute("DELETE FROM playlist_item WHERE playlist_id = ?", [.text(playlistID)])
        try? db.execute("DELETE FROM playlist WHERE id = ?", [.text(playlistID)])
    }

    public func localPlaylistRefs() -> [LocalPlaylistRef] {
        playlistSnapshots().filter { $0.sourceProvider == .local }.map { LocalPlaylistRef(id: $0.playlistID, title: $0.title) }
    }

    /// An imported playlist, as iOS's ImportDownloadManager writes one: the playlist already
    /// imported from the same source keeps its id and date, and its rows are replaced.
    @discardableResult
    public func importPlaylist(_ snapshot: PlaylistSnapshot, items: [PlaylistItemSnapshot]) -> String {
        let existing = playlistSnapshots().first {
            $0.sourceProvider == snapshot.sourceProvider && $0.sourcePlaylistID != nil && $0.sourcePlaylistID == snapshot.sourcePlaylistID
        }
        let id = existing?.playlistID ?? snapshot.playlistID
        save(PlaylistSnapshot(playlistID: id, title: snapshot.title, subtitle: snapshot.subtitle, descriptionText: snapshot.descriptionText,
                              artworkURLString: snapshot.artworkURLString, sourceProvider: snapshot.sourceProvider,
                              sourcePlaylistID: snapshot.sourcePlaylistID, sourceURLString: snapshot.sourceURLString,
                              sourceOwnerName: snapshot.sourceOwnerName, itemCount: items.count,
                              importedAt: existing?.importedAt ?? .now, updatedAt: .now))
        try? db.execute("BEGIN")
        try? db.execute("DELETE FROM playlist_item WHERE playlist_id = ?", [.text(id)])
        for (index, item) in items.enumerated() {
            var row = item
            row.playlistID = id
            insert(row, at: index)
        }
        try? db.execute("COMMIT")
        return id
    }

    // MARK: -

    private func playlist(_ id: String) -> PlaylistSnapshot? {
        let rows: [PlaylistSnapshot] = decode(try? db.query("SELECT data FROM playlist WHERE id = ?", [.text(id)]) { $0.text(0) })
        return rows.first
    }

    private func save(_ p: PlaylistSnapshot) {
        guard let data = try? encoder.encode(p) else { return }
        try? db.execute("INSERT OR REPLACE INTO playlist (id, source, updated_at, data) VALUES (?, ?, ?, ?)",
                        [.text(p.playlistID), .text(p.sourceProvider.rawValue), .date(p.updatedAt), .text(String(decoding: data, as: UTF8.self))])
    }

    private func insert(_ item: PlaylistItemSnapshot, at index: Int) {
        var item = item
        item.sortIndex = index
        guard let data = try? encoder.encode(item) else { return }
        try? db.execute("INSERT OR REPLACE INTO playlist_item (playlist_id, sort_index, fingerprint, data) VALUES (?, ?, ?, ?)",
                        [.text(item.playlistID), .int(index), .text(item.sourceTrackFingerprint), .text(String(decoding: data, as: UTF8.self))])
    }

    private func touch(_ id: String, itemCount: Int) {
        guard let p = playlist(id) else { return }
        save(p.with(itemCount: itemCount, updatedAt: .now))
    }

    private func decode<T: Decodable>(_ rows: [String?]?) -> [T] {
        (rows ?? []).compactMap { $0.flatMap { try? decoder.decode(T.self, from: Data($0.utf8)) } }
    }
}

private extension PlaylistSnapshot {
    func with(title: String? = nil, itemCount: Int? = nil, updatedAt: Date) -> PlaylistSnapshot {
        PlaylistSnapshot(playlistID: playlistID, title: title ?? self.title, subtitle: subtitle, descriptionText: descriptionText,
                         artworkURLString: artworkURLString, sourceProvider: sourceProvider, sourcePlaylistID: sourcePlaylistID,
                         sourceURLString: sourceURLString, sourceOwnerName: sourceOwnerName, sourceChecksum: sourceChecksum,
                         itemCount: itemCount ?? self.itemCount, importedAt: importedAt, updatedAt: updatedAt, lastPlayedAt: lastPlayedAt)
    }
}
