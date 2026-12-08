//
//  PlaybackQueuePropertyTests.swift
//  PlaybackCoreTests
//
//  Property tests for `PlaybackQueue`: random operation sequences checked against invariants, plus
//  the two bugs the source comments say were fixed ("shuffling the whole list and then hunting for
//  the tapped track", "shuffling the played history in with it").
//

import Foundation
import Models
@testable import PlaybackCore
import Testing

private func ref(_ id: Int) -> PlayableRef {
    PlayableRef(songID: "s\(id)", sourceID: "t", sourceTrackID: "\(id)", title: "Track \(id)", artist: "Artist")
}

private func refs(_ ids: [Int]) -> [PlayableRef] {
    ids.map(ref)
}

private func ids(_ list: [PlayableRef]) -> [String] {
    list.map(\.sourceTrackID)
}

@MainActor
@Suite("PlaybackQueue properties")
struct PlaybackQueuePropertyTests {
    // MARK: Invariants under random operation sequences

    /// After ANY sequence of public operations: `position` is nil exactly when the queue is empty,
    /// it is always a valid index otherwise, and `current` is the entry at `position`.
    @Test("position/current stay consistent under random operations", arguments: propertySeeds)
    func positionInvariant(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let queue = PlaybackQueue()
        var nextID = 0
        func fresh(_ n: Int) -> [PlayableRef] {
            defer { nextID += n }
            return refs(Array(nextID ..< nextID + n))
        }

        for step in 0 ..< 60 {
            switch Int.random(in: 0 ..< 12, using: &rng) {
            case 0: queue.replace(with: fresh(Int.random(in: 0 ... 6, using: &rng)),
                                  startIndex: Int.random(in: -2 ... 8, using: &rng),
                                  shuffled: Bool.random(using: &rng))
            case 1: queue.play(fresh(1)[0], preserveQueue: Bool.random(using: &rng))
            case 2: queue.append(fresh(Int.random(in: 0 ... 3, using: &rng)))
            case 3: queue.appendUnique(fresh(Int.random(in: 0 ... 3, using: &rng)))
            case 4: queue.advance()
            case 5: queue.retreat()
            case 6: queue.jump(to: Int.random(in: -1 ... 8, using: &rng))
            case 7: queue.remove(at: Int.random(in: -1 ... 8, using: &rng))
            case 8: queue.move(from: Int.random(in: -1 ... 8, using: &rng), to: Int.random(in: -1 ... 9, using: &rng))
            case 9: queue.clear()
            case 10: queue.cycleMode()
            default: queue.mode = PlaybackMode.allCases.randomElement(using: &rng)!
            }

            #expect((queue.position == nil) == queue.entries.isEmpty, "seed \(seed) step \(step)")
            if let position = queue.position {
                #expect(queue.entries.indices.contains(position), "seed \(seed) step \(step)")
                #expect(queue.current == queue.entries[position], "seed \(seed) step \(step)")
            } else {
                #expect(queue.current == nil)
            }
        }
    }

    /// Advancing and retreating never leave the valid range, and `advance` agrees with `upcoming`.
    @Test("advance returns exactly what upcoming predicted", arguments: propertySeeds)
    func upcomingPredictsAdvance(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let queue = PlaybackQueue()
        queue.replace(with: refs(Array(0 ..< Int.random(in: 1 ... 8, using: &rng))),
                      startIndex: Int.random(in: 0 ... 7, using: &rng))
        queue.mode = [.off, .repeatAll, .repeatOne].randomElement(using: &rng)!

        for _ in 0 ..< 30 {
            let predicted = queue.upcoming
            let returned = queue.advance()
            #expect(returned == predicted)
            #expect(queue.canSkipForward == (queue.mode != .off || (queue.position ?? 0) + 1 < queue.count))
        }
    }

    /// Cycling the mode, with distinct refs and no removals, is a permutation: nothing is lost,
    /// nothing is invented, and the playing track is the same track.
    @Test("mode changes conserve the entries and the current track", arguments: propertySeeds)
    func modeChangesConserveEntries(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let queue = PlaybackQueue()
        let count = Int.random(in: 1 ... 9, using: &rng)
        queue.replace(with: refs(Array(0 ..< count)), startIndex: Int.random(in: 0 ..< count, using: &rng))
        let original = Set(ids(queue.entries))

        for _ in 0 ..< 12 {
            let playing = queue.current
            queue.mode = PlaybackMode.allCases.randomElement(using: &rng)!
            #expect(Set(ids(queue.entries)) == original, "seed \(seed)")
            #expect(queue.entries.count == count, "seed \(seed)")
            #expect(queue.current == playing, "seed \(seed)")
        }
    }

    // MARK: Past bugs

