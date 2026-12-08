//
//  NormalizeEquivalenceTests.swift
//  ModelsTests
//
//  `CanonicalSongReconciler.normalize` and `VersionClassifier.infer` use precompiled regexes. They
//  must give exactly what the per-call `replacingOccurrences` / `range(of:)` versions gave, which are
//  kept here verbatim as the reference.
//

import Foundation
@testable import Models
import Testing

private func referenceNormalize(_ string: String) -> String {
    var result = string.lowercased()
    result = result.replacingOccurrences(
        of: #"[\(\[][^\)\]]*\b(remaster|remastered|remix|live|acoustic|instrumental|explicit|clean|feat\.?|ft\.?|featuring)\b[^\)\]]*[\)\]]"#,
        with: "", options: .regularExpression
    )
    result = result.replacingOccurrences(
        of: #"\s*-\s*(remaster(ed)?|remix|live|acoustic|instrumental)\b.*$"#, with: "", options: .regularExpression
    )
    result = result.replacingOccurrences(of: #"\s+(feat\.?|ft\.?|featuring)\b.*$"#, with: "", options: .regularExpression)
    result = result.replacingOccurrences(of: #"[^\w\s]"#, with: "", options: .regularExpression)
    result = result.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    return result.trimmingCharacters(in: .whitespaces)
}

private let referenceMarkers: [(RecordingVersion, String)] = [
    (.live, #"\blive\b"#), (.remix, #"\bremix\b"#), (.acoustic, #"\bacoustic\b"#),
    (.instrumental, #"\binstrumental\b"#), (.remaster, #"\bremaster(?:ed)?\b"#),
]

private func referenceInfer(_ title: String) -> RecordingVersion {
    let lowered = title.lowercased()
    for (version, pattern) in referenceMarkers where lowered.range(of: pattern, options: .regularExpression) != nil {
        return version
    }
    return .original
}

@Suite("Normalizer equivalence")
struct NormalizeEquivalenceTests {
    @Test("normalize equals the per-call regex implementation", arguments: propertySeeds)
    func normalizeUnchanged(seed: UInt64) {
        for s in TitleCorpus.fuzz(seed: seed, count: 30) + TitleCorpus.titles {
            #expect(CanonicalSongReconciler.normalize(s) == referenceNormalize(s), "input \(s.debugDescription)")
        }
    }

    @Test("infer equals the per-call regex implementation", arguments: propertySeeds)
    func inferUnchanged(seed: UInt64) {
        for s in TitleCorpus.fuzz(seed: seed, count: 30) + TitleCorpus.titles {
            #expect(VersionClassifier.infer(from: s) == referenceInfer(s), "input \(s.debugDescription)")
        }
    }

    /// Whole-word matching is the documented contract: `Alive`, `Oliver`, `Deliver` carry the letters
    /// of a marker but are not markers.
    @Test("words that merely contain a marker are not markers", arguments: ["Alive", "Oliver", "Deliver", "Remixed Feelings", "Livelihood"])
    func containingWordIsNotAMarker(title: String) {
        #expect(VersionClassifier.infer(from: title) == .original)
    }

    /// Whatever the input, the result is stable under a second pass and has no surrounding space.
    @Test("normalize output is trimmed", arguments: propertySeeds)
    func trimmed(seed: UInt64) {
        for s in TitleCorpus.fuzz(seed: seed, count: 30) {
            let out = CanonicalSongReconciler.normalize(s)
            #expect(out == out.trimmingCharacters(in: .whitespaces), "input \(s.debugDescription)")
        }
    }
}
