//
//  TransitionSpec.swift
//  PlaybackCore
//
//  What a handover between two tracks is, as plain data the engine executes.
//

import Foundation

/// How one track hands over to the next.
///
/// The engine runs whatever it is given and knows nothing about why. A plain fade is just an
/// overlap; AutoMix adds where on the outgoing track to open, where in the incoming track to start,
/// how fast to play it so the beats line up, and how loud (`TransitionPlanner`). Saved Mixing
/// recipes will fill the same fields (`docs/plans/mixing.md`).
public struct TransitionSpec: Equatable, Sendable {
    public enum Style: String, Equatable, Sendable, Codable {
        /// No overlap: the next track starts as this one ends.
        case gapless
        /// The two tracks fade across each other, the incoming from its start.
        case equalPower
        /// The incoming track opens on a beat of the outgoing one, at a matched tempo.
        case beatBlend
        /// Tempos too far apart to match: the outgoing track is filtered away as the incoming one opens up.
        case filterSweep
    }

    public var style: Style
    /// Seconds the two tracks overlap. Zero is gapless.
    public var overlap: Double
    /// Seconds into the outgoing track where the incoming one opens. `nil`: `overlap` before its end.
    public var startTime: Double?
    /// Seconds into the incoming track where it opens.
    public var incomingCue: Double
    /// Playback rate of the incoming track at the start; it eases back to 1 once the overlap is over.
    public var incomingRate: Float
    /// Volume of the incoming track, 1 or less, so it does not open louder than the one leaving.
    public var incomingGain: Float
    /// Filters that move during the overlap, run in the tap (`FilterAutomation`).
    public var filter: FilterStyle
    /// The shape of the two tracks' volume across the overlap (the Mixing editor's Volume lane).
    public var volume: VolumeShape
    /// An effect on both tracks across the overlap (the editor's Effect lane), on top of `filter`.
    public var effect: EffectStyle
    /// Hand-drawn curves; when set they replace the lane's shape (`volume`, the bass swap, `effect`).
    public var volumeCurve: LaneCurve?
    public var eqCurve: LaneCurve?
    public var effectCurve: LaneCurve?

    /// Whether the tap has anything to run.
    public var usesFilters: Bool { filter != .none || effect != .none || eqCurve != nil || effectCurve != nil }

    public init(
        style: Style? = nil,
        overlap: Double,
        startTime: Double? = nil,
        incomingCue: Double = 0,
        incomingRate: Float = 1,
        incomingGain: Float = 1,
        filter: FilterStyle = .none,
        volume: VolumeShape = .fade,
        effect: EffectStyle = .none,
        volumeCurve: LaneCurve? = nil,
        eqCurve: LaneCurve? = nil,
        effectCurve: LaneCurve? = nil
    ) {
        self.overlap = max(overlap, 0)
        self.style = style ?? (self.overlap > 0 ? .equalPower : .gapless)
        self.startTime = startTime
        self.incomingCue = max(incomingCue, 0)
        self.incomingRate = incomingRate
        self.incomingGain = incomingGain
        self.filter = filter
        self.volume = volume
        self.effect = effect
        self.volumeCurve = volumeCurve
        self.eqCurve = eqCurve
        self.effectCurve = effectCurve
    }

    public static let gapless = TransitionSpec(overlap: 0)
}

/// A lane's two curves drawn by hand: each track's level (0...1) at `nodes` evenly spaced points
/// across the overlap, joined by straight lines. The first outgoing and the last incoming node are
/// 1 (nothing changes before the overlap or is left cut after it), which the editor enforces and
/// `isValid` checks.
public struct LaneCurve: Equatable, Sendable, Codable {
    public static let nodes = 9
    public var outgoing: [Float]
    public var incoming: [Float]

    public init(outgoing: [Float], incoming: [Float]) {
        self.outgoing = outgoing
        self.incoming = incoming
    }

    public var isValid: Bool { outgoing.count == Self.nodes && incoming.count == Self.nodes }

    /// `values` at `t`, 0...1 across the overlap.
    public func level(_ values: [Float], at t: Double) -> Float {
        guard values.count == Self.nodes else { return 1 }
        let position = min(max(t, 0), 1) * Double(Self.nodes - 1)
        let low = min(Int(position), Self.nodes - 2)
        let fraction = Float(position - Double(low))
        return values[low] + (values[low + 1] - values[low]) * fraction
    }
}

