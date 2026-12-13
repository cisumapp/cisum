#if canImport(AVFoundation) // Apple audio stack. Android: Media3 engine in Kotlin; analysis is phase 5 (docs/ANDROID-ARCHITECTURE.md)
//
//  TempoAnalyzer.swift
//  PlaybackCore
//
//  Onsets, tempo and a beat grid from decoded audio, with plain DSP.
//

import Accelerate
import Foundation

/// Finds the pulse of a track in three steps: how much new sound arrives at each instant (the onset
/// envelope), how often that repeats (tempo), and where the repeats land (the beat grid).
enum TempoAnalyzer {
    static let sampleRate = 22050.0
    static let frameSize = 1024
    static let hop = 256
    static var frameRate: Double { sampleRate / Double(hop) }

    static let minBPM = 55.0
    static let maxBPM = 215.0
    /// Tempo is only ever ambiguous by whole octaves (70 or 140?); this is the lean towards the middle.
    static let priorBPM = 115.0

    struct Result {
        var bpm: Double
        var strength: Double
        var beats: [Double]
    }

    /// `nil` for audio too short or too quiet to have a pulse.
    static func analyze(_ samples: [Float]) -> Result? {
        guard samples.count > Int(8 * sampleRate) else { return nil }
        let envelope = onsetEnvelope(samples)
        guard let (bpm, strength) = tempo(of: envelope) else { return nil }
        return Result(bpm: bpm, strength: strength, beats: beats(of: envelope, bpm: bpm))
    }

    // MARK: - Onsets

    /// Band edges (as FFT bins) for the onset detector: log-spaced 40 Hz...10 kHz.
    private static func bandEdges(bins: Int) -> [Int] {
        let bandCount = 40
        let low = 40.0, high = min(10_000.0, sampleRate / 2 - 1)
        var edges = [1]
        for i in 1 ... bandCount {
            let frequency = low * pow(high / low, Double(i) / Double(bandCount))
            let bin = Int((frequency * Double(frameSize) / sampleRate).rounded())
            edges.append(min(max(bin, edges.last! + 1), bins))
        }
        return edges
    }

    /// Positive change in each band's level from one frame to the next, summed over bands, then
    /// with the slow trend removed and scaled to unit variance.
    static func onsetEnvelope(_ samples: [Float]) -> [Float] {
        let fft = RealFFT(size: frameSize)
        let bins = frameSize / 2
        let edges = bandEdges(bins: bins)
        let bands = edges.count - 1
        let frames = max(0, (samples.count - frameSize) / hop + 1)

        var level = [Float](repeating: 0, count: frames * bands)
        var power = [Float](repeating: 0, count: bins)
        power.withUnsafeMutableBufferPointer { p in
            for t in 0 ..< frames {
                fft.power(of: samples, at: t * hop, into: p.baseAddress!)
                for b in 0 ..< bands {
                    var sum: Float = 0
                    vDSP_sve(p.baseAddress! + edges[b], 1, &sum, vDSP_Length(edges[b + 1] - edges[b]))
                    level[t * bands + b] = 10 * log10(sum + 1e-6)
                }
            }
        }
        // Quiet bands are noise: nothing counts below 70 dB under the loudest.
        let floor = (level.max() ?? 0) - 70
        for i in level.indices { level[i] = max(level[i], floor) }

        var flux = [Float](repeating: 0, count: frames)
        for t in 1 ..< max(frames, 1) {
            var sum: Float = 0
            for b in 0 ..< bands { sum += max(0, level[t * bands + b] - level[(t - 1) * bands + b]) }
            flux[t] = sum / Float(bands)
        }
        return normalized(flux, trendWindow: Int(frameRate))
    }

    /// Subtracts a moving average of `trendWindow` frames, drops what is left below zero, and scales
    /// to unit standard deviation.
    static func normalized(_ x: [Float], trendWindow: Int) -> [Float] {
        let n = x.count
        guard n > trendWindow, trendWindow > 1 else { return x }
        var cumulative = [Double](repeating: 0, count: n + 1)
        for i in 0 ..< n { cumulative[i + 1] = cumulative[i] + Double(x[i]) }
        var out = [Float](repeating: 0, count: n)
        for i in 0 ..< n {
            let lo = max(0, i - trendWindow / 2), hi = min(n, i + trendWindow / 2 + 1)
            let mean = (cumulative[hi] - cumulative[lo]) / Double(hi - lo)
            out[i] = max(0, x[i] - Float(mean))
        }
        var mean: Float = 0, deviation: Float = 0
        vDSP_normalize(out, 1, nil, 1, &mean, &deviation, vDSP_Length(n))
        guard deviation > 1e-9 else { return [] }
        var scale = 1 / deviation
        vDSP_vsmul(out, 1, &scale, &out, 1, vDSP_Length(n))
        return out
    }

