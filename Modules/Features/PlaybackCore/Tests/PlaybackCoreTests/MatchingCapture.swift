//
//  MatchingCapture.swift
//  PlaybackCoreTests
//
//  Opt-in capture + benchmark for the text-matching hot path, used to prove a refactor is
//  byte-for-byte identical and to measure it. Both are inert unless an environment variable is set:
//
//    CISUM_GOLDEN_OUT=/path/out.txt   write every normalizer / matcher output, one line each
//    CISUM_BENCH=1                    print timings (run with `swift test -c release`)
//
//  Typical use: capture on the old commit, capture on the new one, `diff` the two files.
//

import Foundation
import Models
@testable import PlaybackCore
import ProviderSDK
import Testing

enum MatchingCorpus {
    static let titles: [String] = [
        "Ivy", "Ivy (Remastered 2019)", "Ivy - 2011 Remaster", "Coldplay - Yellow", "Yellow",
        "Song（Live）", "Song (Live)", "Don’t Stop Believin’", "Don't Stop Believin'",
        "Beyoncé – Halo", "Sigur Rós - Hoppípolla", "Björk: Army of Me", "AC/DC - T.N.T.",
        "Guns N' Roses - Sweet Child O' Mine", "Simon & Garfunkel - The Sound of Silence",
        "Rock & Roll", "S L O W E D  +  reverb", "s l o w e d", "ＦＵＬＬ　ＷＩＤＴＨ ｔｉｔｌｅ",
        "Tom Odell - Another Love (Official Video) [4K]", "【MV】 YOASOBI「夜に駆ける」", "夜に駆ける",
        "Mr. Brightside (Live at Royal Albert Hall) - 2020", "  leading and   trailing  ", "",
        "\t tab\tseparated\ttitle\n", "line1\nline2", "a\u{0B}b", "x - y - z", "(only brackets)", "[a][b](c)",
        "Café del Mar (Three 'N One Remix)", "Ünlü Şarkı", "Ørnen & the Æsir", "ß straße",
        "Song – En dash — Em dash", "Non\u{00A0}Breaking\u{00A0}Space", "Zażółć gęślą jaźń",
        "1999", "No. 1 Party Anthem", "Lose Yourself (From \"8 Mile\" Soundtrack)", "MAD WORLD (feat. Gary Jules)",
    ]

    static let artists: [String] = [
        "Frank Ocean", "Coldplay", "Coldplay, Rihanna", "Beyoncé", "Sigur Rós", "Björk", "AC/DC",
        "The Weeknd", "The The", "Simon & Garfunkel", "YOASOBI", "ヨアソビ", "Eminem feat. Dido",
        "Tyler, The Creator", "Mumford & Sons", "Ørnen", "",
    ]

    /// `n` more strings from a seeded mix of the alphabets above, so punctuation, unicode and
    /// whitespace appear in combinations nobody wrote by hand.
    static func fuzz(seed: UInt64, count: Int) -> [String] {
        var rng = SeededGenerator(seed: seed)
        let alphabet: [Character] = Array(
            "abcXYZ019 &-–—()[]（）【】'\"’“”.,:/\\\t\n\u{0B}_é ñ ü ø Æ ß ー 夜 ｆ Ａ\u{00A0}\u{0301}"
        )
        return (0 ..< count).map { _ in
            String((0 ..< Int.random(in: 0 ... 24, using: &rng)).map { _ in alphabet.randomElement(using: &rng)! })
        }
    }

    static var all: [String] { titles + artists + fuzz(seed: 42, count: 400) }

    static func candidates() -> [SourceTrack] {
        var rng = SeededGenerator(seed: 7)
        return (0 ..< 50).map { i in
            let title = titles.randomElement(using: &rng)!
            let artist = artists.randomElement(using: &rng)!
            return SourceTrack(id: "c\(i)", title: title, artist: artist,
                               durationSeconds: Double.random(in: 150 ... 300, using: &rng), isrc: nil)
        }
    }

    static let target = MatchTarget(title: "Ivy (Remastered)", artist: "Frank Ocean", album: "Blonde", durationSeconds: 249)
}

@MainActor
@Suite("Matching capture + benchmark (opt-in)")
struct MatchingCaptureTests {
    @Test("golden capture of normalizer and matcher output")
    func goldenCapture() throws {
        guard let path = ProcessInfo.processInfo.environment["CISUM_GOLDEN_OUT"] else { return }
        var lines: [String] = []
        for s in MatchingCorpus.all {
            let json = { (v: String) in String(decoding: (try? JSONEncoder().encode(v)) ?? Data(), as: UTF8.self) }
            lines.append([
                json(s), json(TextNormalizer.normalize(s)), json(TextNormalizer.normalizeStrippingVersions(s)),
                json(TextNormalizer.tokens(s).joined(separator: "|")), json(TextNormalizer.collapseSpacedLetters(s)),
            ].joined(separator: "\t"))
        }
        let pool = MatchingCorpus.titles + MatchingCorpus.artists
        for a in pool {
            for b in pool {
                lines.append("\(TextNormalizer.similarity(a, b))\t\(TextNormalizer.tokenOverlap(expected: a, candidate: b))\t\(TextNormalizer.nameOverlap(expected: a, candidate: b))")
            }
        }
        let candidates = MatchingCorpus.candidates()
        let matcher = SongMatcher()
        for c in candidates {
            lines.append("score \(c.id) \(matcher.score(c, against: MatchingCorpus.target))")
        }
        if let best = matcher.best(from: candidates, for: MatchingCorpus.target) {
            lines.append("best \(best.track.id) \(best.score) \(best.isExact)")
        }
        try lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }

    @Test("benchmark")
    func benchmark() {
        guard ProcessInfo.processInfo.environment["CISUM_BENCH"] != nil else { return }
        let clock = ContinuousClock()
        let matcher = SongMatcher()
        let candidates = MatchingCorpus.candidates()
        let strings = MatchingCorpus.titles
        var sink = 0

        func time(_ name: String, iterations: Int, _ body: () -> Void) {
            body() // warm-up
            let start = clock.now
            for _ in 0 ..< iterations { body() }
            let total = clock.now - start
            let micros = Double(total.components.seconds) * 1e6 + Double(total.components.attoseconds) / 1e12
            print("BENCH \(name): \(String(format: "%.2f", micros / Double(iterations))) us/iter")
        }

        time("normalize x\(strings.count)", iterations: 200) { for s in strings { sink &+= TextNormalizer.normalize(s).count } }
        time("normalizeStrippingVersions x\(strings.count)", iterations: 200) {
            for s in strings { sink &+= TextNormalizer.normalizeStrippingVersions(s).count }
        }
        time("SongMatcher.best 50 candidates", iterations: 100) {
            sink &+= matcher.best(from: candidates, for: MatchingCorpus.target)?.track.id.count ?? 0
        }
        let songs = candidates.map { PlayableRef(songID: nil, sourceID: "t", sourceTrackID: $0.id, title: $0.title, artist: $0.artist) }
        time("PlaybackQueue.songKey x50", iterations: 200) { for r in songs { sink &+= PlaybackQueue.songKey(r).count } }
        print("BENCH sink \(sink)")
    }
}
