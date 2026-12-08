//
//  NormalizeCapture.swift
//  ModelsTests
//
//  Opt-in golden capture and benchmark for the title normaliser and version classifier.
//    CISUM_GOLDEN_OUT=/path  write every output, one line each
//    CISUM_BENCH=1           print timings (use `swift test -c release -Xswiftc -enable-testing`)
//

import Foundation
@testable import Models
import Testing

@Suite("Normalizer capture + benchmark (opt-in)")
struct NormalizeCaptureTests {
    @Test("golden capture")
    func golden() throws {
        guard let path = ProcessInfo.processInfo.environment["CISUM_GOLDEN_OUT"] else { return }
        let enc = { (s: String) in String(decoding: (try? JSONEncoder().encode(s)) ?? Data(), as: UTF8.self) }
        let lines = TitleCorpus.all.map {
            "\(enc($0))\t\(enc(CanonicalSongReconciler.normalize($0)))\t\(VersionClassifier.infer(from: $0))"
        }
        try lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }

    @Test("benchmark")
    func benchmark() {
        guard ProcessInfo.processInfo.environment["CISUM_BENCH"] != nil else { return }
        let clock = ContinuousClock()
        let strings = TitleCorpus.titles
        var sink = 0
        func time(_ name: String, iterations: Int, _ body: () -> Void) {
            body()
            var samples: [Double] = []
            for _ in 0 ..< 5 {
                let start = clock.now
                for _ in 0 ..< iterations { body() }
                let d = clock.now - start
                samples.append((Double(d.components.seconds) * 1e6 + Double(d.components.attoseconds) / 1e12) / Double(iterations))
            }
            samples.sort()
            print("BENCH \(name): median \(String(format: "%.1f", samples[2])) us  min \(String(format: "%.1f", samples[0]))  max \(String(format: "%.1f", samples[4]))")
        }
        time("CanonicalSongReconciler.normalize x\(strings.count)", iterations: 100) {
            for s in strings { sink &+= CanonicalSongReconciler.normalize(s).count }
        }
        time("VersionClassifier.infer x\(strings.count)", iterations: 100) {
            for s in strings { sink &+= "\(VersionClassifier.infer(from: s))".count }
        }
        print("BENCH sink \(sink)")
    }
}
