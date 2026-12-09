//
//  LogMelSpectrogramTests.swift
//  PlaybackCoreTests
//

import Foundation
@testable import PlaybackCore
import Testing

@Suite("Beat This! frontend")
struct LogMelSpectrogramTests {
    /// Three seconds of 220 Hz + 1760.5 Hz + 5 kHz, as the Python script that produced the numbers below builds it.
    private func signal() -> [Float] {
        let rate = 22050.0
        return (0 ..< Int(3 * rate)).map { n in
            let t = Double(n) / rate
            return Float(0.3 * sin(2 * .pi * 220 * t) + 0.2 * sin(2 * .pi * 1760.5 * t) + 0.1 * sin(2 * .pi * 5000 * t + 0.5))
        }
    }

    /// (frame, band, value) printed by `torchaudio`'s `LogMelSpect` for the same signal, as Beat This! uses it.
    private let reference: [(Int, Int, Float)] = [
        (0, 0, 6.00434),
        (0, 5, 7.32538),
        (0, 20, 3.30818),
        (0, 40, 3.66074),
        (0, 64, 5.21025),
        (0, 90, 2.77174),
        (0, 127, 4.04398),
        (1, 0, 2.80706),
        (1, 5, 6.26746),
        (1, 20, 0.92527),
        (1, 40, 1.02747),
        (1, 64, 2.27898),
        (1, 90, 0.56906),
        (1, 127, 1.28578),
        (75, 0, 0.70371),
        (75, 5, 6.24571),
        (75, 20, 0.13534),
        (75, 40, 0.01876),
        (75, 64, 0.35008),
        (75, 90, 0.00726),
        (75, 127, 0.00028),
        (149, 0, 2.68189),
        (149, 5, 6.26734),
        (149, 20, 1.63144),
        (149, 40, 1.31282),
        (149, 64, 2.18671),
        (149, 90, 1.32996),
        (149, 127, 0.28193),
    ]

    @Test("the spectrogram matches torchaudio's to 0.2 percent")
    func matchesTorchaudio() {
        let (frames, values) = LogMelSpectrogram.compute(signal())
        #expect(frames == 151)
        #expect(values.count == frames * LogMelSpectrogram.bands)
        for (frame, band, expected) in reference {
            let got = values[frame * LogMelSpectrogram.bands + band]
            #expect(abs(got - expected) < 2e-3 * max(1, abs(expected)), "frame \(frame) band \(band): \(got) vs \(expected)")
        }
    }

    @Test("a piece too short to frame has no spectrogram")
    func tooShort() {
        #expect(LogMelSpectrogram.compute([Float](repeating: 0, count: 100)).frames == 0)
    }
}
