//
//  PropertySupport.swift
//  ModelsTests
//
//  Seedable generator and a title corpus for property tests, so a failure can be replayed from the
//  seed named in its test case.
//

import Foundation

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &+ 0x9E37_79B9_7F4A_7C15
    }

    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

let propertySeeds: [UInt64] = Array(0 ..< 100)

enum TitleCorpus {
    static let titles: [String] = [
        "Ivy", "Ivy (Remastered 2019)", "Ivy - 2011 Remaster", "Ivy [Live at Wembley]", "Ivy (Acoustic)",
        "Ivy - Live", "Yellow (feat. Someone)", "Yellow ft. Someone", "Yellow featuring Someone",
        "Yellow - Remix", "Alive", "Oliver", "Deliver Us (Instrumental)", "Song [Explicit]", "Song (Clean)",
        "Don’t Stop Believin’", "Beyoncé – Halo", "Björk: Army of Me", "AC/DC - T.N.T.", "(only brackets)",
        "a (live) b (remix) c", "x - remaster", "x - remastered edition", "x  -  Live at the Apollo", "",
        "  spaced   out  ", "Ünlü Şarkı (Live)", "夜に駆ける (Remastered)", "Mr. Brightside (Live at Royal Albert Hall) - 2020",
        "Tab\tbed", "line1\nline2 - live\nline3", "Song (unclosed", "Song unopened)", "[live", "feat. nobody",
    ]

    static func fuzz(seed: UInt64, count: Int) -> [String] {
        var rng = SeededGenerator(seed: seed)
        let words = ["live", "Live", "REMIX", "remaster", "Remastered", "acoustic", "instrumental", "feat.", "ft", "featuring",
                     "explicit", "clean", "Alive", "song", "x", "é", "ñ", "-", "–", "(", ")", "[", "]", " ", "  ", "'", "&", "1999", "\n", "\t"]
        return (0 ..< count).map { _ in
            (0 ..< Int.random(in: 0 ... 8, using: &rng)).map { _ in words.randomElement(using: &rng)! }.joined(separator: [" ", ""].randomElement(using: &rng)!)
        }
    }

    static var all: [String] { titles + fuzz(seed: 99, count: 300) }
}
