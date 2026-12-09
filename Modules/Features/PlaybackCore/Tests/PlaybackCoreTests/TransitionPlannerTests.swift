//
//  TransitionPlannerTests.swift
//  PlaybackCoreTests
//

import Foundation
import Models
@testable import PlaybackCore
import Testing

@Suite("Transition planner")
struct TransitionPlannerTests {
    private func ref(_ title: String, album: String? = nil) -> PlayableRef {
        PlayableRef(songID: nil, sourceID: "s", sourceTrackID: title, title: title, artist: "A", album: album)
    }

    /// A track with a perfectly steady grid of `bpm` from `first` seconds in.
    private func track(_ title: String, bpm: Double, duration: Double = 200, first: Double = 0.4, strength: Double = 0.6,
                       loudness: Double? = -14, album: String? = nil, analysed: Bool = true) -> TransitionPlanner.Track
    {
        let beats = Array(stride(from: first, to: duration + 2, by: 60 / bpm))
        let analysis = TrackAnalysis(duration: duration, bpm: bpm, tempoStrength: strength, beats: beats, key: nil,
                                     introEnd: nil, outroStart: nil, loudness: loudness)
        return .init(ref: ref(title, album: album), duration: duration, analysis: analysed ? analysis : nil)
    }

    @Test("an album's tracks run gapless, and so do skits")
    func tierOne() {
        let a = track("a", bpm: 120, album: "LP"), b = track("b", bpm: 120, album: "LP")
        #expect(TransitionPlanner.plan(from: a, to: b, requestedOverlap: 8) == .gapless)
        #expect(TransitionPlanner.plan(from: track("x", bpm: 120), to: track("skit", bpm: 120, duration: 30), requestedOverlap: 8) == .gapless)
        #expect(TransitionPlanner.plan(from: track("x", bpm: 120), to: track("y", bpm: 120), requestedOverlap: 0) == .gapless)
    }

    @Test("without a trusted grid on both sides it is the plain fade")
    func tierTwo() {
        let plain = TransitionSpec(style: .equalPower, overlap: 8)
        #expect(TransitionPlanner.plan(from: track("a", bpm: 120), to: track("b", bpm: 120, analysed: false), requestedOverlap: 8) == plain)
        #expect(TransitionPlanner.plan(from: track("a", bpm: 120, analysed: false), to: track("b", bpm: 120), requestedOverlap: 8) == plain)
        #expect(TransitionPlanner.plan(from: track("a", bpm: 120), to: track("b", bpm: 120, strength: 0.1), requestedOverlap: 8) == plain)
    }

    @Test("matching tempos blend on a beat")
    func blend() throws {
        let out = track("a", bpm: 120), into = track("b", bpm: 120)
        let spec = TransitionPlanner.plan(from: out, to: into, requestedOverlap: 8)
        #expect(spec.style == .beatBlend)
        #expect(spec.incomingRate == 1)
        #expect(spec.incomingCue == into.analysis?.beats.first)
        let start = try #require(spec.startTime)
        #expect(out.analysis!.beats.contains { abs($0 - start) < 1e-9 })
        // 8 s at 120 BPM is 16 beats; the overlap ends at the end of the track, within a beat.
        #expect(abs(spec.overlap - 8) < 1e-9)
        #expect(out.duration - (start + spec.overlap) >= 0 && out.duration - (start + spec.overlap) < 0.5)
    }

    @Test("the incoming track is stretched so its beats land on the outgoing ones")
    func tempoMatch() throws {
        let out = track("a", bpm: 120), into = track("b", bpm: 124)
        let spec = TransitionPlanner.plan(from: out, to: into, requestedOverlap: 8)
        #expect(spec.style == .beatBlend)
        let rate = Double(spec.incomingRate)
        #expect(abs(rate - 120.0 / 124.0) < 1e-6)

        // Beat k of the incoming track, started at `cue` when the outgoing track is at `start` and
        // played at `rate`, sounds at start + (beat - cue) / rate. It must sit on an outgoing beat.
        let start = try #require(spec.startTime)
        var worst = 0.0
        for beat in into.analysis!.beats.prefix(while: { ($0 - spec.incomingCue) / rate < spec.overlap }) {
            let heard = start + (beat - spec.incomingCue) / rate
            let nearest = out.analysis!.beats.map { abs($0 - heard) }.min()!
            worst = max(worst, nearest)
        }
        print("tempo match: worst beat offset \(Int(worst * 1000)) ms")
        #expect(worst < 0.01)
    }

