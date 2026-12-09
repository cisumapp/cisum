//
//  SmartOrderTests.swift
//  PlaybackCoreTests
//

import Foundation
@testable import PlaybackCore
import Testing

@Suite("Smart Reorder")
struct SmartOrderTests {
    private func track(_ bpm: Double, tonic: Int = 0, minor: Bool = false, confidence: Double = 0.9) -> TrackAnalysis {
        TrackAnalysis(duration: 200, bpm: bpm, tempoStrength: 0.6, beats: [], key: MusicalKey(tonic: tonic, isMinor: minor, confidence: confidence),
                      introEnd: nil, outroStart: nil, loudness: -14)
    }

    @Test("wheel distance: relative key is 1, a step is 1, a diagonal is 2, the wheel wraps")
    func wheel() {
        let c = MusicalKey(tonic: 0, isMinor: false, confidence: 1) // 8B
        #expect(c.camelot == "8B")
        #expect(SmartOrder.camelotDistance(c, MusicalKey(tonic: 9, isMinor: true, confidence: 1)) == 1) // 8A
        #expect(SmartOrder.camelotDistance(c, MusicalKey(tonic: 7, isMinor: false, confidence: 1)) == 1) // 9B
        #expect(SmartOrder.camelotDistance(c, MusicalKey(tonic: 4, isMinor: true, confidence: 1)) == 2) // 9A... diagonal
        #expect(SmartOrder.camelotDistance(MusicalKey(tonic: 6, isMinor: false, confidence: 1), c) == 6) // 2B is 6 round
        #expect(SmartOrder.camelotDistance(MusicalKey(tonic: 1, isMinor: false, confidence: 1), MusicalKey(tonic: 8, isMinor: false, confidence: 1)) == 1) // 12B vs 1B
    }

    @Test("half and double time are the same pulse")
    func tempo() {
        #expect(SmartOrder.tempoDifference(70, 140) < 1e-9)
        #expect(abs(SmartOrder.tempoDifference(120, 126) - 5) < 1e-9)
    }

    @Test("a shuffled set of compatible tracks is sorted into a smooth path, never worse")
    func improves() {
        // Tempos 100...150 in key steps round the wheel, scrambled.
        let ordered = (0 ..< 10).map { track(100 + Double($0) * 5, tonic: ($0 * 7) % 12) }
        let scrambled = [7, 2, 9, 0, 5, 3, 8, 1, 6, 4].map { ordered[$0] }
        let result = SmartOrder.order(scrambled)
        #expect(result.sorted() == Array(0 ..< 10))
        #expect(SmartOrder.totalCost(of: result, scrambled) < SmartOrder.totalCost(of: Array(0 ..< 10), scrambled))
    }

    @Test("an order that is already best comes back unchanged")
    func alreadyBest() {
        let tracks = (0 ..< 6).map { track(100 + Double($0)) }
        #expect(SmartOrder.order(tracks) == Array(0 ..< 6))
    }

    @Test("unanalysed tracks keep the permutation valid and the cost no worse")
    func unknowns() {
        let tracks: [TrackAnalysis?] = [track(120), nil, track(122), nil, track(90, tonic: 6), track(121)]
        let result = SmartOrder.order(tracks)
        #expect(result.sorted() == Array(0 ..< 6))
        #expect(SmartOrder.totalCost(of: result, tracks) <= SmartOrder.totalCost(of: Array(0 ..< 6), tracks))
    }

    @Test("tiny playlists are left alone; the result is deterministic")
    func smallAndStable() {
        #expect(SmartOrder.order([]) == [])
        #expect(SmartOrder.order([track(100), track(130)]) == [0, 1])
        let tracks = (0 ..< 12).map { track(90 + Double(($0 * 37) % 50), tonic: ($0 * 5) % 12, minor: $0 % 2 == 0) }
        #expect(SmartOrder.order(tracks) == SmartOrder.order(tracks))
    }

    @Test("runs in milliseconds on a normal playlist")
    func speed() {
        let tracks = (0 ..< 150).map { track(80 + Double(($0 * 37) % 90), tonic: ($0 * 5) % 12, minor: $0 % 3 == 0) }
        let start = Date()
        let result = SmartOrder.order(tracks)
        let seconds = Date().timeIntervalSince(start)
        #expect(result.sorted() == Array(0 ..< 150))
        #expect(seconds < 2)
        print("SmartOrder 150 tracks: \(Int(seconds * 1000)) ms")
    }

    @Test("arranging by keys, and arranging back, restores the order; duplicates and strangers are kept")
    func arrange() {
        let songs = ["a", "b", "c", "b", "d"]
        let reordered = SmartOrder.arrange(songs, by: { $0 }, toMatch: ["d", "b", "a", "c", "b"])
        #expect(reordered == ["d", "b", "a", "c", "b"])
        #expect(SmartOrder.arrange(reordered, by: { $0 }, toMatch: songs) == songs)
        // "x" is not named: it goes last, after the named ones, in its own order.
        #expect(SmartOrder.arrange(["x", "a", "b", "y"], by: { $0 }, toMatch: ["b", "a"]) == ["b", "a", "x", "y"])
    }
}
