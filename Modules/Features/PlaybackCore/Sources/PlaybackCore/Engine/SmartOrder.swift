//
//  SmartOrder.swift
//  PlaybackCore
//
//  Smart Reorder: puts a playlist in an order where neighbours mix well, by tempo and key.
//  Pure and deterministic, so it can be tested and run in milliseconds.
//

import Foundation

public enum SmartOrder {
    /// One cost unit per step round the Camelot wheel (a relative major/minor swap is also one).
    static let camelotWeight = 1.0
    /// Per percent of tempo difference after folding half and double time. 6% (the stretch limit) costs 3.
    static let tempoWeight = 0.5
    /// What a pair costs when either track has no tempo or no trusted key: a middling guess, so an
    /// unanalysed track is neither glued to nor kept away from anything.
    static let unknown = 3.0

    /// Wheel distance: steps round the 12 numbers, plus one when the letter differs.
    /// 8A→8B is 1, 8A→9A is 1, 8A→9B is 2.
    static func camelotDistance(_ a: MusicalKey, _ b: MusicalKey) -> Int {
        let gap = abs(a.camelotNumber - b.camelotNumber)
        return min(gap, 12 - gap) + (a.isMinor == b.isMinor ? 0 : 1)
    }

    /// Percent tempo difference (the same either way round, which 2-opt relies on), treating a
    /// tempo and its half or double as the same pulse.
    static func tempoDifference(_ a: Double, _ b: Double) -> Double {
        [1.0, 2.0, 0.5].map { r in let x = a / (b * r); return (max(x, 1 / x) - 1) * 100 }.min() ?? 0
    }

    public static func cost(_ a: TrackAnalysis?, _ b: TrackAnalysis?) -> Double {
        var total = 0.0
        if let ka = trustedKey(a), let kb = trustedKey(b) {
            total += camelotWeight * Double(camelotDistance(ka, kb))
        } else {
            total += unknown * camelotWeight
        }
        if let a, let b, a.bpm > 0, b.bpm > 0 {
            total += tempoWeight * tempoDifference(a.bpm, b.bpm)
        } else {
            total += unknown * tempoWeight
        }
        return total
    }

    private static func trustedKey(_ analysis: TrackAnalysis?) -> MusicalKey? {
        guard let key = analysis?.key, key.confidence >= TrackAnalysis.minimumKeyConfidence else { return nil }
        return key
    }

    public static func totalCost(of order: [Int], _ tracks: [TrackAnalysis?]) -> Double {
        zip(order, order.dropFirst()).reduce(0) { $0 + cost(tracks[$1.0], tracks[$1.1]) }
    }

    /// The indices of `tracks` in a better order: greedy nearest neighbour from every start, the
    /// cheapest path kept, then 2-opt until no reversal helps. Never worse than the order given;
    /// when nothing beats it, that order comes back.
    public static func order(_ tracks: [TrackAnalysis?]) -> [Int] {
        let n = tracks.count
        let original = Array(0 ..< n)
        guard n > 2 else { return original }
        var matrix = [Double](repeating: 0, count: n * n)
        for i in 0 ..< n { for j in 0 ..< n where i != j { matrix[i * n + j] = cost(tracks[i], tracks[j]) } }
        func total(_ path: [Int]) -> Double { zip(path, path.dropFirst()).reduce(0) { $0 + matrix[$1.0 * n + $1.1] } }

        var best = original, bestCost = total(original)
        for start in 0 ..< n {
            var path = [start], left = Set(original).subtracting([start])
            while let last = path.last, !left.isEmpty {
                // Lowest cost; the lowest index breaks ties, so the result does not depend on set order.
                let next = left.min { (matrix[last * n + $0], $0) < (matrix[last * n + $1], $1) }!
                path.append(next)
                left.remove(next)
            }
            improve(&path, matrix, n)
            let c = total(path)
            if c < bestCost - 1e-9 { best = path; bestCost = c }
        }
        return best
    }

    /// `items` arranged in the order of `keys`. A key that occurs twice takes its places in order;
    /// items whose key is not named go last, in their own order. Used by Smart Reorder and its undo,
    /// with a key that does not change when the order does.
    public static func arrange<T>(_ items: [T], by key: (T) -> String, toMatch keys: [String]) -> [T] {
        var places: [String: [Int]] = [:]
        for (place, name) in keys.enumerated() { places[name, default: []].append(place) }
        let ranked = items.enumerated().map { offset, item -> (place: Int, offset: Int, item: T) in
            let name = key(item)
            let place = places[name]?.isEmpty == false ? places[name]!.removeFirst() : keys.count
            return (place, offset, item)
        }
        return ranked.sorted { ($0.place, $0.offset) < ($1.place, $1.offset) }.map(\.item)
    }

    /// 2-opt on an open path: reverse any stretch (including a tail) whose reversal lowers the cost.
    private static func improve(_ path: inout [Int], _ m: [Double], _ n: Int) {
        let count = path.count
        var improved = true
        while improved {
            improved = false
            for i in 0 ..< count - 1 {
                for j in i + 1 ..< count {
                    // Edges touching the stretch path[i...j]: before it (if any) and after it (if any).
                    var delta = 0.0
                    if i > 0 { delta += m[path[i - 1] * n + path[j]] - m[path[i - 1] * n + path[i]] }
                    if j < count - 1 { delta += m[path[i] * n + path[j + 1]] - m[path[j] * n + path[j + 1]] }
                    // The inside edges are reversed, which costs the same only when the matrix is symmetric.
                    if delta < -1e-9 {
                        path[i ... j].reverse()
                        improved = true
                    }
                }
            }
        }
    }
}