    // MARK: - Tempo

    /// The tempo whose beat period the envelope repeats at, found on a 0.1 BPM grid, and how
    /// strongly (0...1).
    ///
    /// Each candidate is scored by the envelope's autocorrelation at one, two, three and four beats,
    /// averaged, so a true 140 outscores a 70 (which only repeats at every other beat) before the
    /// lean towards `priorBPM` breaks the remaining ties between octaves.
    static func tempo(of envelope: [Float]) -> (bpm: Double, strength: Double)? {
        let n = envelope.count
        let longestPeriod = frameRate * 60 / minBPM
        let maxLag = Int(longestPeriod * 4) + 2
        guard n > maxLag * 2 else { return nil }

        var autocorrelation = [Float](repeating: 0, count: maxLag + 1)
        for lag in 0 ... maxLag {
            var dot: Float = 0
            vDSP_dotpr(envelope, 1, Array(envelope[lag...]), 1, &dot, vDSP_Length(n - lag))
            autocorrelation[lag] = dot / Float(n - lag)
        }
        guard autocorrelation[0] > 0 else { return nil }
        let r = autocorrelation.map { $0 / autocorrelation[0] }

        let candidates = scores(r)
        guard let best = candidates.max(by: { $0.score < $1.score }), best.score > 0 else { return nil }
        return (best.bpm, min(max(best.raw, 0), 1))
    }

    /// Beats at which a tempo must repeat. Powers of two only: a 3-beat lag is also a 2-beat lag of
    /// the 2:3 tempo, which is how a 153 BPM song gets read as 102.
    private static let harmonics = [1, 2, 4]
    private static let harmonicWeight = harmonics.reduce(0.0) { $0 + 1 / Double($1) }

    /// Every candidate tempo with its raw repeat score and its score after the lean towards `priorBPM`.
    static func scores(_ r: [Float]) -> [(bpm: Double, raw: Double, score: Double)] {
        func at(_ lag: Double) -> Double {
            let i = Int(lag)
            guard i + 1 < r.count else { return 0 }
            let f = lag - Double(i)
            return Double(r[i]) * (1 - f) + Double(r[i + 1]) * f
        }
        return stride(from: minBPM, through: maxBPM, by: 0.1).map { bpm in
            let period = frameRate * 60 / bpm
            let raw = harmonics.reduce(0.0) { $0 + at(period * Double($1)) / Double($1) } / harmonicWeight
            let octaves = log2(bpm / priorBPM)
            return (bpm, raw, raw * exp(-0.5 * octaves * octaves))
        }
    }

    // MARK: - Beats

    /// Beat times in seconds: the path through the envelope that collects the most onset while
    /// keeping a steady `bpm` spacing (Ellis, "Beat Tracking by Dynamic Programming", 2007).
    static func beats(of envelope: [Float], bpm: Double, tightness: Double = 100) -> [Double] {
        let n = envelope.count
        let period = frameRate * 60 / bpm
        let lo = max(1, Int(period / 2)), hi = Int(period * 2)
        guard n > hi else { return [] }

        var total = [Double](repeating: 0, count: n)
        var previous = [Int](repeating: -1, count: n)
        let penalty = (lo ... hi).map { -tightness * pow(log(Double($0) / period), 2) }
        for t in 0 ..< n {
            var best = 0.0, from = -1
            for lag in lo ... hi where t - lag >= 0 {
                let value = total[t - lag] + penalty[lag - lo]
                if value > best { best = value; from = t - lag }
            }
            total[t] = Double(envelope[t]) + best
            previous[t] = from
        }

        // Start the trace from the best of the last two periods, not just the last frame.
        var t = (max(0, n - hi) ..< n).max { total[$0] < total[$1] }!
        var frames: [Int] = []
        while t >= 0 {
            frames.append(t)
            t = previous[t]
        }
        // A frame's flux describes the sound inside its window. Measured on click tracks, the flux
        // peaks when the click is a quarter of a window in, so that is where the beat is placed.
        return frames.reversed().map { (Double($0 * hop) + Double(frameSize) * 0.75) / sampleRate }
    }
}
#endif
