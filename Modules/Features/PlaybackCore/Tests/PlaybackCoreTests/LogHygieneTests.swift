//
//  LogHygieneTests.swift
//  PlaybackCoreTests
//
//  A warning in the console should mean something is wrong. These pin the paths that used to warn
//  while behaving exactly as designed, so a real warning is not buried under them again.
//

import Foundation
import Models
@testable import PlaybackCore
import ProviderSDK
import Testing
import Utilities

/// Collects what `PerfLog` writes at warning level or above while a test body runs.
private final class WarningCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func record(_ level: PerfLog.Level, _ text: String) {
        guard level >= .warning else { return }
        lock.lock()
        lines.append(text)
        lock.unlock()
    }

    func matching(_ needle: String) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines.filter { $0.contains(needle) }
    }
}

private actor SearchOnlyStreamingSource: MusicSource {
    nonisolated let id = "youtube_music"
    nonisolated let capabilities: SourceCapability = [.search, .stream]
    nonisolated var displayName: String {
        id
    }

    func searchTracks(query _: String, limit _: Int) async throws -> [SourceTrack] {
        [SourceTrack(id: "v1", title: "Ivy", artist: "Frank Ocean", durationSeconds: 249)]
    }

    func stream(trackID: String, quality _: QualityHint) async throws -> SourceStream {
        try await streamCandidates(trackID: trackID, quality: .high)[0]
    }

    func streamCandidates(trackID _: String, quality _: QualityHint) async throws -> [SourceStream] {
        [SourceStream(url: URL(string: "https://cdn.example.com/a.m4a")!, kind: .direct, mimeType: "audio/mp4", bitrate: 128_000)]
    }
}

@MainActor
@Suite("Resolution log hygiene", .serialized)
struct ResolutionLogHygieneTests {
    /// Apple Music and Spotify results are catalogue-only: the registry has no source of that id, and
    /// resolution is meant to search the streaming providers instead. That is the normal path, so it
    /// must not log at warning level (it used to log "NOT FOUND" for every such play).
    @Test("playing a catalogue-only result resolves without a warning")
    func unregisteredSourceDoesNotWarn() async throws {
        let collector = WarningCollector()
        PerfLog.observer = { collector.record($0, $1) }
        defer { PerfLog.observer = nil }

        let resolver = PlaybackResolver(sources: SourceRegistry(sources: [SearchOnlyStreamingSource()]))
        resolver.bindings = { _ in [] }
        let ref = PlayableRef(
            songID: nil,
            sourceID: "apple_music",
            sourceTrackID: "1193069189",
            title: "Ivy",
            artist: "Frank Ocean",
            durationSeconds: 249
        )

        let ranked = try await resolver.resolve(ref)

        #expect(ranked.first?.sourceID == "youtube_music")
        #expect(collector.matching("SourceRegistry.source(for:").isEmpty)
    }
}
