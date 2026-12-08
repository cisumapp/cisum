//
//  FormatCompatibilityPropertyTests.swift
//  PlaybackCoreTests
//
//  Property form of the rule that replaced `mimeType.hasPrefix("audio/mp4")`: the verdict is total
//  (every input gets one), refusals always carry a reason, and the containers cisum cannot play are
//  refused whatever parameters or casing the provider sends.
//

import Foundation
@testable import PlaybackCore
import ProviderSDK
import Testing

private let unsupported = ["audio/webm", "video/webm", "audio/ogg", "video/ogg", "application/ogg", "audio/opus", "audio/x-opus"]
private let progressive = ["audio/mp4", "audio/x-m4a", "audio/m4a", "audio/aac", "audio/mpeg", "audio/mp3", "audio/flac", "audio/wav"]

private func randomCase(_ s: String, _ rng: inout SeededGenerator) -> String {
    String(s.map { Bool.random(using: &rng) ? Character($0.uppercased()) : $0 })
}

private func randomParams(_ rng: inout SeededGenerator) -> String {
    ["", "; codecs=\"opus\"", "; codecs=\"mp4a.40.2\"", " ; codecs=\"avc1.42001E, mp4a.40.2\"", ";", "; rate=44100"]
        .randomElement(using: &rng)!
}

@Suite("PlaybackFormatCompatibility properties")
struct FormatCompatibilityPropertyTests {
    @Test("assess is total and never crashes on arbitrary strings", arguments: propertySeeds)
    func total(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let alphabet = Array("audio/mp4webmvdeo;=,\" \t\n\u{00A0}é夜codecs.-+0")
        for _ in 0 ..< 30 {
            let s = String((0 ..< Int.random(in: 0 ... 40, using: &rng)).map { _ in alphabet.randomElement(using: &rng)! })
            for kind in [SourceStream.Kind.direct, .hls] {
                let verdict = PlaybackFormatCompatibility.assess(mimeType: s, kind: kind)
                if case let .unsupported(rejection) = verdict {
                    #expect(!rejection.reason.isEmpty, "input \(s.debugDescription)")
                }
            }
        }
    }

    @Test("an HLS manifest is always adaptive, whatever it claims to be", arguments: propertySeeds)
    func hlsAlwaysAdaptive(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let types = unsupported + progressive + ["", "text/plain", "video/mp4"]
        for _ in 0 ..< 20 {
            let mime = randomCase(types.randomElement(using: &rng)!, &rng) + randomParams(&rng)
            #expect(PlaybackFormatCompatibility.assess(mimeType: mime, kind: .hls) == .playable(.adaptiveManifest))
        }
        #expect(PlaybackFormatCompatibility.assess(mimeType: nil, kind: .hls) == .playable(.adaptiveManifest))
    }

    /// WebM/Ogg/Opus can never reach AVPlayer, in any casing, with any parameters, with stray
    /// whitespace around the type.
    @Test("known-unplayable containers are refused with their name", arguments: propertySeeds)
    func unplayableRefused(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        for _ in 0 ..< 20 {
            let type = unsupported.randomElement(using: &rng)!
            let mime = " " + randomCase(type, &rng) + " " + randomParams(&rng)
            #expect(
                PlaybackFormatCompatibility.assess(mimeType: mime, kind: .direct)
                    == .unsupported(.containerNotSupported(type)),
                "input \(mime.debugDescription)"
            )
        }
    }

    @Test("known-playable progressive containers stay playable under any casing and parameters", arguments: propertySeeds)
    func progressivePlayable(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        for _ in 0 ..< 20 {
            let mime = randomCase(progressive.randomElement(using: &rng)!, &rng) + randomParams(&rng)
            #expect(
                PlaybackFormatCompatibility.assess(mimeType: mime, kind: .direct) == .playable(.progressiveAudio),
                "input \(mime.debugDescription)"
            )
        }
    }

    /// `container(from:)` output has no parameters, no surrounding whitespace and no uppercase, and
    /// is a fixed point of itself.
    @Test("container(from:) is normalised and idempotent", arguments: propertySeeds)
    func containerNormalised(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        for _ in 0 ..< 30 {
            let raw = " \t".randomElement(using: &rng).map(String.init)! + randomCase((unsupported + progressive).randomElement(using: &rng)!, &rng) + randomParams(&rng)
            guard let type = PlaybackFormatCompatibility.container(from: raw) else { continue }
            #expect(!type.contains(";"))
            #expect(type == type.lowercased())
            #expect(type == type.trimmingCharacters(in: .whitespaces))
            #expect(PlaybackFormatCompatibility.container(from: type) == type)
        }
    }
}