    @Test("half and double time are folded before comparing")
    func folding() {
        #expect(TransitionPlanner.rate(outgoingBPM: 128, incomingBPM: 64, limit: 0.06) == 1)
        #expect(TransitionPlanner.rate(outgoingBPM: 70, incomingBPM: 140, limit: 0.06) == 0.5 || TransitionPlanner.rate(outgoingBPM: 70, incomingBPM: 140, limit: 0.06) == 1)
        let near = TransitionPlanner.rate(outgoingBPM: 128, incomingBPM: 66, limit: 0.06)
        #expect(near != nil && abs(near! - 128 / 132) < 1e-9)
        #expect(TransitionPlanner.rate(outgoingBPM: 120, incomingBPM: 140, limit: 0.06) == nil)
    }

    @Test("tempos too far apart, both measured, sweep a filter instead of stretching")
    func tooFar() {
        let spec = TransitionPlanner.plan(from: track("a", bpm: 120), to: track("b", bpm: 140), requestedOverlap: 8)
        #expect(spec.style == .filterSweep)
        #expect(spec.filter == .sweep)
        #expect(spec.overlap == 8 && spec.incomingRate == 1 && spec.startTime == nil && spec.incomingCue == 0)
        // An unmeasured side still gets the plain fade, not a filter.
        let unsure = TransitionPlanner.plan(from: track("a", bpm: 120), to: track("b", bpm: 140, analysed: false), requestedOverlap: 8)
        #expect(unsure == TransitionSpec(style: .equalPower, overlap: 8))
    }

    @Test("a beat blend swaps the bass, and a plain fade filters nothing")
    func filterStyles() {
        #expect(TransitionPlanner.plan(from: track("a", bpm: 120), to: track("b", bpm: 120), requestedOverlap: 8).filter == .bassSwap)
        #expect(TransitionSpec(style: .equalPower, overlap: 8).filter == .none)
    }

    @Test("a louder incoming track is turned down, at most 6 dB, and a quieter one is left alone")
    func loudness() {
        #expect(TransitionPlanner.gain(outgoing: -14, incoming: -14) == 1)
        #expect(TransitionPlanner.gain(outgoing: -14, incoming: -20) == 1)
        #expect(abs(TransitionPlanner.gain(outgoing: -14, incoming: -11) - Float(pow(10, -3.0 / 20))) < 1e-5)
        #expect(abs(TransitionPlanner.gain(outgoing: -14, incoming: -4) - Float(pow(10, -6.0 / 20))) < 1e-5)
        #expect(TransitionPlanner.gain(outgoing: nil, incoming: -4) == 1)
    }

    @Test("the analyzer's loudness tells a loud track from a quiet one by their level difference")
    func measuredLoudness() throws {
        func tone(_ amplitude: Float) -> [Float] {
            (0 ..< Int(10 * TempoAnalyzer.sampleRate)).map { amplitude * Float(sin(2 * Double.pi * 440 * Double($0) / TempoAnalyzer.sampleRate)) }
        }
        let loud = try #require(TrackAnalyzer.loudness(of: tone(0.4))), quiet = try #require(TrackAnalyzer.loudness(of: tone(0.1)))
        #expect(abs((loud - quiet) - 12.04) < 0.1)
        // Silence around the music does not drag it down.
        let padded = [Float](repeating: 0, count: Int(5 * TempoAnalyzer.sampleRate)) + tone(0.4)
        #expect(abs(try #require(TrackAnalyzer.loudness(of: padded)) - loud) < 0.1)
    }

    @Test("fade ramps scale by loudness gain and follow the incoming rate")
    func scaledFade() {
        let (out, into) = VolumeRamp.fade(over: 6, outgoingStart: 100, incomingStart: 1, outgoingGain: 1, incomingGain: 0.5, incomingSpeed: 1.04)
        #expect(abs(into.last!.to - 0.5) < 1e-6)
        #expect(abs((into.last!.start + into.last!.duration) - (1 + 6 * 1.04)) < 1e-9)
        #expect(abs((out.last!.start + out.last!.duration) - 106) < 1e-9)
    }
}
