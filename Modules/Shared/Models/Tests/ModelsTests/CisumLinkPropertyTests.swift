//
//  CisumLinkPropertyTests.swift
//  ModelsTests
//
//  Share links cross a trust boundary in both directions: whatever the app builds must parse back to
//  the same entity, and whatever arrives (any URL, any `data` blob) must be rejected or parsed,
//  never crash and never exceed the stated caps.
//

import Foundation
@testable import Models
import Testing

private let chars: [Character] = Array("abcXYZ019 &=?#%+/\\:;,'\"<>@!$*()[]{}|^~`é夜🎵\n\t.-_")

private func text(_ rng: inout SeededGenerator, min: Int = 1) -> String {
    String((0 ..< Int.random(in: min ... 24, using: &rng)).map { _ in chars.randomElement(using: &rng)! })
}

private func song(_ rng: inout SeededGenerator) -> SharedSong {
    SharedSong(
        provider: MediaProvider.allCases.randomElement(using: &rng)!,
        id: text(&rng),
        title: text(&rng),
        artist: Bool.random(using: &rng) ? "" : text(&rng),
        album: Bool.random(using: &rng) ? nil : text(&rng),
        artworkURL: Bool.random(using: &rng) ? URL(string: "https://img.example/\(UInt16.random(in: 0 ... .max, using: &rng)).jpg") : nil,
        durationSeconds: Bool.random(using: &rng) ? Double(Int.random(in: 1 ... 20000, using: &rng)) / 4 : nil,
        isExplicit: Bool.random(using: &rng),
        isrc: Bool.random(using: &rng) ? "US\(UInt32.random(in: 0 ... .max, using: &rng))" : nil
    )
}

private func expectRoundTrip(_ link: CisumLink, _ note: String) {
    guard let custom = link.url(), let web = link.webURL() else {
        Issue.record("no URL built \(note)")
        return
    }
    #expect(CisumLink.parse(custom) == link, "cisum:// \(note)")
    #expect(CisumLink.parse(web) == link, "https \(note)")
}

@Suite("CisumLink properties")
struct CisumLinkPropertyTests {
    @Test("a song with hostile text round-trips through both link forms", arguments: propertySeeds)
    func songRoundTrip(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        for _ in 0 ..< 10 {
            let s = song(&rng)
            expectRoundTrip(.song(s), "seed \(seed) \(s)")
        }
    }

    @Test("artists, albums, imported and short playlists round-trip", arguments: propertySeeds)
    func otherEntitiesRoundTrip(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let provider = MediaProvider.allCases.randomElement(using: &rng)!
        expectRoundTrip(.artist(SharedArtist(provider: provider, id: text(&rng), name: text(&rng))), "artist \(seed)")
        expectRoundTrip(.album(SharedAlbum(provider: provider, id: text(&rng), name: text(&rng))), "album \(seed)")
        expectRoundTrip(.playlist(.imported(provider: provider, sourceID: text(&rng), name: Bool.random(using: &rng) ? nil : text(&rng))), "imported \(seed)")
        expectRoundTrip(.playlist(.shortened(id: text(&rng), name: Bool.random(using: &rng) ? nil : text(&rng), author: nil)), "short \(seed)")
    }

    @Test("an embedded playlist keeps its tracks and their order", arguments: propertySeeds)
    func embeddedRoundTrip(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let tracks = (0 ..< Int.random(in: 0 ... 40, using: &rng)).map { _ in song(&rng) }
        let link = CisumLink.playlist(.embedded(name: text(&rng), author: nil, sharedBy: nil, tracks: tracks))
        expectRoundTrip(link, "embedded \(seed) n=\(tracks.count)")
    }

    /// Untrusted input: any URL on the cisum scheme or the web host is parsed or refused, never a crash,
    /// and a parse result never carries a non-http(s) artwork URL.
    @Test("arbitrary links never crash and never smuggle a non-http artwork", arguments: propertySeeds)
    func garbageIsSafe(seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let hosts = ["song", "playlist", "artist", "album", "nope", ""]
        let keys = ["provider", "id", "title", "artist", "name", "art", "data", "dur", "explicit", "album"]
        for _ in 0 ..< 20 {
            var query = (0 ..< Int.random(in: 0 ... 6, using: &rng)).map { _ in
                "\(keys.randomElement(using: &rng)!)=\(Bool.random(using: &rng) ? text(&rng, min: 0).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" : ["youtube", "javascript:alert(1)", "file:///etc/passwd", "!!!", "nan"].randomElement(using: &rng)!)"
            }.joined(separator: "&")
            if query.isEmpty { query = "x=1" }
            for base in ["cisum://\(hosts.randomElement(using: &rng)!)", "https://www.cisum.studio/\(hosts.randomElement(using: &rng)!)"] {
                guard let url = URL(string: "\(base)?\(query)") else { continue }
                let link = CisumLink.parse(url)
                var artworks: [URL?] = []
                switch link {
                case let .song(s): artworks = [s.artworkURL]
                case let .artist(a): artworks = [a.artworkURL]
                case let .album(a): artworks = [a.artworkURL]
                case let .playlist(.embedded(_, _, _, tracks)): artworks = tracks.map(\.artworkURL)
                default: break
                }
                for art in artworks.compactMap({ $0 }) {
                    #expect(["http", "https"].contains(art.scheme?.lowercased() ?? ""), "\(url)")
                }
            }
        }
    }

    /// Trust-boundary caps: more than 500 tracks, or a `data` blob over 64K characters, is refused.
    @Test("embedded-playlist caps hold")
    func caps() throws {
        let many = (0 ..< 501).map { SharedSong(provider: .youtube, id: "id\($0)", title: "t", artist: "a") }
        let over = try #require(CisumLink.playlist(.embedded(name: "n", author: nil, sharedBy: nil, tracks: many)).url())
        #expect(CisumLink.parse(over) == nil, "501 tracks must be refused")

        let huge = try #require(URL(string: "cisum://playlist?name=n&data=" + String(repeating: "A", count: 64 * 1024 + 1)))
        #expect(CisumLink.parse(huge) == nil)
    }

    /// COUNTEREXAMPLE: `url()` builds a link for a song with an empty title, but `parseSong` requires a
    /// non-empty title, so the recipient gets nothing. `SharedSong` does not stop it being constructed.
    @Test("a song with an empty title can be shared")
    func emptyTitle() {
        let link = CisumLink.song(SharedSong(provider: .youtube, id: "v", title: "", artist: "a"))
        withKnownIssue("parseSong rejects an empty title the builder happily emits") {
            #expect(link.url().flatMap(CisumLink.parse) == link)
        }
    }
}
