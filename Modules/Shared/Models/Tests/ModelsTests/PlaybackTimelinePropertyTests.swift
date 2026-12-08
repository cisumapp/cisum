//
//  PlaybackTimelinePropertyTests.swift
//  ModelsTests
//
//  Property form of the rule in `PlaybackTimeline`'s doc comment: a timeline length is never
//  invented, and "unknown" is `nil`, never 0 (the value that "previously made an unloaded track look
//  like a finished one").
//

import Foundation
@testable import Models
import Testing

private func randomDuration(_ rng: inout SeededGenerator) -> Double? {
    switch Int.random(in: 0 ..< 9, using: &rng) {
    case 0: nil
    case 1: 0
    case 2: -Double.random(in: 0.001 ... 500, using: &rng)
    case 3: .nan
    case 4: .infinity
    case 5: -.infinity
    default: Double.random(in: 0.001 ... 7200, using: &rng)
    }
}

private func isUsable(_ d: Double?) -> Bool {
    guard let d else { return false }
    return d.isFinite && d > 0
}

@Suite("PlaybackTimeline properties")
struct PlaybackTimelinePropertyTests {
    @Test("usable is the identity on finite positives and nil on everything else", arguments: propertySeeds)
    func usableIsFilter(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        for _ in 0 ..< 50 {
            let d = randomDuration(&rng)
            #expect(PlaybackTimeline.usable(d) == (isUsable(d) ? d : nil), "input \(String(describing: d))")
        }
    }

    /// Precedence reported > observed > canonical, each only when usable; and the result is never
    /// 0, negative, NaN or infinite, and always one of the three inputs (never invented).
    @Test("duration picks the first usable of reported, observed, canonical", arguments: propertySeeds)
    func precedence(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        for _ in 0 ..< 50 {
            let reported = randomDuration(&rng)
            let observed = randomDuration(&rng)
            let canonical = randomDuration(&rng) ?? 0
            let result = PlaybackTimeline.duration(canonical: canonical, observed: observed, reported: reported)

            let expected = [reported, observed, canonical].first(where: isUsable) ?? nil
            #expect(result == expected, "\(String(describing: reported)) \(String(describing: observed)) \(canonical)")
            if let result {
                #expect(result.isFinite && result > 0)
            }
            // "No usable length" is exactly nil, not 0.
            #expect((result == nil) == ![reported, observed, canonical].contains(where: isUsable))
        }
    }
}
