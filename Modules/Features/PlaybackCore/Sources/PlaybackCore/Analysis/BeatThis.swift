#if canImport(AVFoundation) // Apple audio stack. Android: Media3 engine in Kotlin; analysis is phase 5 (docs/ANDROID-ARCHITECTURE.md)
//
//  BeatThis.swift
//  PlaybackCore
//
//  Beat This! (Foscarin et al., ISMIR 2024): beats and downbeats from a model, run through Core ML.
//

import CoreML
import Foundation

/// Where the beats and downbeats of a track fall, in seconds.
struct BeatGrid: Equatable, Sendable {
    var beats: [Double]
    var downbeats: [Double]

    /// The tempo the beats keep: the mean gap between beats that are near the usual one (a stretch of
    /// rubato or a pause does not drag it), as beats per minute folded into 55...215. And how steady
    /// they are: the share of gaps within 8 percent of the usual one, which stands in for the
    /// "strength" the autocorrelation analyzer reports.
    var tempo: (bpm: Double, regularity: Double)? {
        guard beats.count >= 4 else { return nil }
        let gaps = zip(beats.dropFirst(), beats).map { $0 - $1 }
        let usual = gaps.sorted()[gaps.count / 2]
        guard usual > 0 else { return nil }
        let near = gaps.filter { abs($0 - usual) < 0.15 * usual }
        var bpm = 60 / (near.reduce(0, +) / Double(near.count))
        while bpm < TempoAnalyzer.minBPM { bpm *= 2 }
        while bpm > TempoAnalyzer.maxBPM { bpm /= 2 }
        let steady = gaps.filter { abs($0 - usual) < 0.08 * usual }.count
        return (bpm, Double(steady) / Double(gaps.count))
    }
}

/// The parts of the pipeline around the network, which are plain arithmetic and are tested alone.
enum BeatThisPostprocessing {
    /// Frames the network takes at once (30 s), and the frames at each end of a chunk it was not
    /// trained to predict, which are dropped: neighbouring chunks overlap by this much.
    static let chunk = 1500
    static let border = 6

    /// Where each chunk starts (frame index; the first is before the music, so it can be padded).
    /// The last is moved back so it ends with the piece rather than being short.
    static func chunkStarts(frames: Int) -> [Int] {
        let step = chunk - 2 * border
        var starts = Array(stride(from: -border, to: frames - border, by: step))
        if frames > step, !starts.isEmpty { starts[starts.count - 1] = frames - (chunk - border) }
        return starts
    }

    /// One chunk of the spectrogram (`frames x bands`), zero-padded to the network's fixed length.
    /// Zero is what the log of silence is, so padding reads as silence.
    static func chunkValues(_ mel: [Float], frames: Int, start: Int, bands: Int) -> [Float] {
        var values = [Float](repeating: 0, count: chunk * bands)
        let from = max(start, 0), to = min(start + chunk, frames)
        guard to > from else { return values }
        let offset = (from - start) * bands
        values.replaceSubrange(offset ..< offset + (to - from) * bands, with: mel[from * bands ..< to * bands])
        return values
    }

    /// Joins per-chunk logits (each `chunk` long) into one per frame. Chunks overlap; the earlier
    /// chunk wins, as in the reference implementation.
    static func aggregate(_ chunks: [[Float]], starts: [Int], frames: Int) -> [Float] {
        var result = [Float](repeating: -1000, count: frames)
        for (logits, start) in zip(chunks, starts).reversed() {
            for j in border ..< chunk - border {
                let frame = start + j
                if frame >= 0, frame < frames { result[frame] = logits[j] }
            }
        }
        return result
    }