    /// "Shuffling the whole list and then hunting for the tapped track is the bug users notice."
    @Test("shuffled replace plays the tapped track first", arguments: propertySeeds)
    func shuffledReplaceLeadsWithChosen(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let count = Int.random(in: 1 ... 12, using: &rng)
        let tapped = Int.random(in: 0 ..< count, using: &rng)
        let queue = PlaybackQueue()
        queue.replace(with: refs(Array(0 ..< count)), startIndex: tapped, shuffled: true)

        #expect(queue.current == ref(tapped))
        #expect(queue.position == 0)
        #expect(Set(ids(queue.entries)) == Set(ids(refs(Array(0 ..< count)))))
        #expect(queue.entries.count == count)
    }

    /// "Shuffling the played history in with it put already-heard tracks back in front of the user."
    @Test("enabling shuffle leaves history and the current track in place", arguments: propertySeeds)
    func shuffleKeepsHistory(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let count = Int.random(in: 1 ... 12, using: &rng)
        let start = Int.random(in: 0 ..< count, using: &rng)
        let queue = PlaybackQueue()
        queue.replace(with: refs(Array(0 ..< count)), startIndex: start)
        let before = queue.entries

        queue.mode = .shuffle

        #expect(Array(queue.entries[...start]) == Array(before[...start]), "history + current must not move")
        #expect(Set(ids(Array(queue.entries[(start + 1)...]))) == Set(ids(Array(before[(start + 1)...]))))
        #expect(queue.position == start)
    }

    /// `move` documents that the playing entry does not move and `position` follows the same track.
    @Test("move keeps position on the same track", arguments: propertySeeds)
    func moveKeepsCurrent(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let count = Int.random(in: 2 ... 10, using: &rng)
        let queue = PlaybackQueue()
        queue.replace(with: refs(Array(0 ..< count)), startIndex: Int.random(in: 0 ..< count, using: &rng))
        let playing = queue.current

        queue.move(from: Int.random(in: 0 ..< count, using: &rng), to: Int.random(in: 0 ... count, using: &rng))

        #expect(queue.current == playing)
        #expect(queue.count == count)
        #expect(Set(ids(queue.entries)).count == count)
    }

    /// `remove` "keeps position pointing at the same track" unless the playing entry itself went.
    @Test("remove keeps position on the same track", arguments: propertySeeds)
    func removeKeepsCurrent(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let count = Int.random(in: 2 ... 10, using: &rng)
        let queue = PlaybackQueue()
        queue.replace(with: refs(Array(0 ..< count)), startIndex: Int.random(in: 0 ..< count, using: &rng))
        let playing = queue.current
        let victim = Int.random(in: 0 ..< count, using: &rng)
        let victimRef = queue.entries[victim]

        queue.remove(at: victim)

        #expect(queue.count == count - 1)
        if victimRef != playing { #expect(queue.current == playing) }
    }

    /// `appendUnique` promises: no two entries share a `songKey`, and what it returns is exactly
    /// what it added.
    @Test("appendUnique never admits a duplicate song", arguments: propertySeeds)
    func appendUniqueDedupes(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let queue = PlaybackQueue()
        for _ in 0 ..< 6 {
            // Few distinct titles so collisions are common; ids always differ, like radio pages do.
            let page = (0 ..< Int.random(in: 0 ... 6, using: &rng)).map { _ in
                PlayableRef(
                    songID: nil, sourceID: ["a", "b"].randomElement(using: &rng)!,
                    sourceTrackID: "\(UInt32.random(in: 0 ... .max, using: &rng))",
                    title: ["Yellow", "Yellow (Remastered)", "Clocks", "Coldplay - Clocks"].randomElement(using: &rng)!,
                    artist: ["Coldplay", "Coldplay, Rihanna", "Other"].randomElement(using: &rng)!
                )
            }
            let before = queue.count
            let added = queue.appendUnique(page)
            #expect(queue.count == before + added.count)
        }
        let keys = queue.entries.map(PlaybackQueue.songKey)
        #expect(Set(keys).count == keys.count, "seed \(seed): duplicate songKey in queue")
    }
}

// MARK: - Counterexamples found by the properties above

@MainActor
@Suite("PlaybackQueue counterexamples (known issues, behaviour left unchanged)")
struct PlaybackQueueCounterexamples {
    /// COUNTEREXAMPLE: `replace(with:shuffled: true)` stores `unshuffled = refs`, then sets
    /// `mode = .shuffle`; the `didSet` observer runs `modeChanged(from: .off)`, which overwrites
    /// `unshuffled` with the already-shuffled `entries`. Turning shuffle off afterwards therefore
    /// cannot restore the original order.
    @Test("shuffle-on-replace then shuffle-off restores the original order")
    func shuffledReplaceThenOff() {
        withKnownIssue("unshuffled is overwritten by modeChanged during replace(shuffled:)") {
            // 40 distinct tracks: the chance a random shuffle equals the original is negligible.
            let original = refs(Array(0 ..< 40))
            let queue = PlaybackQueue()
            queue.replace(with: original, startIndex: 0, shuffled: true)
            queue.mode = .off
            #expect(ids(queue.entries) == ids(original))
        }
    }
}
