//
//  TrackAnalysisLibraryTests.swift
//  PlaybackCoreTests
//

import AVFoundation
import Foundation
import Models
@testable import PlaybackCore
import Testing

@Suite("Track analysis library", .serialized)
@MainActor
struct TrackAnalysisLibraryTests {
    private let key = "youtube_music|testtrack#140"
    private let ref = PlayableRef(songID: nil, sourceID: "youtube_music", sourceTrackID: "testtrack", title: "Click Track", artist: "Metronome")

    /// 30 s of clicks at 100 BPM as AAC, the container the cache holds.
    private func writeClicks(to url: URL) throws {
        let rate = 44100.0
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let frames = AVAudioFrameCount(30 * rate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for channel in 0 ..< 2 { buffer.floatChannelData![channel].update(repeating: 0, count: Int(frames)) }
        var time = 0.3
        while Int((time + 0.02) * rate) < Int(frames) {
            for i in 0 ..< 800 {
                let sample = 0.8 * exp(-Float(i) / 120) * Float(sin(2 * Double.pi * 1500 * Double(i) / rate))
                for channel in 0 ..< 2 { buffer.floatChannelData![channel][Int(time * rate) + i] += sample }
            }
            time += 0.6
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        try file.write(from: buffer)
    }

    private func fileSize(_ url: URL) throws -> Int64 {
        Int64(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
    }

    /// A cache directory holding one complete entry for `key`.
    private func makeCache() throws -> (AudioCache, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("analysis-\(UUID().uuidString)")
        let cache = AudioCache(directory: directory)
        let source = directory.appendingPathComponent("source.m4a")
        try writeClicks(to: source)
        let size = try fileSize(source)
        try FileManager.default.moveItem(at: source, to: cache.store.audioURL(key))
        try JSONEncoder().encode(AudioCacheStore.Meta(total: size, contentType: "public.mpeg-4-audio")).write(to: cache.store.metaURL(key))
        return (cache, directory)
    }

    private func wait(for library: TrackAnalysisLibrary, seconds: Double = 20) async -> TrackAnalysis? {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if let found = library.analysis(for: ref) { return found }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    @Test("a complete cached track is analysed in the background and stored beside its audio")
    func analysesCompleteTrack() async throws {
        let (cache, directory) = try makeCache()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = TrackAnalysisLibrary(cache: cache)

        #expect(library.analysis(for: ref) == nil)
        library.register(ref, cacheKey: key)
        let found = try #require(await wait(for: library))
        #expect(abs(found.bpm - 100) < 1)
        #expect(FileManager.default.fileExists(atPath: cache.store.analysisURL(key).path))

        // A fresh library (the next launch) finds it on disk and does not need the audio again.
        try FileManager.default.removeItem(at: cache.store.audioURL(key))
        let relaunched = TrackAnalysisLibrary(cache: cache)
        let remembered = try #require(await wait(for: relaunched))
        #expect(remembered == found)
    }

    @Test("a track whose audio is not all in the cache yet is left alone")
    func partialEntryWaits() async throws {
        let (cache, directory) = try makeCache()
        defer { try? FileManager.default.removeItem(at: directory) }
        // Make the entry look partial: the meta claims more bytes than the file has.
        let size = try fileSize(cache.store.audioURL(key))
        try JSONEncoder().encode(AudioCacheStore.Meta(total: size + 1000, contentType: "public.mpeg-4-audio")).write(to: cache.store.metaURL(key))

        let library = TrackAnalysisLibrary(cache: cache)
        library.register(ref, cacheKey: key)
        try await Task.sleep(for: .seconds(1))
        #expect(library.analysis(for: ref) == nil)
        #expect(!FileManager.default.fileExists(atPath: cache.store.analysisURL(key).path))
    }

    @Test("the chip hides what it cannot trust")
    func chip() {
        let key = MusicalKey(tonic: 9, isMinor: true, confidence: 0.9)
        let weakKey = MusicalKey(tonic: 9, isMinor: true, confidence: 0.2)
        func analysis(strength: Double, key: MusicalKey?) -> TrackAnalysis {
            TrackAnalysis(duration: 200, bpm: 127.6, tempoStrength: strength, beats: [], key: key, introEnd: nil, outroStart: nil)
        }
        #expect(analysis(strength: 0.6, key: key).chip == "128 · 8A")
        #expect(analysis(strength: 0.6, key: weakKey).chip == "128")
        #expect(analysis(strength: 0.1, key: key).chip == "8A")
        #expect(analysis(strength: 0.1, key: weakKey).chip == nil)
    }
}
