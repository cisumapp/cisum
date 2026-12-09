//
//  TransitionPlanner.swift
//  PlaybackCore
//
//  AutoMix: decides how one track should hand over to the next, from what analysis knows.
//

import Foundation
import Models

/// A pure function from two analysed tracks to a `TransitionSpec`, so it is tested with made-up
/// beat grids and no player. It degrades by tiers (`docs/plans/mixing.md` §3): the more it can
/// trust the analysis, the more ambitious the transition, and with no trust it is the plain fade.
public enum TransitionPlanner {
    public struct Track: Sendable {
        public var ref: PlayableRef
        /// Seconds, as the player will play it.
        public var duration: Double
        public var analysis: TrackAnalysis?

        public init(ref: PlayableRef, duration: Double, analysis: TrackAnalysis?) {
            self.ref = ref
            self.duration = duration
            self.analysis = analysis
        }
    }

    /// Tracks shorter than this (interludes, skits) are not blended.
    static let minimumTrackLength = 45.0
    /// How far the incoming tempo may be bent to meet the outgoing one: 6 percent is about a
    /// semitone's worth of speed, and below what most people hear as a change.
    public static let stretchLimit = 0.06
    /// The least music a beat grid must cover for the planner to rely on it.
    static let minimumBeats = 16
    /// The most real music a transition may cut from the end of the outgoing track.
    static let maximumSkippedTail = 10.0
    /// The most the incoming track is turned down to match a louder outgoing one.
    static let maximumGainCutDB = 6.0

    public static func plan(from outgoing: Track, to incoming: Track, requestedOverlap: Double, stretchLimit: Double = stretchLimit) -> TransitionSpec {
        // Tier 1: albums run into each other, and a skit is not worth blending.
        let base = Crossfade.seconds(requested: requestedOverlap, from: outgoing.ref, to: incoming.ref)
        let shortest = min(outgoing.duration, incoming.duration)
        guard base > 0, shortest == 0 || shortest >= minimumTrackLength else { return .gapless }
        let plain = TransitionSpec(style: .equalPower, overlap: base)

        // Tier 2: without a trusted beat grid on both sides, a plain fade.
        guard let out = outgoing.analysis, let into = incoming.analysis, trusted(out), trusted(into) else { return plain }

        // Grids from different engines are about 38 ms apart in how they place a beat, so they
        // cannot be lined up against each other: filter instead (tier 4 needs no grid).
        let sameEngine = out.engine == into.engine

        // Tier 4: tempos too far apart to match. Both are measured, so neither is stretched; the
        // outgoing track is filtered away as the incoming one opens up.
        guard sameEngine, let rate = rate(outgoingBPM: out.bpm, incomingBPM: into.bpm, limit: stretchLimit) else {
            return TransitionSpec(
                style: .filterSweep, overlap: base,
                incomingGain: gain(outgoing: out.loudness, incoming: into.loudness),
                filter: .sweep
            )
        }

        // Tier 3: tempos close enough, after allowing for half and double time, to be matched.

        let period = 60 / out.bpm
        let duration = outgoing.duration > 0 ? outgoing.duration : out.duration
        let beats = Self.beatsFor(overlap: min(base, duration / 3), period: period)
        let overlap = Double(beats) * period
        // Open on the last beat that still lets the overlap finish by the end of the track.
        let target = duration - overlap
        guard let start = out.beats.last(where: { $0 <= target }), start > 0,
              target - start <= 2 * period, // the grid reaches the end of the track
              duration - (start + overlap) <= maximumSkippedTail
        else { return plain }
        guard let cue = into.beats.first else { return plain }

        return TransitionSpec(
            style: .beatBlend,
            overlap: overlap,
            startTime: start,
            incomingCue: cue,
            incomingRate: Float(rate),
            incomingGain: gain(outgoing: out.loudness, incoming: into.loudness),
            filter: .bassSwap
        )
    }

    private static func trusted(_ analysis: TrackAnalysis) -> Bool {
        analysis.tempoStrength >= TrackAnalysis.minimumTempoStrength && analysis.beats.count >= minimumBeats
    }

    /// A whole number of beats, in fours, near `seconds`, and at least eight.
    static func beatsFor(overlap seconds: Double, period: Double) -> Int {
        max(8, Int((seconds / period / 4).rounded()) * 4)
    }

    /// The rate that makes the incoming beats fall where the outgoing ones do, or `nil` when that is
    /// more than `limit` away from 1. A tempo read at half or double (70 for 140) is folded first:
    /// X0 showed the analyzer cannot tell the octave, and a beat grid at either is the same pulse.
    static func rate(outgoingBPM: Double, incomingBPM: Double, limit: Double) -> Double? {
        let candidates = [1.0, 2.0, 0.5].map { outgoingBPM / (incomingBPM * $0) }
        guard let best = candidates.min(by: { abs(log($0)) < abs(log($1)) }), abs(best - 1) <= limit else { return nil }
        return best
    }

    /// Turn the incoming track down (never up) to the outgoing one's level, by at most 6 dB.
    static func gain(outgoing: Double?, incoming: Double?) -> Float {
        guard let outgoing, let incoming else { return 1 }
        let cut = min(0, max(outgoing - incoming, -maximumGainCutDB))
        return Float(pow(10, cut / 20))
    }
}
