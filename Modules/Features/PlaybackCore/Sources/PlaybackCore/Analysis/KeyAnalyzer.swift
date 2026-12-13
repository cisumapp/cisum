#if canImport(AVFoundation) // Apple audio stack. Android: Media3 engine in Kotlin; analysis is phase 5 (docs/ANDROID-ARCHITECTURE.md)
//
//  KeyAnalyzer.swift
//  PlaybackCore
//
//  The musical key of decoded audio, by matching its pitch-class energy to key profiles.
//

import Accelerate
import Foundation

/// Krumhansl-Schmuckler: sum the track's energy into the 12 pitch classes (a chroma vector), then
/// find which of the 24 major and minor key profiles it correlates with best.
enum KeyAnalyzer {
    private static let frameSize = 8192 // 2.7 Hz bins at 22.05 kHz: enough to separate low notes
    private static let major: [Double] = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
    private static let minor: [Double] = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]

    static func key(of samples: [Float], sampleRate: Double = TempoAnalyzer.sampleRate) -> MusicalKey? {
        guard let chroma = chroma(of: samples, sampleRate: sampleRate) else { return nil }
        var scores: [(tonic: Int, isMinor: Bool, correlation: Double)] = []
        for tonic in 0 ..< 12 {
            for isMinor in [false, true] {
                let profile = isMinor ? minor : major
                let rotated = (0 ..< 12).map { profile[($0 - tonic + 12) % 12] }
                scores.append((tonic, isMinor, correlation(chroma, rotated)))
            }
        }
        scores.sort { $0.correlation > $1.correlation }
        let confidence = min(max((scores[0].correlation - scores[1].correlation) * 5, 0), 1)
        return MusicalKey(tonic: scores[0].tonic, isMinor: scores[0].isMinor, confidence: confidence)
    }

    /// Average of each frame's pitch-class shares, so a loud passage does not outvote a quiet one.
    static func chroma(of samples: [Float], sampleRate: Double) -> [Double]? {
        guard samples.count > frameSize else { return nil }
        let fft = RealFFT(size: frameSize)
        let bins = frameSize / 2
        let low = Int(65 * Double(frameSize) / sampleRate), high = min(bins - 1, Int(2000 * Double(frameSize) / sampleRate))
        let pitchClass: [Int] = (0 ... high).map { bin in
            guard bin >= low else { return -1 }
            let midi = 69 + 12 * log2(Double(bin) * sampleRate / Double(frameSize) / 440)
            return (Int(midi.rounded()) % 12 + 12) % 12
        }

        var total = [Double](repeating: 0, count: 12)
        var power = [Float](repeating: 0, count: bins)
        var start = 0
        power.withUnsafeMutableBufferPointer { p in
            while start + frameSize <= samples.count {
                fft.power(of: samples, at: start, into: p.baseAddress!)
                var frame = [Double](repeating: 0, count: 12)
                for bin in low ... high { frame[pitchClass[bin]] += Double(p[bin]).squareRoot() }
                let sum = frame.reduce(0, +)
                if sum > 0 { for i in 0 ..< 12 { total[i] += frame[i] / sum } }
                start += frameSize / 2
            }
        }
        return total.reduce(0, +) > 0 ? total : nil
    }

    private static func correlation(_ a: [Double], _ b: [Double]) -> Double {
        let meanA = a.reduce(0, +) / Double(a.count), meanB = b.reduce(0, +) / Double(b.count)
        var cross = 0.0, varA = 0.0, varB = 0.0
        for i in a.indices {
            cross += (a[i] - meanA) * (b[i] - meanB)
            varA += (a[i] - meanA) * (a[i] - meanA)
            varB += (b[i] - meanB) * (b[i] - meanB)
        }
        return cross / max((varA * varB).squareRoot(), 1e-12)
    }
}
#endif