/// How the two tracks' volume moves across an overlap.
public enum VolumeShape: String, Equatable, Sendable, Codable, CaseIterable {
    /// The outgoing track fades out as the incoming one fades in, at equal power.
    case fade
    /// Both tracks stay at full volume; the outgoing one is cut off at the very end of the overlap.
    case hold
}

/// An effect applied to both tracks across an overlap.
public enum EffectStyle: String, Equatable, Sendable, Codable, CaseIterable {
    case none
    /// A low-pass that closes on the outgoing track while it opens on the incoming one.
    case lowPass
}

/// A straight-line change of an item's volume over a stretch of its own timeline.
///
/// An audio mix can only ramp linearly and in the item's time, which is exactly what makes it
/// right for a fade: it runs with the audio, not with whatever the main thread is doing.
struct VolumeRamp: Equatable, Sendable {
    var from: Float
    var to: Float
    /// Seconds into the item.
    var start: Double
    var duration: Double

    /// Both tracks at full volume across the overlap: the incoming track starts at its level and
    /// the outgoing one is taken down over `tail` seconds as the overlap ends, so it does not click off.
    static func hold(
        over duration: Double,
        outgoingStart: Double,
        outgoingGain: Float = 1,
        tail: Double = 0.4
    ) -> (outgoing: [VolumeRamp], incoming: [VolumeRamp]) {
        guard duration > 0 else { return ([], []) }
        let length = min(tail, duration)
        return ([VolumeRamp(from: outgoingGain, to: 0, start: outgoingStart + duration - length, duration: length)], [])
    }

    /// A hand-drawn volume curve as one ramp per segment, in the same terms as `fade`.
    static func curve(
        _ curve: LaneCurve,
        over duration: Double,
        outgoingStart: Double,
        incomingStart: Double = 0,
        outgoingGain: Float = 1,
        incomingGain: Float = 1,
        incomingSpeed: Double = 1
    ) -> (outgoing: [VolumeRamp], incoming: [VolumeRamp]) {
        guard duration > 0, curve.isValid else { return ([], []) }
        let step = duration / Double(LaneCurve.nodes - 1)
        var outgoing: [VolumeRamp] = [], incoming: [VolumeRamp] = []
        for k in 0 ..< LaneCurve.nodes - 1 {
            outgoing.append(VolumeRamp(from: curve.outgoing[k] * outgoingGain, to: curve.outgoing[k + 1] * outgoingGain, start: outgoingStart + Double(k) * step, duration: step))
            incoming.append(VolumeRamp(from: curve.incoming[k] * incomingGain, to: curve.incoming[k + 1] * incomingGain, start: incomingStart + Double(k) * step * incomingSpeed, duration: step * incomingSpeed))
        }
        return (outgoing, incoming)
    }

    /// The fade as short ramps, `start` seconds into each item: the outgoing item from full to
    /// silent, the incoming item from silent to full.
    ///
    /// Equal power (`Crossfade.gains`) is a curve, so it is cut into `segments` straight pieces; with
    /// 24 the largest error is under 0.1 percent of full volume.
    ///
    /// `outgoingGain` and `incomingGain` scale each track's whole fade (loudness matching), and
    /// `incomingSpeed` is the incoming track's playback rate: its timeline passes that much faster
    /// than the clock, so the same fade takes that much more of its own seconds.
    static func fade(
        over duration: Double,
        outgoingStart: Double,
        incomingStart: Double = 0,
        outgoingGain: Float = 1,
        incomingGain: Float = 1,
        incomingSpeed: Double = 1,
        segments: Int = 24
    ) -> (outgoing: [VolumeRamp], incoming: [VolumeRamp]) {
        guard duration > 0, segments > 0 else { return ([], []) }
        let step = duration / Double(segments)
        let incomingStep = step * incomingSpeed
        var outgoing: [VolumeRamp] = [], incoming: [VolumeRamp] = []
        for i in 0 ..< segments {
            let a = Crossfade.gains(at: Double(i) / Double(segments))
            let b = Crossfade.gains(at: Double(i + 1) / Double(segments))
            outgoing.append(VolumeRamp(from: a.outgoing * outgoingGain, to: b.outgoing * outgoingGain, start: outgoingStart + Double(i) * step, duration: step))
            incoming.append(VolumeRamp(from: a.incoming * incomingGain, to: b.incoming * incomingGain, start: incomingStart + Double(i) * incomingStep, duration: incomingStep))
        }
        return (outgoing, incoming)
    }
}
