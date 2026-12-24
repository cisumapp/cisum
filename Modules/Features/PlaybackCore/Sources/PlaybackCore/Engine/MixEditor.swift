//
//  MixEditor.swift
//  PlaybackCore
//
//  The state behind the Mixing editor for one transition: where each track is cued, how long they
//  overlap, and the three lanes (volume, EQ, effect) that shape the hand-over. Pure data and rules,
//  so the view stays a drawing of it and the rules can be tested.
//

import Foundation

public enum MixPreset: String, CaseIterable, Identifiable, Sendable {
    /// What AutoMix planned for the pair; saving it hands the pair back to AutoMix.
    case auto
    /// Lanes changed by hand.
    case custom
    /// A plain equal-power fade.
    case fade
    /// Both tracks at full volume, the bass swapped in the middle, a low-pass closing on the outgoing track.
    case blend

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auto: String(localized: "Auto")
        case .custom: String(localized: "Custom")
        case .fade: String(localized: "Fade")
        case .blend: String(localized: "Blend")
        }
    }
}

public enum EQLane: String, CaseIterable, Sendable {
    case off
    case bassSwap

    public var title: String { self == .off ? String(localized: "Off") : String(localized: "Center bass swap") }
}

public extension VolumeShape {
    var title: String { self == .fade ? String(localized: "Fade") : String(localized: "Overlap") }
}

public extension EffectStyle {
    var title: String { self == .none ? String(localized: "Off") : String(localized: "Low pass filter") }
}

public struct MixEditor: Equatable, Sendable {
    public static let defaultOverlap = 8.0
    public static let overlapRange = 1.0 ... 40.0
    public static let barChoices = [1, 2, 4, 8, 16]

    public let fromKey: String
    public let toKey: String
    public private(set) var outgoing: TrackAnalysis?
    public private(set) var incoming: TrackAnalysis?
    public private(set) var outgoingDuration: Double
    public private(set) var incomingDuration: Double
    /// What AutoMix would plan for the pair, for the Auto preset.
    public let auto: TransitionSpec?

    /// Seconds into the outgoing track where the incoming one opens.
    public private(set) var outCue: Double
    /// Seconds into the incoming track where it opens.
    public private(set) var inCue: Double
    public private(set) var overlap: Double
    public private(set) var volume: VolumeShape
    public private(set) var eq: EQLane
    public private(set) var effect: EffectStyle
    /// Play the incoming track at the rate that lines its beats up with the outgoing one's.
    public private(set) var matchTempo: Bool
    public private(set) var preset: MixPreset
    /// Lanes drawn by hand; a lane in here ignores its menu choice until the choice is made again.
    public private(set) var curves: [Lane: LaneCurve] = [:]

    /// Starts from `recipe` if there is one, otherwise from AutoMix's plan, otherwise a plain fade at the end.
    public init(
        recipe: MixRecipe?, auto: TransitionSpec? = nil, fromKey: String, toKey: String,
        outgoing: TrackAnalysis?, incoming: TrackAnalysis?,
        outgoingDuration: Double, incomingDuration: Double
    ) {
        self.fromKey = fromKey
        self.toKey = toKey
        self.outgoing = outgoing
        self.incoming = incoming
        // The analysed length is the one the waveform covers, so it wins over the service's figure.
        self.outgoingDuration = outgoing?.duration ?? outgoingDuration
        self.incomingDuration = incoming?.duration ?? incomingDuration
        self.auto = auto?.overlap ?? 0 > 0 ? auto : nil
        let start = recipe?.spec ?? self.auto
        let length = (start?.overlap ?? 0) > 0 ? start!.overlap : Self.defaultOverlap
        overlap = length
        outCue = start?.startTime ?? max(self.outgoingDuration - length, 0)
        inCue = start?.incomingCue ?? 0
        volume = start?.volume ?? .fade
        // The old sweep (AutoMix's low-pass on one track, high-pass on the other) shows as the low-pass lane.
        eq = start?.filter == .bassSwap ? .bassSwap : .off
        effect = start?.filter == .sweep ? .lowPass : (start?.effect ?? .none)
        matchTempo = start?.style == .beatBlend
        if let c = start?.volumeCurve, c.isValid { curves[.volume] = c }
        if let c = start?.eqCurve, c.isValid { curves[.eq] = c }
        if let c = start?.effectCurve, c.isValid { curves[.effect] = c }
        preset = .custom
        if !availableMatch { matchTempo = false }
        preset = recipe == nil || recipe?.origin == .auto ? (self.auto == nil ? .fade : .auto) : currentPreset
        if recipe == nil, self.auto == nil { applyLanes(.fade) }
        clamp()
    }

    // MARK: - Reading

    /// Both grids trusted, from the same engine, and near enough in tempo to line up.
    var availableMatch: Bool { matchRate != nil }

