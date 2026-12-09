//
//  BeatThisTests.swift
//  PlaybackCoreTests
//

import Foundation
@testable import PlaybackCore
import Testing

@Suite("Beat This! pipeline")
struct BeatThisTests {
    @Test("a long piece is cut into chunks that overlap, the last ending with the piece")
    func chunkStarts() {
        #expect(BeatThisPostprocessing.chunkStarts(frames: 1000) == [-6])
        #expect(BeatThisPostprocessing.chunkStarts(frames: 3000) == [-6, 1482, 1506])
        #expect(BeatThisPostprocessing.chunkStarts(frames: 1488) == [-6])
    }

    @Test("a chunk is padded with silence at either end up to the network's length")
    func chunkValues() {
        let bands = 2, frames = 10
        let mel = (0 ..< frames * bands).map { Float($0 + 1) }
        let v = BeatThisPostprocessing.chunkValues(mel, frames: frames, start: -3, bands: bands)
        #expect(v.count == BeatThisPostprocessing.chunk * bands)
        #expect(v[0 ..< 6].allSatisfy { $0 == 0 }) // three frames before the music
        #expect(Array(v[6 ..< 10]) == [1, 2, 3, 4]) // then the music
        #expect(v[6 + frames * bands ..< v.count].allSatisfy { $0 == 0 })
    }

    @Test("overlapping chunks keep the earlier one, and each chunk's border is dropped")
    func aggregate() {
        let n = BeatThisPostprocessing.chunk, border = BeatThisPostprocessing.border
        let a = [Float](repeating: 1, count: n), b = [Float](repeating: 2, count: n)
        let out = BeatThisPostprocessing.aggregate([a, b], starts: [-border, 1482], frames: 2976)
        #expect(out[0] == 1 && out[1487] == 1) // chunk a covers 0 ..< 1488
        #expect(out[1488] == 2 && out[2975] == 2) // chunk b from its border on
        // A border frame is never taken from a chunk when another covers it.
        let c = (0 ..< n).map { $0 < border ? Float(9) : 1 }
        #expect(!BeatThisPostprocessing.aggregate([c], starts: [0], frames: n).contains(9))
    }

    @Test("peaks are the highest logit within 3 frames and above zero, with adjacent ones merged")
    func peaks() {
        var logits = [Float](repeating: -5, count: 100)
        logits[10] = 3
        logits[30] = 2; logits[31] = 2 // a tie one frame apart: one beat between them
        logits[50] = -1 // a local maximum, but not above zero
        logits[70] = 4; logits[72] = 1 // 72 is not the maximum of its window
        #expect(BeatThisPostprocessing.peaks(logits) == [10, 30.5, 70])
    }

    @Test("a downbeat moves to the nearest beat")
    func downbeatsSnap() {
        var beat = [Float](repeating: -5, count: 400), down = beat
        for frame in [50, 100, 150, 200, 250] { beat[frame] = 3 }
        down[52] = 2; down[198] = 2 // two frames off a beat
        let grid = BeatThisPostprocessing.grid(beat: beat, downbeat: down)
        #expect(grid.beats == [1.0, 2.0, 3.0, 4.0, 5.0])
        #expect(grid.downbeats == [1.0, 4.0])
    }

    @Test("tempo is the usual gap between beats, folded into range, and regularity says how steady")
    func tempo() throws {
        let steady = BeatGrid(beats: (0 ..< 40).map { 0.5 * Double($0) }, downbeats: [])
        let t = try #require(steady.tempo)
        #expect(abs(t.bpm - 120) < 0.01 && t.regularity == 1)
        // 40 BPM is below the range: read as 80, the same pulse.
        #expect(abs(try #require(BeatGrid(beats: (0 ..< 20).map { 1.5 * Double($0) }, downbeats: []).tempo).bpm - 80) < 0.01)
        // A rubato stretch lowers regularity but not the tempo of the rest.
        let loose = BeatGrid(beats: (0 ..< 40).map { 0.5 * Double($0) + ($0 % 3 == 0 ? 0.12 : 0) }, downbeats: [])
        #expect(try #require(loose.tempo).regularity < 0.8)
        #expect(BeatGrid(beats: [0, 1], downbeats: []).tempo == nil)
    }

