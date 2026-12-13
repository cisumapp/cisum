#if canImport(AVFoundation) // Apple audio stack. Android: Media3 engine in Kotlin; analysis is phase 5 (docs/ANDROID-ARCHITECTURE.md)
//
//  PlaybackStartTrace.swift
//  PlaybackCore
//
//  One play's timeline, from the request to the first audible frame, logged as a single line.
//

import AVFoundation
import Foundation
import Utilities

/// Times one track start and logs it as one greppable line.
///
/// Every log line it writes starts with a tag, so a whole session's starts, stalls and slow spots
/// come out of one filter (`log show … | grep '\[START'`):
///
/// ```
/// [START] 'Christmas Time' 5915 ms · resolve 708 · hand-off 2 · ready 4101 · audible 1104 · net 1.1 MB in 3.9 s (2.3 Mbps) · youtube_music progressiveAudio · cache=off · eq=tap · next-deck@+720
/// [START-SLOW] … (the same line, as a warning, when it took longer than `slowThreshold`)
/// ```
///
/// The phases are consecutive, so they add up to the total: `resolve` is the provider lookup,
/// `hand-off` the engine building the item, `ready` AVFoundation opening the asset until
/// `.readyToPlay`, `audible` from ready until the clock first moves while playing.
@MainActor
public final class PlaybackStartTrace {
    /// A start slower than this is logged as a warning: it is the one to investigate.
    public static let slowThreshold: Duration = .milliseconds(1500)

    public let title: String
    private let began = ContinuousClock.now
    private var phases: [(name: String, at: Duration)] = []
    private var details: [String] = []
    private(set) var isFinished = false

    public init(title: String) {
        self.title = title
    }

    /// Time since the request, for "+N ms" notes.
    public var elapsed: Duration { ContinuousClock.now - began }

    /// Ends the current phase as `name`. A phase marked twice keeps its first time.
    public func phase(_ name: String) {
        guard !isFinished, !phases.contains(where: { $0.name == name }) else { return }
        phases.append((name, elapsed))
    }

    /// A fact worth having on the summary line (source, cache state, …).
    public func detail(_ text: String) {
        guard !isFinished else { return }
        details.append(text)
    }

    /// A timestamped event during the start, logged at once as `[START+]` so the order of things
    /// (a waiting reason, the next track's deck starting to load) is visible.
    public func event(_ text: String) {
        guard !isFinished else { return }
        PerfLog.info("[START+] '\(title)' +\(Self.ms(elapsed)) \(text)")
    }

    /// Logs the summary. Called once, at the first audible frame.
    func finish(item: AVPlayerItem?) {
        guard !isFinished else { return }
        phase("audible")
        if let net = Self.network(item) { details.insert(net, at: 0) }
        isFinished = true

        var previous: Duration = .zero
        let steps = phases.map { phase -> String in
            defer { previous = phase.at }
            return "\(phase.name) \(Self.ms(phase.at - previous))"
        }
        let total = phases.last?.at ?? elapsed
        let line = (["'\(title)' \(Self.ms(total)) ms"] + steps + details).joined(separator: " · ")
        if total > Self.slowThreshold {
            PerfLog.warning("[START-SLOW] \(line)")
        } else {
            PerfLog.info("[START] \(line)")
        }
        CisumSignpost.playback.event("first-audio", "\(title) \(Self.ms(total)) ms")
    }

    /// What AVFoundation's access log says it moved to get here: separates "the network was slow"
    /// from "the bytes were here and something else waited".
    private static func network(_ item: AVPlayerItem?) -> String? {
        guard let events = item?.accessLog()?.events, !events.isEmpty else { return nil }
        let bytes = events.reduce(Int64(0)) { $0 + $1.numberOfBytesTransferred }
        // transferDuration is -1 when AVFoundation did not measure it.
        let seconds = events.reduce(0.0) { $0 + max($1.transferDuration, 0) }
        guard bytes > 0 else { return "net 0 B" }
        let mb = Double(bytes) / 1_048_576
        let rate = seconds > 0 ? String(format: " (%.1f Mbps)", Double(bytes) * 8 / seconds / 1_000_000) : ""
        return String(format: "net %.2f MB", mb) + (seconds > 0 ? String(format: " in %.2f s", seconds) : "") + rate
    }

    public nonisolated static func ms(_ duration: Duration) -> Int {
        Int(duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000)
    }
}
#endif
