//
//  EqualizerTests.swift
//  PlaybackCoreTests
//

import Accelerate
import Foundation
@testable import PlaybackCore
import Testing

@Suite("Equalizer")
struct EqualizerTests {
    /// |H(e^jw)| in dB for vDSP-ordered coefficients.
    private func responseDB(_ c: [Double], at frequency: Double, sampleRate: Double) -> Double {
        let w = 2 * Double.pi * frequency / sampleRate
        func poly(_ k0: Double, _ k1: Double, _ k2: Double) -> (Double, Double) {
            (k0 + k1 * cos(w) + k2 * cos(2 * w), -(k1 * sin(w) + k2 * sin(2 * w)))
        }
        let num = poly(c[0], c[1], c[2]), den = poly(1, c[3], c[4])
        let magnitude = sqrt(num.0 * num.0 + num.1 * num.1) / sqrt(den.0 * den.0 + den.1 * den.1)
        return 20 * log10(magnitude)
    }

    @Test("each band's filter reaches its gain at its centre and leaves far frequencies alone")
    func peakingResponse() {
        for gain: Float in [-12, -3, 6, 12] {
            for frequency in Equalizer.frequencies {
                let c = Equalizer.peaking(gain: gain, frequency: frequency, sampleRate: 48000)
                #expect(abs(responseDB(c, at: frequency, sampleRate: 48000) - Double(gain)) < 0.01)
            }
        }
        let bass = Equalizer.peaking(gain: 12, frequency: 64, sampleRate: 44100)
        #expect(abs(responseDB(bass, at: 8000, sampleRate: 44100)) < 0.1)
    }

    @Test("a flat setting is a no-op")
    func flatIsNoOp() {
        var samples = [Float](repeating: 0.5, count: 64)
        var delay = [Float](repeating: 0, count: 22)
        let flat = Equalizer.Filter(gains: Array(repeating: 0, count: 10), sampleRate: 48000)
        #expect(flat.setup == nil)
        flat.apply(&samples, count: 64, delay: &delay)
        #expect(samples.allSatisfy { $0 == 0.5 })
    }

    @Test("a bass boost leaves the rest of the signal at its original level")
    func boostDoesNotTurnTheRestDown() {
        // A 2 kHz tone, far from the boosted 32 Hz band, once the filter has settled.
        let sampleRate = 48000.0
        var tone = (0 ..< 9600).map { Float(0.4 * sin(2 * Double.pi * 2000 * Double($0) / sampleRate)) }
        let original = Array(tone[4800...])
        var delay = [Float](repeating: 0, count: 22)
        Equalizer.Filter(gains: [12, 0, 0, 0, 0, 0, 0, 0, 0, 0], sampleRate: sampleRate)
            .apply(&tone, count: vDSP_Length(tone.count), delay: &delay)
        func rms(_ x: ArraySlice<Float>) -> Float { sqrt(x.reduce(0) { $0 + $1 * $1 } / Float(x.count)) }
        let ratio = rms(tone[4800...]) / rms(original[...])
        #expect(abs(20 * log10(ratio)) < 0.1)
    }

    @Test("the limiter leaves quiet samples alone and never goes past full scale")
    func limiter() {
        var samples: [Float] = [0, 0.3, -0.79, 0.8, 0.95, -1.5, 4]
        let quiet = Array(samples[0 ... 3])
        Equalizer.Filter.limit(&samples, count: vDSP_Length(samples.count))
        #expect(Array(samples[0 ... 3]) == quiet)
        #expect(samples.allSatisfy { abs($0) <= 1 })
        // Louder in, louder out: the bend never reverses.
        #expect(samples[4] > 0.8 && samples[6] >= samples[4])
        #expect(samples[5] < -0.8)
    }
}
