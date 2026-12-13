#if canImport(AVFoundation) // Apple audio stack. Android: Media3 engine in Kotlin; analysis is phase 5 (docs/ANDROID-ARCHITECTURE.md)
//
//  Equalizer.swift
//  PlaybackCore
//
//  A ten-band equalizer run inside AVPlayer through an audio processing tap.
//

import Accelerate
import AVFoundation
import MediaToolbox
import os
import Utilities

/// Ten peaking filters at the usual octave centres, then a soft limiter that keeps a boost from clipping.
///
/// AVPlayer has no equalizer of its own, but it hands each item's decoded audio to an
/// `MTAudioProcessingTap` before output, which is where this runs. A tap needs the item's audio
/// track, so it works on progressive files (what ranking prefers) and not on HLS manifests.
///
/// One instance, because there is one audio output: settings change here and every tap — both of
/// the engine's decks — reads them on its next render.
public final class Equalizer: @unchecked Sendable {
    public static let shared = Equalizer()

    /// Band centres in Hz.
    public static let frequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    /// The gain each band can take, in dB.
    public static let gainRange: ClosedRange<Float> = -12 ... 12

    private struct State {
        var isEnabled = false
        var gains = [Float](repeating: 0, count: Equalizer.frequencies.count)
        /// One filter per sample rate a tap has been prepared for. Built off the render thread.
        var filters: [Double: Filter] = [:]
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    /// Whether it is on. Items are only tapped while it is: a tap costs startup time (see `attach`).
    public var isEnabled: Bool { state.withLock { $0.isEnabled } }

    /// Called when it is switched on, so items already playing untapped get a tap.
    /// Set once, by the engine, at launch.
    nonisolated(unsafe) public var onEnabled: (@MainActor () -> Void)?

    /// Applies new settings. Every tap picks them up on its next render.
    public func update(isEnabled: Bool, gains: [Float]) {
        let (rates, wasEnabled) = state.withLock { state in
            defer {
                state.isEnabled = isEnabled
                state.gains = gains
            }
            return (Array(state.filters.keys), state.isEnabled)
        }
        let built = rates.map { ($0, Filter(gains: gains, sampleRate: $0)) }
        state.withLock { $0.filters.merge(built) { $1 } }
        if isEnabled, !wasEnabled {
            Task { @MainActor in self.onEnabled?() }
        }
    }

    /// Builds the filter for a sample rate, if no tap has needed one yet. Called from a tap's
    /// prepare, which is allowed to allocate; rendering is not.
    fileprivate func prepare(sampleRate: Double) {
        guard let gains = state.withLock({ $0.filters[sampleRate] == nil ? $0.gains : nil }) else { return }
        let filter = Filter(gains: gains, sampleRate: sampleRate)
        state.withLock { $0.filters[sampleRate] = filter }
    }

    /// The filter to render with, or `nil` to pass audio through. Never waits: if settings are being
    /// written at that instant, this render passes through rather than blocking the audio thread.
    fileprivate func filter(for sampleRate: Double) -> Filter? {
        state.withLockIfAvailable { $0.isEnabled ? $0.filters[sampleRate] : nil } ?? nil
    }

    // MARK: - Attaching

    /// Puts a tap on the item's audio track. Without one (an HLS item), the item plays unequalized.
    ///
    /// Not free: `loadTracks` and the audio mix it sets land while the item is still opening. Measured
    /// in Release on the simulator with the equalizer off but tapped, the tap was ready the same
    /// instant AVFoundation finished pulling the file, about 3 s after the tap.
    @MainActor
    public func attach(to item: AVPlayerItem) async {
        await ItemMix.of(item).enableTap()
    }

