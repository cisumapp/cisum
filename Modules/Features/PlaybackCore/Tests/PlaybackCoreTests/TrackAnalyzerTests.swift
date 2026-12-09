//
//  TrackAnalyzerTests.swift
//  PlaybackCoreTests
//

import Foundation
@testable import PlaybackCore
import Testing

@Suite("Track analyzer")
struct TrackAnalyzerTests {
    private let rate = TempoAnalyzer.sampleRate

    /// A click (a short decaying 1.5 kHz burst) on every beat, starting `offset` seconds in. With
    /// `hats`, a quieter click between beats too: that is a pulse at twice the tempo as far as the
    /// onsets go, so the right answer becomes ambiguous by an octave (and see `groove`).
    private func clicks(bpm: Double, offset: Double = 0.3, seconds: Double = 40, hats: Bool = false) -> [Float] {
        var x = [Float](repeating: 0, count: Int(seconds * rate))
        let period = 60 / bpm
        var beat = 0
        while true {
            for (time, gain) in [(offset + Double(beat) * period, Float(0.8)), (offset + (Double(beat) + 0.5) * period, hats ? Float(0.25) : 0)] where gain > 0 {
                let start = Int(time * rate)
                guard start + 400 < x.count else { return x }
                for i in 0 ..< 400 {
                    x[start + i] += gain * exp(-Float(i) / 60) * Float(sin(2 * Double.pi * 1500 * Double(i) / rate))
                }
            }
            beat += 1
        }
    }

    @Test("tempo of click tracks is found to within half a BPM")
    func tempoOfClicks() throws {
        for bpm in [70.0, 90, 100, 120, 128, 140] {
            let result = try #require(TempoAnalyzer.analyze(clicks(bpm: bpm)), "bpm \(bpm)")
            #expect(abs(result.bpm - bpm) < 0.5, "wanted \(bpm), got \(result.bpm)")
        }
    }

    @Test("a very fast track may be read at half speed, never at another ratio")
    func fastTempoOctave() throws {
        // 174 BPM (drum and bass) sits far from the lean towards 115, so half time is a fair answer;
        // the planner treats a tempo and its half or double as the same pulse.
        let result = try #require(TempoAnalyzer.analyze(clicks(bpm: 174)))
        #expect(abs(result.bpm - 174) < 0.5 || abs(result.bpm - 87) < 0.5, "got \(result.bpm)")
    }

    @Test("a steady groove with off-beat hats is read at the beat or its double, not a 3:2 mix-up")
    func groove() throws {
        for bpm in [100.0, 128] {
            let result = try #require(TempoAnalyzer.analyze(clicks(bpm: bpm, hats: true)))
            let ratio = result.bpm / bpm
            #expect(abs(ratio - 1) < 0.01 || abs(ratio - 2) < 0.02, "bpm \(bpm): got \(result.bpm)")
        }
    }

    @Test("beats land on the clicks")
    func beatGrid() throws {
        let bpm = 120.0, offset = 0.3
        let result = try #require(TempoAnalyzer.analyze(clicks(bpm: bpm, offset: offset)))
        let period = 60 / bpm
        // How far each tracked beat is from the nearest true click, in ms (and the mean signed bias).
        let errors = result.beats.map { ($0 - offset) - ((($0 - offset) / period).rounded() * period) }
        let worst = errors.map { abs($0) }.max() ?? 1
        print("beat grid: \(result.beats.count) beats, worst \(Int(worst * 1000)) ms, mean bias \(Int(errors.reduce(0, +) / Double(errors.count) * 1000)) ms")
        #expect(result.beats.count > 60)
        #expect(worst < 0.025)
    }