    var matchRate: Double? {
        guard let outgoing, let incoming, outgoing.engine == incoming.engine,
              outgoing.tempoStrength >= TrackAnalysis.minimumTempoStrength,
              incoming.tempoStrength >= TrackAnalysis.minimumTempoStrength,
              outgoing.beats.count >= TransitionPlanner.minimumBeats,
              incoming.beats.count >= TransitionPlanner.minimumBeats
        else { return nil }
        return TransitionPlanner.rate(outgoingBPM: outgoing.bpm, incomingBPM: incoming.bpm, limit: TransitionPlanner.stretchLimit)
    }

    public var canMatchTempo: Bool { availableMatch }

    /// The incoming track's rate over the overlap.
    public var incomingRate: Double { matchTempo ? (matchRate ?? 1) : 1 }

    /// Overlap lengths in bars of the outgoing track's tempo, for the "8 bars" menu; seconds when there is no tempo.
    public var lengths: [(label: String, seconds: Double)] {
        if let bpm = outgoing?.bpm, bpm > 0, availableTempo {
            return Self.barChoices.map { ($0 == 1 ? String(localized: "1 bar") : String(localized: "\($0) bars"), Double($0) * 4 * 60 / bpm) }
        }
        return [4.0, 8, 12, 16, 24].map { ("\(Int($0)) s", $0) }
    }

    private var availableTempo: Bool { (outgoing?.tempoStrength ?? 0) >= TrackAnalysis.minimumTempoStrength }

    /// The label of the length closest to the current overlap.
    public var lengthLabel: String {
        lengths.min { abs($0.seconds - overlap) < abs($1.seconds - overlap) }.map { abs($0.seconds - overlap) < 0.25 ? $0.label : String(format: "%.1f s", overlap) } ?? ""
    }

    /// Seconds after the overlap opens (negative before it) that a player position is, for the
    /// editor's playhead. The two songs share one timeline: the incoming one's own seconds pass
    /// `incomingRate` times as fast as the clock.
    public func windowTime(position: Double, isOutgoing: Bool) -> Double {
        isOutgoing ? position - outCue : (position - inCue) / incomingRate
    }

    // MARK: - Editing

    public mutating func setOutCue(_ seconds: Double) {
        outCue = Self.snap(seconds, to: outgoing?.beats)
        leaveAuto()
        clamp()
    }

    public mutating func setInCue(_ seconds: Double) {
        inCue = Self.snap(seconds, to: incoming?.beats)
        leaveAuto()
        clamp()
    }

    public mutating func setOverlap(_ seconds: Double) {
        overlap = seconds
        leaveAuto()
        clamp()
    }

    /// A change of cue or length is no longer what AutoMix planned.
    private mutating func leaveAuto() { if preset == .auto { preset = .custom } }

    public mutating func setVolume(_ new: VolumeShape) { volume = new; curves[.volume] = nil; preset = currentPreset }
    public mutating func setEQ(_ new: EQLane) { eq = new; curves[.eq] = nil; preset = currentPreset }
    public mutating func setEffect(_ new: EffectStyle) { effect = new; curves[.effect] = nil; preset = currentPreset }

    /// Draws one point of a lane's curve: `level` 0...1 at `index` of the outgoing or incoming
    /// track. The first outgoing and last incoming point stay at 1. The lane then follows the drawn
    /// curve instead of its menu choice.
    public mutating func setNode(_ lane: Lane, outgoing: Bool, index: Int, level: Double) {
        let last = LaneCurve.nodes - 1
        guard (0 ... last).contains(index), outgoing ? index != 0 : index != last else { return }
        var curve = nodes(lane)
        let value = Float(min(max(level, 0), 1))
        if outgoing { curve.outgoing[index] = value } else { curve.incoming[index] = value }
        curves[lane] = curve
        preset = .custom
    }

    /// The lane's curves as nodes: the drawn ones, or its shape sampled at the same points.
    public func nodes(_ lane: Lane) -> LaneCurve {
        if let drawn = curves[lane] { return drawn }
        let samples = (0 ..< LaneCurve.nodes).map { shapeCurve(lane, at: Double($0) / Double(LaneCurve.nodes - 1)) }
        return LaneCurve(outgoing: samples.map { Float($0.outgoing) }, incoming: samples.map { Float($0.incoming) })
    }

    private var currentPreset: MixPreset {
        guard curves.isEmpty else { return .custom }
        return Self.preset(volume, eq, effect)
    }

    /// The in-overlap curve of each lane for the editor to draw: level 0...1 of the outgoing and
    /// incoming track at `t`, 0...1 across the overlap. A drawing aid, not what the engine runs
    /// (the engine ramps volume in segments and sweeps filters in the tap).
    public func curve(_ lane: Lane, at t: Double) -> (outgoing: Double, incoming: Double) {
        guard let drawn = curves[lane] else { return shapeCurve(lane, at: t) }
        return (Double(drawn.level(drawn.outgoing, at: t)), Double(drawn.level(drawn.incoming, at: t)))
    }

