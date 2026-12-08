import Foundation
import Testing

/// Source-level audit of SwiftUI environment injection.
///
/// `@Environment(Type.self)` (the non-optional Observation form) *traps* when no ancestor injected
/// a `Type`. The crash only shows when the reading view is first built, so one forgotten
/// `.environment(...)` in a rarely opened screen ships green and kills the app in the field. That
/// is exactly how `ProfileView` once required a `LastFMSettings` that `ProfileModule.profileView`
/// never injected.
///
/// Every root in the app (tabs, pushed pages, both player windows, the overlay window, the macOS
/// Settings scene) is wrapped by `cisumModule.applyEnvironment(to:)`, a single `CisumEnvironment`
/// modifier. So the audit is: a type read non-optionally must either be injected by
/// `CisumEnvironment`, or be a declared module-scoped type that is read only inside the module
/// that injects it.
@Suite("Environment injection audit")
struct EnvironmentInjectionAuditTests {
    // MARK: Types that are provided by a narrower root, and where they may be read

    /// type -> directory prefixes (relative to the repo) that are allowed to read it, and the file
    /// that must inject it. Adding a type here is a conscious decision, not a way to silence the test.
    private static let scoped: [String: (readers: [String], provider: String)] = [
        "UniversalOverlayProperties": (
            ["Modules/Shared/Aesthetics/"],
            "Modules/Shared/Aesthetics/Sources/Aesthetics/UI/Overlays/UniversalOverlay.swift"
        ),
        "PrefetchSettings": (["Modules/Features/Profile/"], "Modules/Features/Profile/Sources/Profile/ProfileModule.swift"),
        "NetworkPathMonitor": (["Modules/Features/Profile/"], "Modules/Features/Profile/Sources/Profile/ProfileModule.swift"),
        "PlaybackControlSettings": (["Modules/Features/Profile/"], "Modules/Features/Profile/Sources/Profile/ProfileModule.swift"),
    ]

    // MARK: Source model

    private struct Source {
        let path: String // relative to repo root
        let text: String
    }

    private static let repoRoot: URL = {
        // <root>/Modules/Shared/Models/Tests/ModelsTests/<this file>
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { url.deleteLastPathComponent() }
        return url
    }()

    private static let sources: [Source] = {
        let fm = FileManager.default
        var out: [Source] = []
        for top in ["Modules", "iOS", "macOS"] {
            let base = repoRoot.appendingPathComponent(top)
            guard let e = fm.enumerator(at: base, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in e where url.pathExtension == "swift" {
                let rel = String(url.path.dropFirst(repoRoot.path.count + 1))
                if rel.contains("/Tests/") || rel.contains("/.build/") { continue }
                if let text = try? String(contentsOf: url, encoding: .utf8) { out.append(Source(path: rel, text: text)) }
            }
        }
        return out
    }()

    private static func matches(_ pattern: String, in text: String) -> [[String]] {
        let re = try! NSRegularExpression(pattern: pattern) // swiftlint:disable:this force_try
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { i in
                m.range(at: i).location == NSNotFound ? "" : ns.substring(with: m.range(at: i))
            }
        }
    }

