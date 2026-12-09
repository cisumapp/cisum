//
//  MixEditor.swift
//  PlaybackCore
//
//  The state behind the Mixing editor for one transition: where each track is cued, how long they
//  overlap, and which preset shapes the hand-over. Pure data and rules, so the view stays a drawing
//  of it and the rules can be tested.
//

import Foundation

public enum MixPreset: String, CaseIterable, Identifiable, Sendable {
    /// Beats lined up at a matched tempo, bass swapped in the middle. Needs two trusted grids.
    case beatMatch
    /// A plain equal-power fade.
    case fade
    /// The outgoing track is filtered away while the incoming one opens up.
    case rise

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .beatMatch: "Beat Match"
        case .fade: "Fade"
        case .rise: "Rise"
        }
    }
}

public struct MixEditor: Equatable, Sendable {
    public static let defaultOverlap = 8.0
    public static let overlapRange = 1.0 ... 30.0

    public let fromKey: String
    public let toKey: String
    public private(set) var outgoing: TrackAnalysis?
    public private(set) var incoming: TrackAnalysis?
    public private(set) var outgoingDuration: Double
    public private(set) var incomingDuration: Double

    /// Seconds into the outgoing track where the incoming one opens.
    public private(set) var outCue: Double
    /// Seconds into the incoming track where it opens.
    public private(set) var inCue: Double
    public private(set) var overlap: Double
    public private(set) var preset: MixPreset

    /// Starts from `recipe` if there is one, otherwise from a plain fade at the end of the outgoing track.
    public init(
        recipe: MixRecipe?, fromKey: String, toKey: String,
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
        let length = recipe.map { $0.overlap > 0 ? $0.overlap : Self.defaultOverlap } ?? Self.defaultOverlap
        overlap = length
        outCue = recipe?.startTime ?? max(self.outgoingDuration - length, 0)
        inCue = recipe?.incomingCue ?? 0
        preset = switch recipe?.style {
        case .beatBlend: .beatMatch
        case .filterSweep: .rise
        default: .fade
        }
        if !availablePresets.contains(preset) { preset = .fade }
        clamp()
    }

    public var availablePresets: [MixPreset] {
        beatMatchRate == nil ? [.fade, .rise] : [.beatMatch, .fade, .rise]
    }

    /// The incoming rate that lines the two grids up, when both are trusted and from the same engine.
    var beatMatchRate: Double? {
        guard let outgoing, let incoming, outgoing.engine == incoming.engine,
              outgoing.tempoStrength >= TrackAnalysis.minimumTempoStrength,
              incoming.tempoStrength >= TrackAnalysis.minimumTempoStrength,
              outgoing.beats.count >= TransitionPlanner.minimumBeats,
              incoming.beats.count >= TransitionPlanner.minimumBeats
        else { return nil }
        return TransitionPlanner.rate(outgoingBPM: outgoing.bpm, incomingBPM: incoming.bpm, limit: TransitionPlanner.stretchLimit)
    }

    // MARK: - Editing

    public mutating func setOutCue(_ seconds: Double) {
        outCue = Self.snap(seconds, to: outgoing?.beats)
        clamp()
    }

    public mutating func setInCue(_ seconds: Double) {
        inCue = Self.snap(seconds, to: incoming?.beats)
        clamp()
    }

    /// A new analysis arrived while the editor was open: use its grid and durations, keep the edit.
    public mutating func update(outgoing: TrackAnalysis?, incoming: TrackAnalysis?) {
        self.outgoing = outgoing
        self.incoming = incoming
        outgoingDuration = outgoing?.duration ?? outgoingDuration
        incomingDuration = incoming?.duration ?? incomingDuration
        if !availablePresets.contains(preset) { preset = .fade }
        clamp()
    }

    public mutating func setOverlap(_ seconds: Double) {
        overlap = seconds
        clamp()
    }

    public mutating func setPreset(_ newValue: MixPreset) {
        guard availablePresets.contains(newValue) else { return }
        preset = newValue
        clamp()
    }

    /// The beat nearest `seconds`, or `seconds` to a tenth when there is no grid.
    static func snap(_ seconds: Double, to beats: [Double]?) -> Double {
        guard let beats, !beats.isEmpty else { return (seconds * 10).rounded() / 10 }
        return beats.min(by: { abs($0 - seconds) < abs($1 - seconds) }) ?? seconds
    }

    /// Keeps every value somewhere the engine can honour: the overlap inside both tracks, and a
    /// beat match a whole number of beats long.
    private mutating func clamp() {
        var length = min(max(overlap, Self.overlapRange.lowerBound), Self.overlapRange.upperBound)
        if preset == .beatMatch, let outgoing, outgoing.bpm > 0 {
            let period = 60 / outgoing.bpm
            length = max((length / period).rounded(), 1) * period
        }
        length = min(length, max(outgoingDuration, Self.overlapRange.lowerBound))
        overlap = length
        outCue = min(max(outCue, 0), max(outgoingDuration - length, 0))
        let rate = preset == .beatMatch ? (beatMatchRate ?? 1) : 1
        inCue = min(max(inCue, 0), max(incomingDuration - length * rate, 0))
    }

    // MARK: - Result

    /// What to store: the edit, marked so AutoMix never overwrites it.
    public var recipe: MixRecipe {
        let gain = TransitionPlanner.gain(outgoing: outgoing?.loudness, incoming: incoming?.loudness)
        let spec: TransitionSpec
        switch preset {
        case .beatMatch:
            spec = TransitionSpec(style: .beatBlend, overlap: overlap, startTime: outCue, incomingCue: inCue,
                                  incomingRate: Float(beatMatchRate ?? 1), incomingGain: gain, filter: .bassSwap)
        case .fade:
            spec = TransitionSpec(style: .equalPower, overlap: overlap, startTime: outCue, incomingCue: inCue, incomingGain: gain)
        case .rise:
            spec = TransitionSpec(style: .filterSweep, overlap: overlap, startTime: outCue, incomingCue: inCue, incomingGain: gain, filter: .sweep)
        }
        return MixRecipe(from: fromKey, to: toKey, spec: spec, origin: .edited)
    }
}
