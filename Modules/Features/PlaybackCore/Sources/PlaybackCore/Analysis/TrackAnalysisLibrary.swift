#if canImport(AVFoundation) // Android: uses the Apple audio stack (excluded); Media3 counterpart in Kotlin, analysis phase 5
//
//  TrackAnalysisLibrary.swift
//  PlaybackCore
//
//  Analyses tracks once their audio is fully in the disk cache, and remembers the results.
//

import Foundation
import Models
import Observation
import Utilities

/// What was written next to a cached track's audio.
struct StoredAnalysis: Codable {
    var version: Int
    var songKey: String
    var analysis: TrackAnalysis
}

/// Where the app asks "what do we know about this song?".
///
/// Results live in the audio cache, one `<hash>.analysis` file beside each `<hash>.audio`, so they
/// go when the audio is evicted and they describe exactly the file that plays (cue times line up
/// with it). In memory they are indexed by `PlaybackQueue.songKey`, so a queue row finds its
/// numbers without knowing which service or rendition played.
///
/// Analysis runs at utility priority and only reads a finished file: nothing here is on the
/// start path, and a track that is not cached yet simply has no result.
@MainActor @Observable
public final class TrackAnalysisLibrary {
    public static let shared = TrackAnalysisLibrary(cache: .shared)

    private let cache: AudioCache
    private var bySong: [String: TrackAnalysis] = [:]
    /// File name (hash) → what to analyse once its audio is complete.
    @ObservationIgnored private var wanted: [String: (songKey: String, cacheKey: String)] = [:]
    @ObservationIgnored private var finished: Set<String> = []
    @ObservationIgnored private var running: Set<String> = []
    @ObservationIgnored private var started = false
    /// Song → file name of its cached audio, so the editor can read the audio again.
    @ObservationIgnored private var audioName: [String: String] = [:]

    /// Called after each new result, so a plan made without it can be made again.
    @ObservationIgnored public var onUpdate: (@MainActor () -> Void)?

    init(cache: AudioCache) {
        self.cache = cache
    }

    /// The analysis of a song, if its audio has been cached and analysed.
    public func analysis(for ref: PlayableRef) -> TrackAnalysis? {
        start()
        return bySong[PlaybackQueue.songKey(ref)]
    }

    /// Peaks of `length` seconds of the song from `start`, read from its cached audio. Empty when the
    /// song is not cached (or not analysed yet): the editor then draws a flat line.
    public func windowPeaks(for ref: PlayableRef, start: Double, length: Double, count: Int) async -> [UInt8] {
        self.start()
        guard let name = audioName[PlaybackQueue.songKey(ref)] else { return [] }
        // AVFoundation chooses a reader by file extension, and `.audio` is not one it knows.
        let link = FileManager.default.temporaryDirectory.appendingPathComponent("window-\(UUID().uuidString).m4a")
        let source = cache.store.directory.appendingPathComponent(name + ".audio")
        guard (try? FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)) != nil else { return [] }
        defer { try? FileManager.default.removeItem(at: link) }
        return await TrackAnalyzer.windowPeaks(url: link, start: start, length: length, count: count)
    }

    /// Says a track is playing or about to, from the cache entry `cacheKey`. It is analysed as soon
    /// as the entry is complete (at once if it already is), unless that was done before.
    public func register(_ ref: PlayableRef, cacheKey: String?) {
        guard let cacheKey else { return }
        start()
        let name = AudioCacheStore.fileName(for: cacheKey)
        guard !finished.contains(name) else { return }
        wanted[name] = (PlaybackQueue.songKey(ref), cacheKey)
        let cache = cache
        // The disk check is off the main actor.
        Task.detached(priority: .utility) { [weak self] in
            if cache.state(for: cacheKey) == "hit" { await self?.analyse(name) }
        }
    }

    // MARK: - Work

    private func start() {
        guard !started else { return }
        started = true
        let cache = cache
        Task.detached(priority: .utility) { [weak self] in
            let stored = Self.readStored(in: cache.store.directory)
            await self?.adopt(stored)
        }
        Task { [weak self, completions = cache.completions] in
            for await key in completions { self?.analyse(AudioCacheStore.fileName(for: key)) }
        }
    }

    private func adopt(_ stored: [(name: String, value: StoredAnalysis)]) {
        for (name, value) in stored {
            finished.insert(name)
            bySong[value.songKey] = value.analysis
            audioName[value.songKey] = name
        }
    }

    private func analyse(_ name: String) {
        guard let job = wanted[name], !finished.contains(name), running.insert(name).inserted else { return }
        let store = cache.store
        Task.detached(priority: .utility) { [weak self] in
            let began = ContinuousClock.now
            let result = await Self.run(key: job.cacheKey, songKey: job.songKey, store: store)
            let ms = PlaybackStartTrace.ms(ContinuousClock.now - began)
            await self?.finish(name, songKey: job.songKey, result: result, ms: ms)
        }
    }

    private func finish(_ name: String, songKey: String, result: TrackAnalysis?, ms: Int) {
        running.remove(name)
        // Tried is tried: a track with no usable pulse is not retried on every play.
        finished.insert(name)
        wanted[name] = nil
        guard let result else {
            PerfLog.info("[ANALYSIS] '\(songKey)' no result in \(ms) ms")
            return
        }
        bySong[songKey] = result
        audioName[songKey] = name
        onUpdate?()
        PerfLog.info("[ANALYSIS] '\(songKey)' \(Int(result.bpm.rounded())) BPM (strength \(String(format: "%.2f", result.tempoStrength))), \(result.key?.camelot ?? "no key"), \(result.engine.rawValue) in \(ms) ms")
    }

    /// Decodes and analyses the cached file, and stores the result beside it.
    nonisolated private static func run(key: String, songKey: String, store: AudioCacheStore) async -> TrackAnalysis? {
        // AVFoundation chooses a reader by file extension, and `.audio` is not one it knows.
        let link = FileManager.default.temporaryDirectory.appendingPathComponent("analysis-\(UUID().uuidString).m4a")
        guard (try? FileManager.default.createSymbolicLink(at: link, withDestinationURL: store.audioURL(key))) != nil else { return nil }
        defer { try? FileManager.default.removeItem(at: link) }
        guard let result = try? await TrackAnalyzer.analyze(url: link) else { return nil }
        let stored = StoredAnalysis(version: TrackAnalysis.version, songKey: songKey, analysis: result)
        try? JSONEncoder().encode(stored).write(to: store.analysisURL(key), options: .atomic)
        return result
    }

    nonisolated private static func readStored(in directory: URL) -> [(name: String, value: StoredAnalysis)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { file in
            guard file.pathExtension == "analysis", let data = try? Data(contentsOf: file),
                  let value = try? JSONDecoder().decode(StoredAnalysis.self, from: data),
                  value.version == TrackAnalysis.version
            else { return nil }
            return (file.deletingPathExtension().lastPathComponent, value)
        }
    }
}
#endif