    /// Frames that are the highest within 3 frames either side (70 ms) and above zero, with
    /// adjacent ones averaged into one (they are one beat the model is unsure of by a frame).
    static func peaks(_ logits: [Float]) -> [Double] {
        var found: [Int] = []
        for i in logits.indices where logits[i] > 0 {
            let window = max(0, i - 3) ... min(logits.count - 1, i + 3)
            if logits[window].max() == logits[i] { found.append(i) }
        }
        var result: [Double] = []
        guard var mean = found.first.map(Double.init) else { return [] }
        var count = 1.0
        for p in found.dropFirst() {
            let value = Double(p)
            if value - mean <= 1 {
                count += 1
                mean += (value - mean) / count
            } else {
                result.append(mean)
                mean = value
                count = 1
            }
        }
        result.append(mean)
        return result
    }

    /// Beats and downbeats in seconds from the two logit tracks. A downbeat moves to the nearest beat.
    static func grid(beat: [Float], downbeat: [Float]) -> BeatGrid {
        let beats = peaks(beat).map { $0 / LogMelSpectrogram.frameRate }
        var downbeats = peaks(downbeat).map { $0 / LogMelSpectrogram.frameRate }
        if !beats.isEmpty {
            downbeats = downbeats.map { time in beats.min { abs($0 - time) < abs($1 - time) }! }
        }
        return BeatGrid(beats: beats, downbeats: Array(Set(downbeats)).sorted())
    }
}

/// The converted model, in the app bundle (`Tools/BeatThis`). `nil` when it is not there, and callers
/// fall back to the analyzer that needs no model.
final class BeatThisModel: @unchecked Sendable {
    static let shared: BeatThisModel? = BeatThisModel()

    private let model: MLModel
    /// Core ML models are not documented as safe to call from several threads at once.
    private let lock = NSLock()

    private static var configuration: MLModelConfiguration {
        let configuration = MLModelConfiguration()
        #if targetEnvironment(simulator)
        // The simulator's Core ML has no GPU graph backend, so a model on the default units fails to run.
        configuration.computeUnits = .cpuOnly
        #endif
        return configuration
    }

    private init?() {
        guard let url = Bundle.module.url(forResource: "BeatThis", withExtension: "mlmodelc"),
              let model = try? MLModel(contentsOf: url, configuration: Self.configuration)
        else { return nil }
        self.model = model
    }

    /// Runs the whole piece through the network in chunks. Heavy: seconds for a song.
    func grid(samples: [Float]) throws -> BeatGrid? {
        let bands = LogMelSpectrogram.bands
        let (frames, mel) = LogMelSpectrogram.compute(samples)
        guard frames > 0 else { return nil }
        let starts = BeatThisPostprocessing.chunkStarts(frames: frames)
        var beats: [[Float]] = [], downbeats: [[Float]] = []
        for start in starts {
            let values = BeatThisPostprocessing.chunkValues(mel, frames: frames, start: start, bands: bands)
            let (beat, downbeat) = try predict(values)
            beats.append(beat)
            downbeats.append(downbeat)
        }
        return BeatThisPostprocessing.grid(
            beat: BeatThisPostprocessing.aggregate(beats, starts: starts, frames: frames),
            downbeat: BeatThisPostprocessing.aggregate(downbeats, starts: starts, frames: frames)
        )
    }

    private func predict(_ values: [Float]) throws -> (beat: [Float], downbeat: [Float]) {
        let chunk = BeatThisPostprocessing.chunk
        let input = try MLMultiArray(shape: [1, NSNumber(value: chunk), NSNumber(value: LogMelSpectrogram.bands)], dataType: .float32)
        values.withUnsafeBufferPointer {
            input.dataPointer.copyMemory(from: $0.baseAddress!, byteCount: values.count * MemoryLayout<Float>.size)
        }
        let output = try lock.withLock {
            try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["spect": MLFeatureValue(multiArray: input)]))
        }
        func read(_ name: String) throws -> [Float] {
            guard let array = output.featureValue(for: name)?.multiArrayValue, array.count >= chunk else {
                throw CocoaError(.coderValueNotFound)
            }
            return (0 ..< chunk).map { array[$0].floatValue }
        }
        return (try read("beat"), try read("downbeat"))
    }
}
#endif