    @Test("analysis takes the model's grid when it has one, and keeps its own key, loudness and cues")
    func analysisUsesGrid() throws {
        let rate = TempoAnalyzer.sampleRate
        let samples = (0 ..< Int(40 * rate)).map { Float(0.3 * sin(2 * Double.pi * 440 * Double($0) / rate)) }
        let grid = BeatGrid(beats: (0 ..< 80).map { 0.5 * Double($0) }, downbeats: (0 ..< 20).map { 2.0 * Double($0) })
        let analysis = try #require(TrackAnalyzer.analyze(samples: samples, grid: grid))
        #expect(analysis.engine == .beatThis)
        #expect(abs(analysis.bpm - 120) < 0.01 && analysis.tempoStrength == 1)
        #expect(analysis.downbeats.count == 20)
        #expect(analysis.key != nil && analysis.loudness != nil)
        // Too few beats from the model: the DSP analyzer's answer instead.
        let fallback = try #require(TrackAnalyzer.analyze(samples: samples, grid: BeatGrid(beats: [1, 2, 3], downbeats: [])))
        #expect(fallback.engine == .dsp && fallback.downbeats.isEmpty)
    }

    // MARK: - With the model

    /// 120 BPM: a kick on every beat, a hat on every off-beat, 4/4.
    private func drums(bpm: Double, seconds: Double) -> [Float] {
        let rate = TempoAnalyzer.sampleRate
        var x = [Float](repeating: 0, count: Int(seconds * rate))
        var generator = SystemRandomNumberGenerator()
        let period = 60 / bpm
        var k = 0
        while Double(k) * period / 2 < seconds - 0.2 {
            let start = Int(Double(k) * period / 2 * rate)
            for i in 0 ..< Int(0.12 * rate) where start + i < x.count {
                let t = Double(i) / rate
                if k % 2 == 0 {
                    x[start + i] += Float(0.8 * exp(-t * 30) * sin(2 * Double.pi * (110 - 400 * t) * t))
                } else {
                    x[start + i] += Float(0.25 * exp(-t * 90) * Double.random(in: -1 ... 1, using: &generator))
                }
            }
            k += 1
        }
        return x
    }

    @Test("the model finds the tempo and a steady grid in a drum pattern", .enabled(if: BeatThisModel.shared != nil))
    func modelFindsBeats() throws {
        let model = try #require(BeatThisModel.shared)
        let grid = try #require(try model.grid(samples: drums(bpm: 120, seconds: 40)))
        let tempo = try #require(grid.tempo)
        #expect(abs(tempo.bpm - 120) < 3, "tempo \(tempo.bpm)")
        #expect(tempo.regularity > 0.9, "regularity \(tempo.regularity)")
        #expect(!grid.downbeats.isEmpty && grid.downbeats.allSatisfy { d in grid.beats.contains(d) })
    }

    /// Compare against the Python run: `MIX_SPIKE_DIR=<audio> MIX_BT_REF=<ref.json> swift test --filter parityWithPython`.
    @Test("parity with the PyTorch model on real tracks",
          .enabled(if: ProcessInfo.processInfo.environment["MIX_BT_REF"] != nil && BeatThisModel.shared != nil))
    func parityWithPython() async throws {
        let env = ProcessInfo.processInfo.environment
        let reference = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: env["MIX_BT_REF"]!))) as? [String: [String: Any]] ?? [:]
        let directory = URL(fileURLWithPath: env["MIX_SPIKE_DIR"]!)
        let model = try #require(BeatThisModel.shared)
        func f1(_ a: [Double], _ b: [Double]) -> Double {
            guard !a.isEmpty, !b.isEmpty else { return 0 }
            let tp = Double(a.filter { x in b.contains { abs($0 - x) <= 0.07 } }.count)
            let p = tp / Double(b.count), r = tp / Double(a.count)
            return p + r == 0 ? 0 : 2 * p * r / (p + r)
        }
        var scores: [Double] = []
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).sorted(by: { $0.path < $1.path }) {
            let name = file.deletingPathExtension().lastPathComponent
            guard let expected = reference[name]?["beats"] as? [Double] else { continue }
            let began = Date()
            let samples = try await TrackAnalyzer.decode(file)
            let grid = try #require(try model.grid(samples: samples))
            let score = f1(expected, grid.beats)
            scores.append(score)
            print(String(format: "PARITY %@ F1 %.3f beats %d/%d %.1fs", name, score, grid.beats.count, expected.count, Date().timeIntervalSince(began)))
        }
        #expect(!scores.isEmpty)
        // Measured at 9 Dec 2026: 25 of 26 at 0.95 or better, worst 0.90 (a 1229-beat track); the gap is
        // the two decoders resampling differently, not the model.
        #expect(scores.sorted()[scores.count / 2] > 0.98, "median \(scores.sorted()[scores.count / 2])")
        #expect(scores.min() ?? 0 > 0.85, "worst \(scores.min() ?? 0)")
    }
}
