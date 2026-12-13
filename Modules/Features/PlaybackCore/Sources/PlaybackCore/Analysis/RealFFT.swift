#if canImport(AVFoundation) // Apple audio stack. Android: Media3 engine in Kotlin; analysis is phase 5 (docs/ANDROID-ARCHITECTURE.md)
//
//  RealFFT.swift
//  PlaybackCore
//
//  A windowed real FFT that returns power per bin.
//

import Accelerate
import Foundation

/// One FFT size, reused across frames. Not thread safe: make one per analysis.
final class RealFFT {
    let size: Int
    private let log2n: vDSP_Length
    private let setup: FFTSetup
    private let window: [Float]
    private var windowed: [Float]
    private var real: [Float]
    private var imag: [Float]

    /// `size` must be a power of two.
    init(size: Int) {
        self.size = size
        log2n = vDSP_Length(log2(Double(size)).rounded())
        setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
        windowed = [Float](repeating: 0, count: size)
        real = [Float](repeating: 0, count: size / 2)
        imag = [Float](repeating: 0, count: size / 2)
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    /// Power of the Hann-windowed frame that starts at `start` (zero-padded past the end), written
    /// to `out[0 ..< size / 2]`. Bin 0 mixes DC and Nyquist; callers skip it.
    func power(of samples: [Float], at start: Int, into out: UnsafeMutablePointer<Float>) {
        let available = max(0, min(size, samples.count - start))
        samples.withUnsafeBufferPointer { source in
            windowed.withUnsafeMutableBufferPointer { frame in
                if available > 0 {
                    vDSP_vmul(source.baseAddress! + start, 1, window, 1, frame.baseAddress!, 1, vDSP_Length(available))
                }
                if available < size {
                    (frame.baseAddress! + available).update(repeating: 0, count: size - available)
                }
            }
        }
        windowed.withUnsafeBufferPointer { frame in
            real.withUnsafeMutableBufferPointer { re in
                imag.withUnsafeMutableBufferPointer { im in
                    var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                    frame.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: size / 2) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(size / 2))
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
                    vDSP_zvmags(&split, 1, out, 1, vDSP_Length(size / 2))
                }
            }
        }
    }
}
#endif
