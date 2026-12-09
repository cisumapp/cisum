//
//  TrackAnalysis.swift
//  PlaybackCore
//
//  What the analyzer learns about one track: the numbers AutoMix and Mixing plan from.
//

import Foundation

/// A musical key, as Spotify's chips show it.
public struct MusicalKey: Equatable, Sendable, Codable {
    /// Pitch class of the tonic, 0 = C.
    public var tonic: Int
    public var isMinor: Bool
    /// How far the best key's correlation is ahead of the runner-up, 0...1. Low means ambiguous.
    public var confidence: Double

    static let names = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]

    public var name: String { Self.names[tonic] + (isMinor ? " minor" : " major") }

    /// The Camelot wheel position: 8B is C major, 8A its relative minor A minor, and each step up
    /// the wheel is a fifth. Neighbours (±1, or the A/B swap) mix harmonically.
    public var camelot: String { "\(camelotNumber)\(isMinor ? "A" : "B")" }

    /// 1...12, the position round the wheel.
    public var camelotNumber: Int {
        let relativeMajor = isMinor ? (tonic + 3) % 12 : tonic
        return ((relativeMajor * 7) % 12 + 7) % 12 + 1
    }
}

public struct TrackAnalysis: Equatable, Sendable, Codable {
    /// Bumped when the analyzer changes what it returns, so stored results are redone.
    public static let version = 4

    public var duration: Double
    /// Beats per minute, folded to the usual 55...215 range with a lean towards about 115.
    public var bpm: Double
    /// How periodic the track is, 0...1: the autocorrelation at one beat for the DSP engine, the
    /// share of steady gaps between beats for the model. Low means the grid should not be trusted.
    public var tempoStrength: Double
    /// Seconds into the track, one per beat.
    public var beats: [Double]
    public var key: MusicalKey?
    /// A beat where the track's intro seems to end and its body starts. A candidate, not a fact.
    public var introEnd: Double?
    /// A beat where the body seems to end and the outro starts.
    public var outroStart: Double?
    /// Average level of the music in dB below full scale (gated: silence and quiet passages do not
    /// count). Unweighted, so it compares tracks roughly rather than measuring LUFS.
    public var loudness: Double?
    /// The beats that start a bar, a subset of `beats`. Empty from the DSP analyzer, which cannot tell.
    public var downbeats: [Double] = []
    /// What found the beats. Two tracks' grids only line up when the same engine made both: the
    /// DSP analyzer marks the onset and the model marks where listeners tap, about 38 ms later.
    public var engine: Engine = .dsp
    /// The loudest sample in each of `peakCount` equal slices of the track, 0...255 of full scale
    /// (square-rooted so quiet passages stay visible). What the Mixing editor draws.
    public var peaks: [UInt8] = []

    public enum Engine: String, Equatable, Sendable, Codable {
        case dsp
        case beatThis
    }
}

extension TrackAnalysis {
    public static let peakCount = 600

    /// Below this the tempo is probably a guess (X0: wrong readings scored 0.39 to 0.53, so this
    /// only hides the clearly aimless ones).
    public static let minimumTempoStrength = 0.3
    /// Below this the key is ambiguous (X0: about half of real tracks were under 0.5).
    public static let minimumKeyConfidence = 0.5

    /// "128 · 8A" for a row, leaving out whichever half is not trustworthy; `nil` if neither is.
    public var chip: String? {
        var parts: [String] = []
        if tempoStrength >= Self.minimumTempoStrength { parts.append("\(Int(bpm.rounded()))") }
        if let key, key.confidence >= Self.minimumKeyConfidence { parts.append(key.camelot) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
