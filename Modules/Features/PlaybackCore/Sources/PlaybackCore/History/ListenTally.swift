import Foundation
import Models

/// One play in progress: the recording that resolved, when it started, and the seconds actually
/// heard. The player ticks it with the playhead; it ends as a listening-history row.
public struct ListenTally: Sendable {
    public let ref: PlayableRef
    public let startedAt: Date
    public private(set) var listened: Double = 0
    private var lastTick: Double?

    public init(ref: PlayableRef, startedAt: Date = Date()) {
        self.ref = ref
        self.startedAt = startedAt
    }

    /// Listened time grows only while playing, by the gap between ticks: a seek is a jump, not
    /// listening, so gaps over a second are not counted.
    public mutating func tick(_ seconds: Double, isPlaying: Bool) {
        if let lastTick, isPlaying, seconds > lastTick, seconds - lastTick <= 1 {
            listened += seconds - lastTick
        }
        lastTick = seconds
    }

    /// Under a second is a failed start, not a play.
    public var isPlay: Bool { listened >= 1 }
}