    private func shapeCurve(_ lane: Lane, at t: Double) -> (outgoing: Double, incoming: Double) {
        switch lane {
        case .volume:
            if volume == .hold { return (t > 1 - 0.4 / max(overlap, 0.4) ? max(1 - (t - (1 - 0.4 / max(overlap, 0.4))) / (0.4 / max(overlap, 0.4)), 0) : 1, 1) }
            return (cos(t * .pi / 2), sin(t * .pi / 2))
        case .eq:
            guard eq == .bassSwap else { return (1, 1) }
            let step = { (x: Double) in min(max((x - 0.375) / 0.25, 0), 1) }
            return (1 - step(t), step(t))
        case .effect:
            guard effect == .lowPass else { return (1, 1) }
            return (1 - t, t)
        }
    }

    public enum Lane: String, CaseIterable, Identifiable, Sendable {
        case volume, eq, effect
        public var id: String { rawValue }
        public var title: String { self == .eq ? "EQ" : rawValue.capitalized }
    }

    public mutating func setMatchTempo(_ on: Bool) {
        matchTempo = on && availableMatch
        leaveAuto()
        clamp()
    }

    public mutating func setPreset(_ new: MixPreset) {
        if new != .custom { curves = [:] }
        switch new {
        case .custom: break
        case .fade, .blend:
            applyLanes(new)
        case .auto:
            guard let auto else { return }
            overlap = auto.overlap
            outCue = auto.startTime ?? max(outgoingDuration - auto.overlap, 0)
            inCue = auto.incomingCue
            volume = auto.volume
            eq = auto.filter == .bassSwap ? .bassSwap : .off
            effect = auto.filter == .sweep ? .lowPass : auto.effect
            matchTempo = auto.style == .beatBlend && availableMatch
        }
        preset = new
        clamp()
    }

    /// A new analysis arrived while the editor was open: use its grid and durations, keep the edit.
    public mutating func update(outgoing: TrackAnalysis?, incoming: TrackAnalysis?) {
        self.outgoing = outgoing
        self.incoming = incoming
        outgoingDuration = outgoing?.duration ?? outgoingDuration
        incomingDuration = incoming?.duration ?? incomingDuration
        if !availableMatch { matchTempo = false }
        clamp()
    }

    private mutating func applyLanes(_ preset: MixPreset) {
        switch preset {
        case .blend: (volume, eq, effect) = (.hold, .bassSwap, .lowPass)
        default: (volume, eq, effect) = (.fade, .off, .none)
        }
    }

    private static func preset(_ v: VolumeShape, _ e: EQLane, _ f: EffectStyle) -> MixPreset {
        if (v, e, f) == (.fade, .off, .none) { return .fade }
        if (v, e, f) == (.hold, .bassSwap, .lowPass) { return .blend }
        return .custom
    }

    /// The beat nearest `seconds`, or `seconds` to a tenth when there is no grid.
    static func snap(_ seconds: Double, to beats: [Double]?) -> Double {
        guard let beats, !beats.isEmpty else { return (seconds * 10).rounded() / 10 }
        return beats.min(by: { abs($0 - seconds) < abs($1 - seconds) }) ?? seconds
    }

    /// Keeps every value somewhere the engine can honour: the overlap inside both tracks, and a
    /// tempo match a whole number of beats long.
    private mutating func clamp() {
        var length = min(max(overlap, Self.overlapRange.lowerBound), Self.overlapRange.upperBound)
        if matchTempo, let outgoing, outgoing.bpm > 0 {
            let period = 60 / outgoing.bpm
            length = max((length / period).rounded(), 1) * period
        }
        length = min(length, max(outgoingDuration, Self.overlapRange.lowerBound))
        overlap = length
        outCue = min(max(outCue, 0), max(outgoingDuration - length, 0))
        inCue = min(max(inCue, 0), max(incomingDuration - length * incomingRate, 0))
    }

    // MARK: - Result

    /// `true` when saving should hand the pair back to AutoMix rather than store an edit.
    public var isAuto: Bool { preset == .auto }

    /// What to store: the edit, marked so AutoMix never overwrites it.
    public var recipe: MixRecipe {
        let gain = TransitionPlanner.gain(outgoing: outgoing?.loudness, incoming: incoming?.loudness)
        let spec = TransitionSpec(
            style: matchTempo ? .beatBlend : .equalPower, overlap: overlap, startTime: outCue, incomingCue: inCue,
            incomingRate: Float(incomingRate), incomingGain: gain,
            filter: eq == .bassSwap ? .bassSwap : .none, volume: volume, effect: effect,
            volumeCurve: curves[.volume], eqCurve: curves[.eq], effectCurve: curves[.effect]
        )
        return MixRecipe(from: fromKey, to: toKey, spec: spec, origin: .edited)
    }
}
