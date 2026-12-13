//
//  FilterAutomation.swift
//  PlaybackCore
//
//  Filters whose cutoff moves during a transition: what the tap runs, and the curves it follows.
//

import Foundation
#if canImport(os)
import os
#endif
#if canImport(Android)
import Android // pow/log on Float: Foundation doesn't re-export them on Android
#endif

/// A cutoff that glides from one frequency to another over a stretch of an item's own timeline.
///
/// Gliding in frequency is exponential: an octave takes the same time wherever it is, which is how a
/// filter sweep is heard as steady.
struct FilterSweep: Equatable, Sendable {
    var from: Float
    var to: Float
    /// Seconds into the item.
    var start: Double
    var duration: Double

    /// Before the sweep the cutoff is `from`, after it `to`.
    func cutoff(at time: Double) -> Float {
        guard duration > 0 else { return time < start ? from : to }
        let progress = Float(min(max((time - start) / duration, 0), 1))
        return from * pow(to / from, progress)
    }
}

/// The low-pass and high-pass of one item, as sweeps over its own time.
///
/// A kind with no sweep is bypassed. Several sweeps in a row are held in between: after one ends the
/// cutoff stays where it arrived until the next begins.
struct FilterAutomation: Equatable, Sendable {
    var lowPass: [FilterSweep] = []
    var highPass: [FilterSweep] = []

    /// A low-pass this open (or a high-pass this closed) does nothing audible and is skipped.
    static let openLowPass: Float = 20000
    static let openHighPass: Float = 20
    /// Where a bass cut sits: low enough to leave the voice alone, high enough to remove a kick.
    static let bassCut: Float = 180
    /// Where a sweep ends: closed enough to read as a filter, not a mute.
    static let sweepFloor: Float = 250

    var isEmpty: Bool { lowPass.isEmpty && highPass.isEmpty }

    func lowPassCutoff(at time: Double) -> Float? { Self.cutoff(of: lowPass, at: time) }
    func highPassCutoff(at time: Double) -> Float? { Self.cutoff(of: highPass, at: time) }

    private static func cutoff(of sweeps: [FilterSweep], at time: Double) -> Float? {
        guard let first = sweeps.first else { return nil }
        guard time >= first.start else { return first.from }
        // The last sweep that has begun decides; once it ends the cutoff holds at its `to`.
        let current = sweeps.last { $0.start <= time } ?? first
        return current.cutoff(at: time)
    }

    /// The two items' filters for one transition, `start` seconds into each, the way
    /// `VolumeRamp.fade` gives the two items' volume.
    ///
    /// - `.bassSwap`: only one track has low end at a time. The outgoing track's bass is cut and the
    ///   incoming track's released around the middle of the overlap, over a quarter of it.
    /// - `.sweep`: the outgoing track closes a low-pass across the whole overlap while the incoming
    ///   track opens from a high-pass.
    ///
    /// `incomingSpeed` is the incoming track's playback rate: its timeline passes that much faster.
    static func transition(
        _ style: FilterStyle,
        effect: EffectStyle = .none,
        eqCurve: LaneCurve? = nil,
        effectCurve: LaneCurve? = nil,
        over duration: Double,
        outgoingStart: Double,
        incomingStart: Double = 0,
        incomingSpeed: Double = 1
    ) -> (outgoing: FilterAutomation, incoming: FilterAutomation) {
        guard duration > 0 else { return (FilterAutomation(), FilterAutomation()) }
        var (out, into) = transition(style, over: duration, outgoingStart: outgoingStart, incomingStart: incomingStart, incomingSpeed: incomingSpeed)
        if effect == .lowPass {
            out.lowPass.append(FilterSweep(from: openLowPass, to: sweepFloor, start: outgoingStart, duration: duration))
            into.lowPass.append(FilterSweep(from: sweepFloor, to: openLowPass, start: incomingStart, duration: duration * incomingSpeed))
        }
        // Drawn curves replace the lane's shape: EQ is the high-pass (bass), effect the low-pass.
        let step = duration / Double(LaneCurve.nodes - 1)
        if let curve = eqCurve, curve.isValid {
            out.highPass = sweeps(curve.outgoing, start: outgoingStart, step: step, cutoff: bassCutoff)
            into.highPass = sweeps(curve.incoming, start: incomingStart, step: step * incomingSpeed, cutoff: bassCutoff)
        }
        if let curve = effectCurve, curve.isValid {
            out.lowPass = sweeps(curve.outgoing, start: outgoingStart, step: step, cutoff: lowPassCutoff)
            into.lowPass = sweeps(curve.incoming, start: incomingStart, step: step * incomingSpeed, cutoff: lowPassCutoff)
        }
        return (out, into)
    }

