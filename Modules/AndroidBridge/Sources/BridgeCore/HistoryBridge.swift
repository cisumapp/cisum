import Foundation
import Models
import PlaybackCore
import SQLiteStore

/// `listen.*`, `history.*`, `search.*`: listening and search history in SQLite, through the same
/// protocols and rules the SwiftData stores follow on iOS.
///
/// The play in progress is a `ListenTally`, ticked with the playhead as iOS's PlayerViewModel does;
/// a finished play of a second or more becomes a history row (AppBootstrap's rule).
extension Bridge {
    /// One file for every store, in the XDG data directory ($HOME/.local/share on Android: the
    /// app points HOME at its files directory).
    static let databasePath: String = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "cisum", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "library.sqlite").path
    }()

    static let listeningHistory: Result<SQLiteListeningHistoryStore, Error> = Result { try SQLiteListeningHistoryStore(path: databasePath) }
    static let searchHistory: Result<SQLiteSearchHistoryStore, Error> = Result { try SQLiteSearchHistoryStore(path: databasePath) }

    actor Listening {
        var tally: ListenTally?
        /// Ends the play in progress; returns it when it counts as a play.
        func finish() -> ListenTally? {
            defer { tally = nil }
            return tally?.isPlay == true ? tally : nil
        }
        func begin(_ ref: PlayableRef) -> ListenTally? {
            let done = finish()
            tally = ListenTally(ref: ref)
            return done
        }
        func tick(_ seconds: Double, _ playing: Bool) { tally?.tick(seconds, isPlaying: playing) }
    }
    static let listening = Listening()

    static func historyCall(_ method: String, _ args: [String: String]) async throws -> String {
        func arg(_ k: String) throws -> String {
            guard let v = args[k] else { throw Failure("\(method): missing '\(k)'") }
            return v
        }
        func ref() throws -> PlayableRef { try JSONDecoder().decode(PlayableRef.self, from: Data(try arg("ref").utf8)) }
        func record(_ done: ListenTally?) async throws {
            guard let done else { return }
            try await listeningHistory.get().recordPlay(done.ref, startedAt: done.startedAt, listenedSeconds: done.listened)
        }

        switch method {
        case "listen.begin": try await record(await listening.begin(try ref()))
        case "listen.tick": await listening.tick(Double(try arg("seconds")) ?? 0, args["playing"] == "true")
        case "listen.finish": try await record(await listening.finish())
        case "history.jumpBackIn": return try encode(try await listeningHistory.get().jumpBackIn())
        case "history.recentPlays":
            return try encode(try await listeningHistory.get().recentPlays(
                limit: args["limit"].flatMap(Int.init) ?? 200,
                minimumSeconds: args["minimumSeconds"].flatMap(Double.init) ?? 30))
        case "history.import":
            // One-time move of the Kotlin app's old JSON history, oldest first, as unheard plays.
            let refs = try JSONDecoder().decode([PlayableRef].self, from: Data(try arg("refs").utf8))
            let now = Date()
            for (i, r) in refs.reversed().enumerated() {
                try await listeningHistory.get().recordPlay(r, startedAt: now.addingTimeInterval(Double(i - refs.count)), listenedSeconds: 0)
            }
        case "search.record": try await searchHistory.get().recordSearch(query: try arg("query"))
        case "search.remove": try await searchHistory.get().removeSearch(query: try arg("query"))
        case "search.top":
            return try encode(try await searchHistory.get().topCandidates(
                prefix: args["prefix"] ?? "", limit: args["limit"].flatMap(Int.init) ?? 20).map(\.query))
        default: throw Failure("unknown method '\(method)'")
        }
        return "{}"
    }
}
