#if canImport(AVFoundation) // Apple audio stack. Android: Media3 engine in Kotlin; analysis is phase 5 (docs/ANDROID-ARCHITECTURE.md)
//
//  LogMelSpectrogram.swift
//  PlaybackCore
//
//  The picture of the audio the beat model reads, made the way the model was trained on it.
//

import Accelerate
import Foundation

/// Beat This! takes a log-mel spectrogram: 50 frames a second, 128 bands from 30 Hz to 11 kHz.
///
/// This reproduces the torchaudio pipeline the model was trained with, step by step, because a model
/// is only as right as its input: a Hann-windowed 1024-point FFT every 441 samples at 22.05 kHz
/// (the signal is reflected at both ends so frame 0 is centred on the first sample), the magnitude
/// divided by the square root of the frame length, a Slaney-scale triangular filterbank (not
/// area-normalised), then `log(1 + 1000 x)`. `LogMelSpectrogramTests` checks it against numbers
/// printed by torchaudio.
enum LogMelSpectrogram {
    static let sampleRate = 22050.0
    static let fftSize = 1024
    static let hop = 441
    static let bands = 128
    static let lowFrequency = 30.0
    static let highFrequency = 11000.0
    /// Frames per second.
    static let frameRate = sampleRate / Double(hop)

    /// Magnitude bins the filterbank reads: 0 ..< 512. Bin 512 (Nyquist, 11025 Hz) is above the top band.
    private static let bins = fftSize / 2

    /// Frames in a spectrogram of `count` samples, as torch's centred STFT counts them.
    static func frameCount(samples count: Int) -> Int { 1 + count / hop }

    /// `frames x bands`, row-major. Empty when the audio is shorter than half a frame.
    static func compute(_ samples: [Float]) -> (frames: Int, values: [Float]) {
        let half = fftSize / 2
        guard samples.count > half else { return (0, []) }
        let frames = frameCount(samples: samples.count)

        // Reflect at both ends (the edge sample itself is not repeated).
        var padded = [Float](repeating: 0, count: samples.count + fftSize)
        for i in 0 ..< half { padded[i] = samples[half - i] }
        padded.replaceSubrange(half ..< half + samples.count, with: samples)
        for j in 0 ..< half { padded[half + samples.count + j] = samples[samples.count - 2 - j] }

        let fft = RealFFT(size: fftSize)
        let batch = 256
        var power = [Float](repeating: 0, count: batch * bins)
        var mel = [Float](repeating: 0, count: batch * bands)
        var values = [Float](repeating: 0, count: frames * bands)

        for first in stride(from: 0, to: frames, by: batch) {
            let count = min(batch, frames - first)
            power.withUnsafeMutableBufferPointer { out in
                for f in 0 ..< count {
                    fft.power(of: padded, at: (first + f) * hop, into: out.baseAddress! + f * bins)
                }
            }
            let n = Int32(count * bins)
            // vDSP's real FFT returns twice the transform, so the power is four times too big: the
            // magnitude is sqrt(power) / 2, then divided by sqrt(1024) = 32.
            var scale: Float = 1 / 64
            power.withUnsafeMutableBufferPointer {
                vvsqrtf($0.baseAddress!, $0.baseAddress!, [n])
                vDSP_vsmul($0.baseAddress!, 1, &scale, $0.baseAddress!, 1, vDSP_Length(count * bins))
            }
            vDSP_mmul(power, 1, filterbank, 1, &mel, 1, vDSP_Length(count), vDSP_Length(bands), vDSP_Length(bins))
            var thousand: Float = 1000
            var m = Int32(count * bands)
            mel.withUnsafeMutableBufferPointer {
                vDSP_vsmul($0.baseAddress!, 1, &thousand, $0.baseAddress!, 1, vDSP_Length(count * bands))
                vvlog1pf($0.baseAddress!, $0.baseAddress!, &m)
            }
            values.replaceSubrange(first * bands ..< (first + count) * bands, with: mel[0 ..< count * bands])
        }
        return (frames, values)
    }

    /// `bins x bands`, row-major: triangular filters on the Slaney mel scale, as torchaudio's
    /// `melscale_fbanks(norm: nil, mel_scale: "slaney")` builds them.
    static let filterbank: [Float] = {
        let fSp = 200.0 / 3, minLogHz = 1000.0
        let minLogMel = minLogHz / fSp, logStep = log(6.4) / 27
        func mel(_ hz: Double) -> Double { hz >= minLogHz ? minLogMel + log(hz / minLogHz) / logStep : hz / fSp }
        func hz(_ mel: Double) -> Double { mel >= minLogMel ? minLogHz * exp(logStep * (mel - minLogMel)) : fSp * mel }

        let low = mel(lowFrequency), high = mel(highFrequency)
        let points = (0 ..< bands + 2).map { hz(low + (high - low) * Double($0) / Double(bands + 1)) }
        var fb = [Float](repeating: 0, count: bins * bands)
        for bin in 0 ..< bins {
            let f = Double(bin) * sampleRate / Double(fftSize)
            for band in 0 ..< bands {
                let lower = points[band], centre = points[band + 1], upper = points[band + 2]
                let weight = min((f - lower) / (centre - lower), (upper - f) / (upper - centre))
                fb[bin * bands + band] = Float(max(0, weight))
            }
        }
        return fb
    }()
}
#endif
