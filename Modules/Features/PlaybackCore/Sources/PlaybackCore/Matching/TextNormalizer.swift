//
//  TextNormalizer.swift
//  Player
//
//  THE normalizer. There were three.
//

import Foundation

/// Canonicalises titles and artist names for comparison.
///
/// The previous implementation had three of these — `SearchRanker.normalize` in ProviderSDK,
/// `YouTubeStreamResolver.normalizeForMatching` (private, in Player), and
/// `MusicMetadataNormalizer.tokenOverlapScore` (public in Utilities, used by exactly one caller).
/// They disagreed, which meant the same two strings could match in one code path and not another.
public enum TextNormalizer {
    /// Lowercased, punctuation-stripped, whitespace-collapsed, diacritics folded.
    ///
    /// Smart quotes and full-width CJK brackets are mapped to ASCII first: providers disagree on
    /// which they emit for the same release, so `"Song (Live)"` and `"Song（Live）"` must reduce to
    /// the same thing.
    public static func normalize(_ input: String) -> String {
        if let ascii = normalizeASCII(input) { return ascii }
        return normalizeGeneral(input)
    }

    /// The general path: Unicode folding through Foundation. Unchanged, and the reference the
    /// ASCII fast path is held equal to.
    static func normalizeGeneral(_ input: String) -> String {
        var text = input.lowercased()

        for (from, to) in Self.characterFolds {
            text = text.replacingOccurrences(of: from, with: to)
        }

        text = text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        text = text.replacingOccurrences(of: "[^a-z0-9\\s]", with: " ", options: .regularExpression)
        return text.split(separator: " ").joined(separator: " ")
    }