    /// Non-optional reads: `@Environment(Foo.self) ... var x`.
    private static func reads() -> [(type: String, file: String)] {
        sources.flatMap { s in
            matches(#"@Environment\((\w+)\.self\)"#, in: s.text).map { ($0[1], s.path) }
        }
    }

    /// Types injected by `.environment(expr)` in `text`, resolved from the expression's last
    /// identifier to its declared type (over-approximate: every declaration of that name counts).
    private static func injectedTypes(in text: String) -> Set<String> {
        var result = Set<String>()
        for m in matches(#"\.environment\(([^\\)][^)]*)\)"#, in: text) {
            let expr = m[1].trimmingCharacters(in: .whitespaces)
            if let t = matches(#"^(\w+)\.shared$"#, in: expr).first?[1] { result.insert(t); continue }
            if let t = matches(#"^([A-Z]\w*)\("#, in: expr).first?[1] { result.insert(t); continue }
            guard let ident = expr.split(separator: ".").last.map(String.init), ident.first?.isLowercase == true else { continue }
            for s in sources {
                for d in matches(#"\b(?:let|var)\s+"# + ident + #"\s*:\s*(?:any\s+)?([A-Z]\w*)"#, in: s.text) {
                    result.insert(d[1])
                }
                // `@State private var properties = UniversalOverlayProperties()` has no annotation.
                for d in matches(#"\b(?:let|var)\s+"# + ident + #"\s*=\s*([A-Z]\w*)\("#, in: s.text) {
                    result.insert(d[1])
                }
            }
        }
        return result
    }

    private static func cisumEnvironmentBody() -> String {
        guard let core = sources.first(where: { $0.path.hasSuffix("Core/Sources/Core/Module.swift") }),
              let r = core.text.range(of: "struct CisumEnvironment")
        else { return "" }
        return String(core.text[r.lowerBound...])
    }

    // MARK: Tests

    @Test("the audit sees the app's sources")
    func scannerIsNotVacuous() {
        #expect(Self.sources.count > 200)
        #expect(Self.reads().count > 30)
        #expect(Self.cisumEnvironmentBody().contains(".environment("))
        #expect(Self.injectedTypes(in: Self.cisumEnvironmentBody()).contains("PlayerViewModel"))
    }

    @Test("every non-optional @Environment(Type.self) type is injected by CisumEnvironment or is module-scoped")
    func everyReadHasAProvider() {
        let appWide = Self.injectedTypes(in: Self.cisumEnvironmentBody())
        var problems: [String] = []
        for (type, file) in Self.reads() {
            if appWide.contains(type) { continue }
            if let scope = Self.scoped[type] {
                if !scope.readers.contains(where: { file.hasPrefix($0) }) {
                    problems.append("\(type) is module-scoped but read outside \(scope.readers): \(file)")
                }
                continue
            }
            problems.append("\(type) read in \(file) has no provider: add it to CisumEnvironment, or to `scoped` if one module owns it")
        }
        #expect(problems.isEmpty, Comment(rawValue: problems.sorted().joined(separator: "\n")))
    }

    @Test("module-scoped types are really injected by their provider")
    func scopedProvidersInject() {
        for (type, scope) in Self.scoped {
            let provider = Self.sources.first { $0.path == scope.provider }
            #expect(provider != nil, "missing provider file for \(type)")
            let injected = Self.injectedTypes(in: provider?.text ?? "")
            #expect(injected.contains(type), "\(scope.provider) no longer injects \(type)")
        }
    }

    @Test("a module's own views and settings are both wrapped with the module's injection")
    func profileModuleInjectsForBothEntryPoints() throws {
        let module = try #require(Self.sources.first { $0.path.hasSuffix("Profile/ProfileModule.swift") })
        // profileView and settingsView are separate roots; each must carry the module-owned types
        // (this is the shape of the old LastFMSettings miss).
        let injections = Self.matches(#"\.environment\((\w+)\)"#, in: module.text).count
        #expect(injections >= 8, "ProfileModule should inject its four objects on both views; found \(injections) injections")
    }

    @Test("force-unwrapped optional environment entries are injected by CisumEnvironment")
    func forceUnwrappedKeysAreInjected() {
        let body = Self.cisumEnvironmentBody()
        var seen = Set<String>()
        for s in Self.sources {
            for m in Self.matches(#"@Environment\(\\\.(\w+)\)\s+(?:private\s+)?var\s+(\w+)"#, in: s.text) {
                let key = m[1], local = m[2]
                guard s.text.contains("\(local)!") else { continue }
                seen.insert(key)
                #expect(body.contains(".environment(\\.\(key),"), "\\.\(key) is force-unwrapped in \(s.path) but CisumEnvironment never sets it")
            }
        }
        #expect(!seen.isEmpty)
    }
}