    /// High-pass cutoff for an EQ level: 1 keeps the bass, 0 cuts it at `bassCut`.
    static func bassCutoff(_ level: Float) -> Float {
        level >= 1 ? openHighPass : openHighPass * pow(bassCut / openHighPass, 1 - max(level, 0))
    }

    /// Low-pass cutoff for an effect level: 1 is open, 0 is closed down to `sweepFloor`.
    static func lowPassCutoff(_ level: Float) -> Float {
        level >= 1 ? openLowPass : sweepFloor * pow(openLowPass / sweepFloor, max(level, 0))
    }

    /// One sweep per stretch of a drawn curve that moves. A curve that never moves but sits away from
    /// open still needs a (flat) sweep, or the filter would be bypassed.
    static func sweeps(_ levels: [Float], start: Double, step: Double, cutoff: (Float) -> Float) -> [FilterSweep] {
        let found: [FilterSweep] = (0 ..< levels.count - 1).compactMap { k in
            let from = cutoff(levels[k]), to = cutoff(levels[k + 1])
            return from == to ? nil : FilterSweep(from: from, to: to, start: start + Double(k) * step, duration: step)
        }
        if found.isEmpty, let level = levels.first, cutoff(level) != cutoff(1) {
            return [FilterSweep(from: cutoff(level), to: cutoff(level), start: start, duration: step)]
        }
        return found
    }

    private static func transition(
        _ style: FilterStyle,
        over duration: Double,
        outgoingStart: Double,
        incomingStart: Double,
        incomingSpeed: Double
    ) -> (outgoing: FilterAutomation, incoming: FilterAutomation) {
        switch style {
        case .none:
            return (FilterAutomation(), FilterAutomation())
        case .bassSwap:
            let window = duration / 4
            let begin = duration / 2 - window / 2
            return (
                FilterAutomation(highPass: [FilterSweep(from: openHighPass, to: bassCut, start: outgoingStart + begin, duration: window)]),
                FilterAutomation(highPass: [FilterSweep(from: bassCut, to: openHighPass, start: incomingStart + begin * incomingSpeed, duration: window * incomingSpeed)])
            )
        case .sweep:
            return (
                FilterAutomation(lowPass: [FilterSweep(from: openLowPass, to: sweepFloor, start: outgoingStart, duration: duration)]),
                FilterAutomation(highPass: [FilterSweep(from: sweepFloor, to: openHighPass, start: incomingStart, duration: duration * incomingSpeed)])
            )
        }
    }
}

/// Where a transition's filters come from; the planner chooses and the engine builds the curves.
public enum FilterStyle: String, Equatable, Sendable, Codable {
    case none
    case bassSwap
    case sweep
}

/// The automation a tap follows, handed to it once and changed from the main thread afterwards.
///
/// The tap reads it on the audio thread, so a read never waits: if it is being written at that
/// instant the block runs with no filtering, which is inaudible next to a glitch from blocking.
#if canImport(os) // the AVFoundation tap's handoff; Android's engine is Media3
final class TapAutomation: @unchecked Sendable {
    private let state = OSAllocatedUnfairLock<FilterAutomation?>(initialState: nil)

    func set(_ automation: FilterAutomation?) {
        state.withLock { $0 = automation }
    }

    func current() -> FilterAutomation? {
        state.withLockIfAvailable { $0 } ?? nil
    }
}
#endif

/// Runs the cutoffs of a `FilterAutomation` over audio, block by block, one channel at a time.
///
/// Each kind is a fourth-order Butterworth, two biquads in a row, so a bass cut is steep enough to
/// remove a kick rather than tilt it. The cutoff is read at the middle of each short slice of the
/// block and the coefficients are recomputed, which keeps a sweep smooth without the audio thread
/// allocating. Memory is allocated once, in `init`, off the render thread.
final class FilterBank {
    /// Butterworth fourth order: the Q of each of its two second-order sections.
    private static let sectionQ: [Double] = [0.5412, 1.3066]
    private static let sections = 2
    /// Frames per coefficient update: 1.5 ms at 44.1 kHz.
    static let slice = 64
    /// A filter fades in and out over this long instead of switching: its output is the signal
    /// shifted in phase, and swapping one for the other mid-wave is a step, which is a click.
    private static let blendSeconds = 0.01