    /// One pass over the bytes for pure-ASCII input, which is most titles and artists; `nil` as soon
    /// as a non-ASCII byte is seen, so the caller takes the general path.
    ///
    /// Equal to `normalizeGeneral` on every ASCII string, by construction:
    /// - letters lowercase; digits stay; `&` becomes the word `and` (the one ASCII fold);
    /// - `\t \n \u{0B} \f \r` (0x09...0x0D) survive the regex's `\s` and are never split on, so they
    ///   stay inside tokens (checked empirically: that is exactly the ASCII set ICU's `\s` keeps,
    ///   besides the space itself);
    /// - everything else, space included, becomes a separator, and runs of separators collapse to one
    ///   space with none leading or trailing — which is what `split(" ")` + `joined(" ")` does.
    /// The differential tests check this on every ASCII pair and on seeded random strings.
    static func normalizeASCII(_ input: String) -> String? {
        var out: [UInt8] = []
        out.reserveCapacity(input.utf8.count + 8)
        var pendingSpace = false

        @inline(__always) func emit(_ byte: UInt8) {
            if pendingSpace, !out.isEmpty { out.append(0x20) }
            pendingSpace = false
            out.append(byte)
        }

        for byte in input.utf8 {
            switch byte {
            case 0x80...:
                return nil
            case UInt8(ascii: "a") ... UInt8(ascii: "z"), UInt8(ascii: "0") ... UInt8(ascii: "9"),
                 0x09 ... 0x0D:
                emit(byte)
            case UInt8(ascii: "A") ... UInt8(ascii: "Z"):
                emit(byte | 0x20)
            case UInt8(ascii: "&"):
                pendingSpace = true
                emit(UInt8(ascii: "a")); emit(UInt8(ascii: "n")); emit(UInt8(ascii: "d"))
                pendingSpace = true
            default:
                pendingSpace = true
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// Normalises and removes version tags, for comparing the *work* rather than the release.
    ///
    /// `"Ivy (Remastered 2019)"` and `"Ivy"` compare equal here. Whether the difference matters is
    /// `VariantDetector`'s decision, not this one's — stripping and detecting are kept separate so
    /// a deliberate search for a live version is not defeated by the normalizer.
    public static func normalizeStrippingVersions(_ input: String) -> String {
        // Bracketed suffixes: (Remastered), [Live], （Live）
        // Trailing dash suffixes: "Song - 2011 Remaster"
        // Both patterns are compiled once; `replacingOccurrences(options: .regularExpression)`
        // recompiled them on every call, and this runs several times per candidate in matching.
        var text = input
        for (regex, template) in [(Self.bracketedSuffix, " "), (Self.dashSuffix, "")] {
            text = regex.stringByReplacingMatches(
                in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template
            )
        }

        return normalize(text)
    }

    /// Splits into comparable tokens.
    public static func tokens(_ input: String) -> [String] {
        normalize(input).split(separator: " ").map(String.init)
    }

    /// Fraction of `expected`'s tokens present in `candidate`, 0...1.
    ///
    /// Asymmetric on purpose: a candidate carrying extra words ("Ivy — Frank Ocean — Blonde Full
    /// Album") should still match a search for "Ivy", while a candidate *missing* words should not.
    public static func tokenOverlap(expected: String, candidate: String) -> Double {
        let expectedTokens = Set(tokens(expected))
        guard !expectedTokens.isEmpty else { return 0 }
        let candidateTokens = Set(tokens(candidate))
        return Double(expectedTokens.intersection(candidateTokens).count) / Double(expectedTokens.count)
    }

    /// `tokenOverlap` over the words that identify a name, for artist comparison.
    ///
    /// Filler words carry no identity: "The Late Show with Stephen Colbert" shares "the" with
    /// "The Weeknd", which alone was half of the plain overlap and cleared the artist gate. A name made
    /// only of filler ("The The") falls back to the plain overlap.
    public static func nameOverlap(expected: String, candidate: String) -> Double {
        let expectedTokens = Set(tokens(expected)).subtracting(fillerWords)
        guard !expectedTokens.isEmpty else { return tokenOverlap(expected: expected, candidate: candidate) }
        let candidateTokens = Set(tokens(candidate))
        return Double(expectedTokens.intersection(candidateTokens).count) / Double(expectedTokens.count)
    }

    private static let bracketedSuffix = try! NSRegularExpression(pattern: "[\\(\\[（【][^\\)\\]）】]*[\\)\\]）】]")
    private static let dashSuffix = try! NSRegularExpression(pattern: "\\s+-\\s+.*$")

    static let fillerWords: Set<String> = ["the", "a", "an", "and", "of", "feat", "ft", "featuring", "with", "x"]

    /// Sørensen–Dice similarity over character bigrams, 0...1.
    ///
    /// Catches near-misses that token overlap misses — transliterations, small misspellings, and
    /// spacing differences — because it compares character sequences rather than whole words.
    public static func similarity(_ a: String, _ b: String) -> Double {
        let first = bigrams(normalize(a))
        let second = bigrams(normalize(b))
        guard !first.isEmpty, !second.isEmpty else {
            return normalize(a) == normalize(b) ? 1 : 0
        }
        let shared = first.intersection(second).count
        return 2.0 * Double(shared) / Double(first.count + second.count)
    }

    /// Collapses letter-spaced text: `"s l o w e d"` becomes `"slowed"`.
    ///
    /// A real pattern in user-uploaded titles that otherwise defeats tokenisation entirely, since
    /// every letter becomes its own token.
    public static func collapseSpacedLetters(_ input: String) -> String {
        input.replacingOccurrences(
            of: "\\b(?:\\w\\s){2,}\\w\\b",
            with: "",
            options: .regularExpression
        ).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    // MARK: - Private

    private static func bigrams(_ input: String) -> Set<String> {
        let characters = Array(input.replacingOccurrences(of: " ", with: ""))
        guard characters.count > 1 else { return [] }
        return Set((0 ..< characters.count - 1).map { String(characters[$0 ... $0 + 1]) })
    }

    /// Characters providers spell differently for the same release.
    private static let characterFolds: [(String, String)] = [
        ("\u{2018}", "'"), ("\u{2019}", "'"), // curly single quotes
        ("\u{201C}", "\""), ("\u{201D}", "\""), // curly double quotes
        ("\u{FF08}", "("), ("\u{FF09}", ")"), // full-width parentheses
        ("\u{3010}", "["), ("\u{3011}", "]"), // CJK lenticular brackets
        ("\u{2013}", "-"), ("\u{2014}", "-"), // en/em dash
        ("\u{00A0}", " "), // non-breaking space
        ("&", " and "),
    ]
}