    /// The tap that carries the equalizer and, when given an `automation`, a transition's filters.
    static func makeTap(automation: TapAutomation? = nil) -> MTAudioProcessingTap? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            // Not retained here: the tap's own context retains it in `init`, which runs inside the create call.
            clientInfo: automation.map { Unmanaged.passUnretained($0).toOpaque() },
            init: { _, clientInfo, storage in
                let automation = clientInfo.map { Unmanaged<TapAutomation>.fromOpaque($0).takeUnretainedValue() }
                storage.pointee = Unmanaged.passRetained(TapContext(automation: automation)).toOpaque()
            },
            finalize: { tap in
                Unmanaged<TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, format in
                TapContext.of(tap).prepare(format.pointee)
            },
            unprepare: { tap in
                TapContext.of(tap).unprepare()
            },
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                // The block's place in the item's own timeline is what lets a filter sweep follow the music.
                var range = CMTimeRange()
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, &range, framesOut) == noErr else { return }
                TapContext.of(tap).process(buffers, frames: framesOut.pointee, start: range.start)
            }
        )
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        return status == noErr ? tap : nil
    }

    // MARK: - Filters

    /// RBJ cookbook peaking filter, in the order `vDSP_biquad` takes: b0, b1, b2, a1, a2 over a0.
    static func peaking(gain: Float, frequency: Double, sampleRate: Double, q: Double = 1.41) -> [Double] {
        let a = pow(10, Double(gain) / 40)
        let w0 = 2 * Double.pi * frequency / sampleRate
        let alpha = sin(w0) / (2 * q)
        let a0 = 1 + alpha / a
        return [1 + alpha * a, -2 * cos(w0), 1 - alpha * a, -2 * cos(w0), 1 - alpha / a].map { $0 / a0 }
    }

    /// The cascade for one set of gains at one sample rate. Immutable once built, so taps on any
    /// thread can share it.
    final class Filter: @unchecked Sendable {
        let setup: vDSP_biquad_Setup?

        /// Samples below this pass the limiter untouched.
        static let limiterKnee: Float = 0.8

        init(gains: [Float], sampleRate: Double) {
            // Flat bands, and bands at or above Nyquist, are left out of the cascade.
            let coefficients = zip(gains, Equalizer.frequencies)
                .filter { $0.0 != 0 && $0.1 < sampleRate / 2 }
                .flatMap { Equalizer.peaking(gain: $0.0, frequency: $0.1, sampleRate: sampleRate) }
            setup = coefficients.isEmpty ? nil : vDSP_biquad_CreateSetup(coefficients, vDSP_Length(coefficients.count / 5))
        }

        deinit {
            if let setup { vDSP_biquad_DestroySetup(setup) }
        }

        func apply(_ samples: UnsafeMutablePointer<Float>, count: vDSP_Length, delay: UnsafeMutablePointer<Float>) {
            if let setup {
                vDSP_biquad(setup, delay, samples, 1, samples, 1, count)
                Self.limit(samples, count: count)
            }
        }

        /// Keeps a boost from clipping without turning anything else down.
        ///
        /// This replaces a preamp that cut the whole signal by the largest boost: Bass Boost's +6 dB
        /// at 32 Hz made every track 6 dB quieter to guard against peaks that mostly never come. Here
        /// a sample under the knee is untouched, and one above it is bent smoothly towards full
        /// scale (slope 1 at the knee, never above 1.0), so only the peaks a boost actually
        /// creates are affected.
        static func limit(_ samples: UnsafeMutablePointer<Float>, count: vDSP_Length) {
            var peak: Float = 0
            vDSP_maxmgv(samples, 1, &peak, count)
            guard peak > limiterKnee else { return }
            let room = 1 - limiterKnee
            for i in 0 ..< Int(count) {
                let magnitude = abs(samples[i])
                if magnitude > limiterKnee {
                    samples[i] = (samples[i] < 0 ? -1 : 1) * (limiterKnee + room * tanh((magnitude - limiterKnee) / room))
                }
            }
        }
    }
}

/// One tap's own state: its format, each channel's equalizer memory and its filter bank.
private final class TapContext {
    /// Delay elements per channel: `vDSP_biquad` needs 2 × sections + 2.
    static let delayStride = 2 * Equalizer.frequencies.count + 2

    let automation: TapAutomation?
    var sampleRate: Double = 0
    var channels = 0
    var delays: UnsafeMutablePointer<Float>?
    var bank: FilterBank?

    init(automation: TapAutomation?) {
        self.automation = automation
    }

    static func of(_ tap: MTAudioProcessingTap) -> TapContext {
        Unmanaged<TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    }

    func prepare(_ format: AudioStreamBasicDescription) {
        unprepare()
        // AVPlayer hands taps non-interleaved Float32; anything else passes through untouched.
        let flags = format.mFormatFlags
        guard flags & kAudioFormatFlagIsFloat != 0, flags & kAudioFormatFlagIsNonInterleaved != 0,
              format.mBitsPerChannel == 32
        else { return }
        sampleRate = format.mSampleRate
        channels = Int(format.mChannelsPerFrame)
        let count = channels * Self.delayStride
        delays = .allocate(capacity: count)
        delays?.initialize(repeating: 0, count: count)
        bank = automation == nil ? nil : FilterBank(sampleRate: sampleRate, channels: channels)
        Equalizer.shared.prepare(sampleRate: sampleRate)
        PerfLog.info("Equalizer tap ready: \(Int(sampleRate)) Hz, \(channels) channel(s)")
    }

    func unprepare() {
        delays?.deallocate()
        delays = nil
        bank = nil
        channels = 0
    }

    func process(_ buffers: UnsafeMutablePointer<AudioBufferList>, frames: CMItemCount, start: CMTime) {
        guard let delays else { return }
        let list = UnsafeMutableAudioBufferListPointer(buffers)
        // ponytail: a filter released here when settings changed mid-render is freed on the audio
        // thread; rare and brief. Hand releases to a queue if it ever glitches.
        if let filter = Equalizer.shared.filter(for: sampleRate) {
            for (channel, buffer) in list.enumerated() where channel < channels {
                guard let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                filter.apply(samples, count: vDSP_Length(frames), delay: delays + channel * Self.delayStride)
            }
        }
        guard let bank, let automation = automation?.current(), !automation.isEmpty, start.isNumeric else { return }
        for (channel, buffer) in list.enumerated() where channel < channels {
            guard let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            bank.process(samples, channel: channel, frames: Int(frames), start: start.seconds, automation: automation)
        }
    }
}
#endif
