import Foundation
import SwiftToolchainCSQLite

/// A thin SQLite connection: run statements with `?` arguments, read rows back as text, numbers
/// and dates. Not thread-safe; each store owns one inside its actor.
///
/// ponytail: hand-written over the C API for the handful of tables Android needs. Move to GRDB if
/// the stores grow joins and migrations past a `user_version` bump.
public final class SQLiteDatabase {
    public enum Value: Sendable {
        case text(String?)
        case int(Int)
        case real(Double?)
        case date(Date?)
    }

    public struct Failure: Error, CustomStringConvertible {
        public let description: String
    }

    private static let opening = NSLock()
    private var db: OpaquePointer?

    /// Opens (creating if needed) the database at `path`; ":memory:" for a throwaway one.
    public init(path: String) throws {
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "out of memory"
            sqlite3_close(db)
            throw Failure(description: "open \(path): \(message)")
        }
        // Several stores open the same file at once at launch: wait for the other's lock, don't fail.
        // SQLite never waits while a new file switches to WAL, so those go one at a time.
        sqlite3_busy_timeout(db, 5000)
        try Self.opening.withLock { try execute("PRAGMA journal_mode=WAL") }
    }

    deinit { sqlite3_close(db) }

    /// The database's schema version, for one-way migrations.
    public var userVersion: Int {
        get { (try? query("PRAGMA user_version") { $0.int(0) }.first) ?? 0 }
        set { try? execute("PRAGMA user_version = \(newValue)") }
    }

    public func execute(_ sql: String, _ args: [Value] = []) throws {
        _ = try query(sql, args) { _ in () }
    }

    public func query<T>(_ sql: String, _ args: [Value] = [], row: (Row) -> T) throws -> [T] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw error(sql) }
        defer { sqlite3_finalize(stmt) }
        for (i, arg) in args.enumerated() {
            let index = Int32(i + 1)
            switch arg {
            case let .text(s?): sqlite3_bind_text(stmt, index, s, -1, Self.transient)
            case let .int(n): sqlite3_bind_int64(stmt, index, Int64(n))
            case let .real(d?): sqlite3_bind_double(stmt, index, d)
            case let .date(d?): sqlite3_bind_double(stmt, index, d.timeIntervalSince1970)
            case .text(nil), .real(nil), .date(nil): sqlite3_bind_null(stmt, index)
            }
        }
        var rows: [T] = []
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: rows.append(row(Row(stmt: stmt)))
            case SQLITE_DONE: return rows
            default: throw error(sql)
            }
        }
    }

    public struct Row {
        fileprivate let stmt: OpaquePointer?
        public func isNull(_ i: Int32) -> Bool { sqlite3_column_type(stmt, i) == SQLITE_NULL }
        public func text(_ i: Int32) -> String? { sqlite3_column_text(stmt, i).map { String(cString: $0) } }
        public func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(stmt, i)) }
        public func real(_ i: Int32) -> Double? { isNull(i) ? nil : sqlite3_column_double(stmt, i) }
        public func date(_ i: Int32) -> Date? { real(i).map(Date.init(timeIntervalSince1970:)) }
    }

    private func error(_ sql: String) -> Failure {
        Failure(description: "\(sql.prefix(60)): \(String(cString: sqlite3_errmsg(db)))")
    }

    // SQLITE_TRANSIENT: SQLite copies the bound text before the call returns.
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
}
