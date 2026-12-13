#if canImport(AVFoundation) // Apple audio stack. Android: Media3 engine in Kotlin; analysis is phase 5 (docs/ANDROID-ARCHITECTURE.md)
//
//  TrackAnalyzer.swift
//  PlaybackCore
//
//  Decode a file and analyse it.
//

import AVFoundation
import Accelerate
import Foundation

public enum TrackAnalyzer {
    /// Reads `url` as mono Float at `TempoAnalyzer.sampleRate` and analyses it. Heavy: run off the main actor.
    public static func analyze(url: URL) async throws -> TrackAnalysis? {
        let samples = try await decode(url)
        return analyze(samples: samples, grid: try? BeatThisModel.shared?.grid(samples: samples))
    }

    /// `nil` when the audio is too short or has no pulse. With a model `grid` the beats, tempo and
    /// downbeats are the model's; key, loudness and cues are always found here.
    static func analyze(samples: [Float], grid: BeatGrid? = nil) -> TrackAnalysis? {
        let modelled = grid.flatMap { grid in grid.tempo.map { (grid, $0) } }.flatMap { $0.0.beats.count >= 16 ? $0 : nil }
        let dsp = modelled == nil ? TempoAnalyzer.analyze(samples) : nil
        guard modelled != nil || dsp != nil else { return nil }
        let beats = modelled?.0.beats ?? dsp?.beats ?? []
        let cues = cues(samples: samples, beats: beats)
        return TrackAnalysis(
            duration: Double(samples.count) / TempoAnalyzer.sampleRate,
            bpm: modelled?.1.bpm ?? dsp?.bpm ?? 0,
            tempoStrength: modelled?.1.regularity ?? dsp?.strength ?? 0,
            beats: beats,
            key: KeyAnalyzer.key(of: samples),
            introEnd: cues.introEnd,
            outroStart: cues.outroStart,
            loudness: loudness(of: samples),
            downbeats: modelled?.0.downbeats ?? [],
            engine: modelled == nil ? .dsp : .beatThis,
            peaks: peaks(of: samples, count: TrackAnalysis.peakCount)
        )
    }

    /// `count` slices' loudest samples, square-rooted and scaled to 0...255. The last slice takes
    /// the remainder, so the whole track is covered.
    static func peaks(of samples: [Float], count: Int) -> [UInt8] {
        guard count > 0, samples.count >= count else { return [] }
        let size = samples.count / count
        return (0 ..< count).map { i in
            let start = i * size
            let length = i == count - 1 ? samples.count - start : size
            var peak: Float = 0
            samples.withUnsafeBufferPointer { vDSP_maxmgv($0.baseAddress! + start, 1, &peak, vDSP_Length(length)) }
            return UInt8((min(peak, 1).squareRoot() * 255).rounded())
        }
    }

    // MARK: - Decoding

    /// Peaks of `length` seconds from `start`, for the editor's zoomed waveform: decoded on demand
    /// because the 600 whole-track peaks are far too coarse to place a beat. Empty if unreadable.
    public static func windowPeaks(url: URL, start: Double, length: Double, count: Int) async -> [UInt8] {
        guard length > 0, let samples = try? await decode(url, from: max(start, 0), length: length) else { return [] }
        return peaks(of: samples, count: count)
    }

    static func decode(_ url: URL, from start: Double? = nil, length: Double? = nil) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return [] }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: TempoAnalyzer.sampleRate,
        ])
        if let start, let length {
            reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), duration: CMTime(seconds: length, preferredTimescale: 600))
        }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        var samples: [Float] = []
        while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
            let length = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: &chunk)
            samples += chunk
        }
        return samples
    }

    // MARK: - Loudness

    /// Mean level of the blocks that count: 0.4 s blocks, dropping silence and then anything more
    /// than 10 dB under the average of what is left (the gating idea of ITU BS.1770, without its
    /// frequency weighting).
    static func loudness(of samples: [Float]) -> Double? {
        let block = Int(0.4 * TempoAnalyzer.sampleRate)
        guard samples.count >= block else { return nil }
        let powers: [Double] = stride(from: 0, to: samples.count - block + 1, by: block).map { start in
            var mean: Float = 0
            samples.withUnsafeBufferPointer { vDSP_measqv($0.baseAddress! + start, 1, &mean, vDSP_Length(block)) }
            return Double(mean)
        }
        let audible = powers.filter { $0 > 1e-6 }
        guard !audible.isEmpty else { return nil }
        let average = 10 * log10(audible.reduce(0, +) / Double(audible.count))
        let kept = audible.filter { 10 * log10($0) > average - 10 }
        return 10 * log10(kept.reduce(0, +) / Double(kept.count))
    }

    // MARK: - Cues

    /// Eight-beat phrases quieter than 60 percent of the median phrase are intro or outro.
    /// Candidates only: a planner must still check them against the other track.
    static func cues(samples: [Float], beats: [Double]) -> (introEnd: Double?, outroStart: Double?) {
        let phrase = 8
        guard beats.count > phrase * 4 else { return (nil, nil) }
        var starts: [Double] = [], loudness: [Float] = []
        for i in stride(from: 0, to: beats.count - phrase, by: phrase) {
            let from = Int(beats[i] * TempoAnalyzer.sampleRate)
            let to = min(samples.count, Int(beats[i + phrase] * TempoAnalyzer.sampleRate))
            guard to > from else { continue }
            var rms: Float = 0
            samples.withUnsafeBufferPointer { vDSP_rmsqv($0.baseAddress! + from, 1, &rms, vDSP_Length(to - from)) }
            starts.append(beats[i])
            loudness.append(rms)
        }
        guard loudness.count > 3 else { return (nil, nil) }
        let threshold = loudness.sorted()[loudness.count / 2] * 0.6
        guard let first = loudness.firstIndex(where: { $0 >= threshold }),
              let last = loudness.lastIndex(where: { $0 >= threshold }) else { return (nil, nil) }
        let outro = last + 1 < starts.count ? starts[last + 1] : beats[beats.count - 1]
        return (starts[first], outro)
    }
}
#endif
