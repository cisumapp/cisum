//
//  PropertyTestSupport.swift
//  PlaybackCoreTests
//
//  A seedable generator, so a failing property can be replayed from the seed in its name.
//  Swift's own `SystemRandomNumberGenerator` cannot be seeded, which makes its failures
//  unrepeatable.
//

import Foundation

/// SplitMix64: tiny, fast, and fully determined by its seed.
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

/// Seeds every property test runs against. Each seed is a separate test case, so a failure names
/// the exact seed to replay.
let propertySeeds: [UInt64] = Array(0 ..< 200)
