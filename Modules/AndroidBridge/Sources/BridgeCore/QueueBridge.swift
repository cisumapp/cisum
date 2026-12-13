import Foundation
import Models
import PlaybackCore

/// `queue.*`: the app's play queue, the same `PlaybackQueue` iOS runs.
///
/// Swift owns order, shuffle and the playback mode; Kotlin mirrors `entries` into Media3's
/// playlist (with Media3's own shuffle off) and reports where the player went with `queue.jump`.
/// Every op replies with the whole state, so Kotlin never has to guess what an op changed.
extension Bridge {
    @MainActor static let queue = PlaybackQueue()

    struct QueueState: Encodable {
        let entries: [PlayableRef]
        let position: Int?
        let mode: String
    }

    static func queueCall(_ op: String, _ args: [String: String]) async throws -> String {
        func int(_ key: String) throws -> Int {
            guard let v = args[key].flatMap(Int.init) else { throw Failure("queue.\(op): missing '\(key)'") }
            return v
        }
        func refs() throws -> [PlayableRef] {
            guard let json = args["refs"] else { throw Failure("queue.\(op): missing 'refs'") }
            return try JSONDecoder().decode([PlayableRef].self, from: Data(json.utf8))
        }
        // Decoded off the main actor; only the queue mutation hops to it.
        let incoming = ["replace", "append", "appendUnique"].contains(op) ? try refs() : []
        let index = ["jump", "remove", "move", "replace"].contains(op) ? try int(op == "move" ? "from" : op == "replace" ? "start" : "index") : 0
        let destination = op == "move" ? try int("to") : 0
        let mode = op == "setMode" ? args["mode"].flatMap(PlaybackMode.init(rawValue:)) : nil
        if op == "setMode", mode == nil { throw Failure("queue.setMode: bad 'mode'") }

        let state: QueueState = try await MainActor.run {
            let q = queue
            switch op {
            case "replace": q.replace(with: incoming, startIndex: index, shuffled: args["shuffled"] == "true")
            case "append": q.append(incoming)
            case "appendUnique": q.appendUnique(incoming)
            case "jump": q.jump(to: index)
            case "remove": q.remove(at: index)
            case "move": q.move(from: index, to: destination)
            case "setMode": q.mode = mode!
            case "cycleMode": q.cycleMode()
            case "clear": q.clear()
            case "state": break
            default: throw Failure("unknown method 'queue.\(op)'")
            }
            return QueueState(entries: q.entries, position: q.position, mode: q.mode.rawValue)
        }
        return try encode(state)
    }
}
