//
//  TextNormalizerEquivalenceTests.swift
//  PlaybackCoreTests
//
//  `TextNormalizer.normalize` has an ASCII fast path and `normalizeStrippingVersions` uses
//  precompiled regexes. Both must be byte-for-byte the old behaviour, which these tests pin by
//  comparing against the Foundation-only reference implementations kept here.
//

import Foundation
@testable import PlaybackCore
import Testing

/// The pre-optimisation `normalizeStrippingVersions`, verbatim.
private func referenceStrippingVersions(_ input: String) -> String {
    var text = input
    text = text.replacingOccurrences(
        of: "[\\(\\[（【][^\\)\\]）】]*[\\)\\]）】]", with: " ", options: .regularExpression
    )
    text = text.replacingOccurrences(of: "\\s+-\\s+.*$", with: "", options: .regularExpression)
    return TextNormalizer.normalizeGeneral(text)
}

/// Strips U+0301, the one combining mark the fuzz alphabet uses; see the NBSP counterexample below.
private func withoutOrphanMarks(_ s: String) -> String {
    s.replacingOccurrences(of: "\u{0301}", with: "")
}

@Suite("TextNormalizer equivalence")
struct TextNormalizerEquivalenceTests {
    /// Exhaustive: every ASCII string of length 0, 1 and 2 (1 + 128 + 16,384 strings). Whitespace,
    /// control characters and the `&` fold all live at length ≤ 2, and so does every separator
    /// collapse rule, so this covers the fast path's whole case analysis.
    @Test("ASCII fast path equals the general path on every string up to length 2")
    func exhaustiveShortASCII() {
        let all = (0 ..< 128).map { Character(UnicodeScalar(UInt8($0))) }
        var checked = 0
        func check(_ s: String) {
            #expect(TextNormalizer.normalize(s) == TextNormalizer.normalizeGeneral(s), "input \(s.debugDescription)")
            checked += 1
        }
        check("")
        for a in all {
            check(String(a))
            for b in all { check(String([a, b])) }
        }
        #expect(checked == 1 + 128 + 128 * 128)
    }

    /// Longer ASCII strings drawn from the characters that matter: letters, digits, both cases,
    /// `&`, every whitespace byte, punctuation, brackets.
    @Test("ASCII fast path equals the general path on random strings", arguments: propertySeeds)
    func randomASCII(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let alphabet = Array("aZ09 &&-\t\n\r\u{0B}\u{0C}_.,()[]'\"/\\é".filter(\.isASCII)) + ["\u{00}", "\u{7F}"]
        for _ in 0 ..< 20 {
            let s = String((0 ..< Int.random(in: 0 ... 40, using: &rng)).map { _ in alphabet.randomElement(using: &rng)! })
            #expect(TextNormalizer.normalize(s) == TextNormalizer.normalizeGeneral(s), "input \(s.debugDescription)")
        }
    }

    /// Non-ASCII input must take the unchanged general path, whatever else the string contains.
    @Test("non-ASCII input is routed to the general path", arguments: propertySeeds)
    func nonASCIIUnchanged(seed: UInt64) {
        for s in MatchingCorpus.fuzz(seed: seed, count: 20) + MatchingCorpus.titles {
            #expect(TextNormalizer.normalize(s) == TextNormalizer.normalizeGeneral(s), "input \(s.debugDescription)")
        }
    }

    @Test("precompiled version-stripping regexes equal the per-call ones", arguments: propertySeeds)
    func strippingVersionsUnchanged(seed: UInt64) {
        for s in MatchingCorpus.fuzz(seed: seed, count: 20) + MatchingCorpus.titles {
            #expect(
                TextNormalizer.normalizeStrippingVersions(s) == referenceStrippingVersions(s),
                "input \(s.debugDescription)"
            )
        }
    }

    // MARK: Invariants of the normalizer itself

    /// Idempotent: normalising twice changes nothing. A matcher that compares normalised strings
    /// relies on this, otherwise a normalised cache key would not equal a freshly normalised query.
    @Test("normalize is idempotent", arguments: propertySeeds)
    func idempotent(seed: UInt64) {
        for s in MatchingCorpus.fuzz(seed: seed, count: 20).map(withoutOrphanMarks) {
            let once = TextNormalizer.normalize(s)
            #expect(TextNormalizer.normalize(once) == once, "input \(s.debugDescription)")
        }
    }

    /// Output has no leading, trailing or doubled spaces.
    @Test("normalize output is trimmed and single-spaced", arguments: propertySeeds)
    func wellFormed(seed: UInt64) {
        for s in MatchingCorpus.fuzz(seed: seed, count: 20).map(withoutOrphanMarks) {
            let out = TextNormalizer.normalize(s)
            #expect(!out.hasPrefix(" ") && !out.hasSuffix(" ") && !out.contains("  "), "input \(s.debugDescription)")
        }
    }

    @Test("similarity is symmetric and bounded", arguments: propertySeeds)
    func similarityProperties(seed: UInt64) {
        let strings = MatchingCorpus.fuzz(seed: seed, count: 6)
        for a in strings {
            for b in strings {
                let ab = TextNormalizer.similarity(a, b)
                #expect(ab == TextNormalizer.similarity(b, a))
                #expect((0 ... 1).contains(ab))
            }
            #expect(TextNormalizer.similarity(a, a) == 1)
        }
    }

    /// COUNTEREXAMPLE (pre-existing, behaviour left unchanged for byte-for-byte output): a no-break
    /// space followed by a combining mark is one grapheme, so the literal `replacingOccurrences` that
    /// folds U+00A0 to a plain space does not match it. The NBSP then survives the regex (ICU's `\s`
    /// keeps `\p{Z}`) and `split(separator: " ")` does not split on it, so it leaks into the output.
    @Test("normalize folds a no-break space even when a combining mark follows it")
    func nbspWithCombiningMark() {
        withKnownIssue("U+00A0 + U+0301 survives the character folds as a grapheme") {
            #expect(TextNormalizer.normalize("\u{00A0}\u{0301}a") == "a")
        }
    }
}