    private let sampleRate: Double
    private let channels: Int
    /// (z1, z2) per channel, per kind (0 low-pass, 1 high-pass), per section.
    private let memory: UnsafeMutablePointer<Float>
    /// Per channel and kind: how much of the filtered signal is in the output (0 to 1), and the last cutoff used.
    private let weight: UnsafeMutablePointer<Float>
    private let lastCutoff: UnsafeMutablePointer<Float>
    private let scratch: UnsafeMutablePointer<Float>

    private var memoryPerChannel: Int { 2 * Self.sections * 2 }

    init(sampleRate: Double, channels: Int) {
        self.sampleRate = sampleRate
        self.channels = channels
        let count = channels * 2 * Self.sections * 2
        memory = .allocate(capacity: count)
        memory.initialize(repeating: 0, count: count)
        weight = .allocate(capacity: channels * 2)
        weight.initialize(repeating: 0, count: channels * 2)
        lastCutoff = .allocate(capacity: channels * 2)
        lastCutoff.initialize(repeating: 0, count: channels * 2)
        scratch = .allocate(capacity: Self.slice)
        scratch.initialize(repeating: 0, count: Self.slice)
    }

    deinit {
        memory.deallocate()
        weight.deallocate()
        lastCutoff.deallocate()
        scratch.deallocate()
    }

    /// Filters `frames` samples of one channel in place. `start` is the item time of the first.
    func process(_ samples: UnsafeMutablePointer<Float>, channel: Int, frames: Int, start: Double, automation: FilterAutomation) {
        guard channel < channels else { return }
        var offset = 0
        while offset < frames {
            let count = min(Self.slice, frames - offset)
            let time = start + (Double(offset) + Double(count) / 2) / sampleRate
            let block = samples + offset
            run(kind: 0, cutoff: automation.lowPassCutoff(at: time).flatMap { $0 < 0.95 * FilterAutomation.openLowPass ? $0 : nil },
                samples: block, count: count, channel: channel)
            run(kind: 1, cutoff: automation.highPassCutoff(at: time).flatMap { $0 > 1.25 * FilterAutomation.openHighPass ? $0 : nil },
                samples: block, count: count, channel: channel)
            offset += count
        }
    }

    /// One kind over one slice. `cutoff` is `nil` when that kind is open: it then fades out at the
    /// cutoff it last had, and once gone forgets its history so it starts clean when it returns.
    private func run(kind: Int, cutoff: Float?, samples: UnsafeMutablePointer<Float>, count: Int, channel: Int) {
        let slot = channel * 2 + kind
        let base = memory + channel * memoryPerChannel + kind * Self.sections * 2
        let target: Float = cutoff == nil ? 0 : 1
        if cutoff == nil, weight[slot] == 0 {
            base.update(repeating: 0, count: Self.sections * 2)
            return
        }
        if let cutoff { lastCutoff[slot] = cutoff }

        scratch.update(from: samples, count: count)
        for section in 0 ..< Self.sections {
            let c = Self.coefficients(highPass: kind == 1, cutoff: Double(lastCutoff[slot]), q: Self.sectionQ[section], sampleRate: sampleRate)
            var z1 = base[section * 2], z2 = base[section * 2 + 1]
            for i in 0 ..< count {
                let x = scratch[i]
                let y = c.b0 * x + z1
                z1 = c.b1 * x - c.a1 * y + z2
                z2 = c.b2 * x - c.a2 * y
                scratch[i] = y
            }
            base[section * 2] = z1
            base[section * 2 + 1] = z2
        }

        let step = Float(1 / (Self.blendSeconds * sampleRate))
        var w = weight[slot]
        for i in 0 ..< count {
            w = target > w ? min(w + step, target) : max(w - step, target)
            samples[i] += w * (scratch[i] - samples[i])
        }
        weight[slot] = w
    }

    struct Coefficients {
        var b0, b1, b2, a1, a2: Float
    }

    /// RBJ cookbook low-pass or high-pass, normalised by a0.
    static func coefficients(highPass: Bool, cutoff: Double, q: Double, sampleRate: Double) -> Coefficients {
        let w0 = 2 * Double.pi * min(max(cutoff, 10), 0.45 * sampleRate) / sampleRate
        let cosine = cos(w0), alpha = sin(w0) / (2 * q)
        let a0 = 1 + alpha
        let b0 = (highPass ? (1 + cosine) : (1 - cosine)) / 2
        let b1 = highPass ? -(1 + cosine) : (1 - cosine)
        return Coefficients(
            b0: Float(b0 / a0), b1: Float(b1 / a0), b2: Float(b0 / a0),
            a1: Float(-2 * cosine / a0), a2: Float((1 - alpha) / a0)
        )
    }
}
