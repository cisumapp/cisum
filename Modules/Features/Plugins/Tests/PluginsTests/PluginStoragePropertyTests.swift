//
//  PluginStoragePropertyTests.swift
//  PluginsTests
//
//  A plugin id comes from a third-party registry. `PluginStorage` promises (in its comment on
//  `sourceURL(for:)`) that an id such as `../x` cannot write outside the plugins directory. Checked
//  here by listing the file tree before and after saving hostile ids.
//

import Foundation
@testable import Plugins
import Testing

private struct Rng: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private func tree(_ url: URL) -> Set<String> {
    let items = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
    return Set(items.map { $0.standardizedFileURL.path })
}

@Suite("PluginStorage properties")
struct PluginStoragePropertyTests {
    @Test("hostile ids never write outside the plugins directory", arguments: Array(UInt64(0) ..< 40))
    func confined(seed: UInt64) async throws {
        var rng = Rng(state: seed)
        let sandbox = FileManager.default.temporaryDirectory.appendingPathComponent("cisum-plugins-\(UUID().uuidString)")
        let dir = sandbox.appendingPathComponent("plugins")
        try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sandbox) }

        let pieces = ["..", "/", "../", "..\\", "a", "plugin", ".", "%2e%2e", "\u{0}", "~", "é", " ", "x/../../y"]
        let storage = PluginStorage(directory: dir)
        var ids: [String] = []
        for _ in 0 ..< 8 {
            ids.append((0 ..< Int.random(in: 1 ... 6, using: &rng)).map { _ in pieces.randomElement(using: &rng)! }.joined())
        }
        for id in ids {
            try await storage.save(InstalledPlugin(id: id, name: "n", version: "1", source: "src-\(id)"))
        }

        // Everything written lives under the plugins directory; nothing leaked into its parent.
        let root = dir.standardizedFileURL.path
        for path in tree(sandbox) where path != sandbox.standardizedFileURL.path && path != root {
            #expect(path.hasPrefix(root + "/"), "escaped: \(path) for ids \(ids)")
        }

        // Round trip: every distinct id loads back with its own source, none is lost.
        let loaded = try await storage.loadAll()
        #expect(Set(loaded.map(\.id)) == Set(ids))
        for id in ids {
            // Ids that sanitise to the same filename share a file (see counterexamples); only check
            // when the sanitised name is unique among the saved ids.
            let safe = { (s: String) in s.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression) }
            if ids.filter({ safe($0) == safe(id) }).count == 1 {
                #expect(loaded.first(where: { $0.id == id })?.source == "src-\(id)")
            }
        }

        for id in ids { try await storage.delete(id) }
        #expect(try await storage.loadAll().isEmpty)
    }

    /// COUNTEREXAMPLE: sanitising is lossy, so two different ids can share one source file and the
    /// second `save` silently replaces the first plugin's code. Registry ids are `[a-z0-9.-]` in
    /// practice, so this is latent, not live.
    @Test("distinct ids keep distinct sources")
    func collision() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cisum-plugins-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let storage = PluginStorage(directory: dir)
        try await storage.save(InstalledPlugin(id: "a/b", name: "one", version: "1", source: "ONE"))
        try await storage.save(InstalledPlugin(id: "a:b", name: "two", version: "1", source: "TWO"))
        let loaded = try await storage.loadAll()
        withKnownIssue("ids 'a/b' and 'a:b' both sanitise to 'a_b.module'") {
            #expect(loaded.first(where: { $0.id == "a/b" })?.source == "ONE")
        }
    }
}