    @Test("a chord progression's key and Camelot position")
    func key() throws {
        func chord(_ midi: [Int], seconds: Double) -> [Float] {
            (0 ..< Int(seconds * rate)).map { i in
                midi.reduce(Float(0)) { $0 + 0.2 * Float(sin(2 * Double.pi * 440 * pow(2, Double($1 - 69) / 12) * Double(i) / rate)) }
            }
        }
        // A minor: Am, F, C, G, Am, E.
        let aMinor = [[57, 60, 64], [53, 57, 60], [48, 52, 55], [55, 59, 62], [57, 60, 64], [52, 56, 59]]
            .flatMap { chord($0, seconds: 3) }
        let minor = try #require(KeyAnalyzer.key(of: aMinor))
        #expect(minor.isMinor && minor.tonic == 9)
        #expect(minor.camelot == "8A")

        // C major: C, F, G, C, Am, G.
        let cMajor = [[48, 52, 55], [53, 57, 60], [55, 59, 62], [48, 52, 55], [57, 60, 64], [55, 59, 62]]
            .flatMap { chord($0, seconds: 3) }
        let major = try #require(KeyAnalyzer.key(of: cMajor))
        #expect(!major.isMinor && major.tonic == 0)
        #expect(major.camelot == "8B")
    }

    @Test("Camelot numbers walk the circle of fifths")
    func camelot() {
        #expect(MusicalKey(tonic: 7, isMinor: false, confidence: 1).camelot == "9B") // G major
        #expect(MusicalKey(tonic: 11, isMinor: false, confidence: 1).camelot == "1B") // B major
        #expect(MusicalKey(tonic: 5, isMinor: false, confidence: 1).camelot == "7B") // F major
        #expect(MusicalKey(tonic: 4, isMinor: true, confidence: 1).camelot == "9A") // E minor
        #expect(MusicalKey(tonic: 1, isMinor: true, confidence: 1).camelot == "12A") // C# minor
    }

    @Test("silence has no pulse")
    func silence() {
        #expect(TrackAnalyzer.analyze(samples: [Float](repeating: 0, count: Int(30 * rate))) == nil)
    }

    /// Not a test: the spike's report. Point `MIX_SPIKE_DIR` at a folder of audio files and run
    /// `swift test -c release --filter spikeReport` to print BPM, key and cues for each.
    @Test("spike report", .enabled(if: ProcessInfo.processInfo.environment["MIX_SPIKE_DIR"] != nil))
    func spikeReport() async throws {
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MIX_SPIKE_DIR"]!)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        // MIX_SPIKE_BEATS_OUT=<file>: also write each track's beat grid as JSON, to compare with another tracker.
        var grids: [String: [Double]] = [:]
        defer {
            if let out = ProcessInfo.processInfo.environment["MIX_SPIKE_BEATS_OUT"],
               let data = try? JSONEncoder().encode(grids) {
                try? data.write(to: URL(fileURLWithPath: out))
            }
        }
        for file in files {
            let began = Date()
            let samples = try await TrackAnalyzer.decode(file)
            let decoded = Date().timeIntervalSince(began)
            guard let a = TrackAnalyzer.analyze(samples: samples) else {
                print("SPIKE \(file.lastPathComponent): no result (\(samples.count) samples)")
                continue
            }
            let total = Date().timeIntervalSince(began)
            grids[file.deletingPathExtension().lastPathComponent] = a.beats
            func clock(_ s: Double?) -> String { s.map { String(format: "%d:%02d", Int($0) / 60, Int($0) % 60) } ?? "-" }
            print(String(
                format: "SPIKE %@ | %@ | bpm %.1f (strength %.2f) | %@ %@ (conf %.2f) | intro %@ outro %@ | decode %.1fs total %.1fs",
                file.lastPathComponent, clock(a.duration), a.bpm, a.tempoStrength,
                a.key?.camelot ?? "-", a.key?.name ?? "-", a.key?.confidence ?? 0,
                clock(a.introEnd), clock(a.outroStart), decoded, total
            ))
        }
    }
}

@Suite("Waveform peaks")
struct WaveformPeakTests {
    @Test func peaksFollowTheLoudestSampleOfEachSlice() {
        // Four slices of 100 samples: silent, 0.25, 1.0, and a final slice that takes the remainder.
        var samples = [Float](repeating: 0, count: 410)
        samples[150] = -0.25
        samples[250] = 1
        samples[405] = 0.04
        let peaks = TrackAnalyzer.peaks(of: samples, count: 4)
        #expect(peaks == [0, 128, 255, 51])
    }

    @Test func tooShortAudioHasNoPeaks() {
        #expect(TrackAnalyzer.peaks(of: [0.5, 0.5], count: 4).isEmpty)
    }
}
