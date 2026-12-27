//
//  SongBroadcasterTests.swift
//  PlaybackCoreTests
//

import Foundation
@testable import PlaybackCore
import Synchronization
import Testing

@Suite("Song endpoints")
@MainActor
struct SongBroadcasterTests {
    /// Answers requests and remembers them.
    @available(macOS 15, iOS 18, *)
    private final class Server: Sendable {
        let requests = Mutex<[URLRequest]>([])
        let answer: @Sendable (URLRequest) -> (String, Int)
        init(_ answer: @escaping @Sendable (URLRequest) -> (String, Int) = { _ in ("", 200) }) { self.answer = answer }
        var transport: SongBroadcaster.Transport {
            { request in
                self.requests.withLock { $0.append(request) }
                let (body, code) = self.answer(request)
                return (Data(body.utf8), code)
            }
        }

        func bodies() throws -> [[String: Any]] {
            try requests.withLock { $0 }.map { try #require(JSONSerialization.jsonObject(with: $0.httpBody ?? Data()) as? [String: Any]) }
        }
    }

    private let discord = "https://discord.com/api/webhooks/1/secret"

    private func song(_ title: String, _ event: SongUpdate.Event = .playing, at position: Double = 0) -> SongUpdate {
        SongUpdate(event: event, title: title, artist: "Someone", duration: 200, position: position)
    }

    private func wait(until done: () -> Bool) async throws {
        for _ in 0 ..< 200 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(done())
    }

    @Test("only full https addresses", arguments: [
        ("https://example.com/song", true), ("example.com/song", true), ("  https://a.b.co  ", true),
        ("http://example.com", false), ("ftp://example.com", false), ("song", false), ("", false),
        ("https://user:pass@example.com", false), ("file:///etc/hosts", false),
    ])
    func addresses(text: String, isValid: Bool) {
        #expect((SongEndpoint(address: text) != nil) == isValid)
    }

    @Test("Discord is told apart from lookalikes")
    func discordAddress() throws {
        #expect(try #require(SongEndpoint(address: discord)).isDiscord)
        #expect(try #require(SongEndpoint(address: "https://ptb.discord.com/api/webhooks/1/x")).isDiscord)
        #expect(try !#require(SongEndpoint(address: "https://notdiscord.com/api/webhooks/1/x")).isDiscord)
    }

    @Test("an update carries the song and key, and no file path")
    func payload() throws {
        let endpoint = try #require(SongEndpoint(address: "https://example.com/song", key: " abc "))
        let update = SongUpdate(event: .paused, title: "T", artist: "A", artworkURL: URL(filePath: "/private/cover.jpg"), duration: 10, position: 4)
        let request = try endpoint.request(for: update)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer abc")
        let body = try #require(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
        #expect(Set(body.keys) == ["event", "title", "artist", "duration", "position"])
        #expect(try String(decoding: endpoint.request(for: .stopped).httpBody ?? Data(), as: UTF8.self) == #"{"event":"stopped"}"#)
    }

    @Test("a tick is not news, but a seek, a pause and a new song are")
    func news() {
        let start = song("A", at: 10)
        #expect(start.covers(song("A", at: 40), after: 30))
        #expect(!start.covers(song("A", at: 90), after: 30))
        #expect(!start.covers(song("A", .paused, at: 40), after: 30))
        #expect(!start.covers(song("B", at: 40), after: 30))
        #expect(song("A", .paused, at: 10).covers(song("A", .paused, at: 10), after: 900))
    }

    @Test("skipping through songs sends only the last")
    @available(macOS 15, iOS 18, *)
    func burst() async throws {
        let server = Server()
        let endpoint = try #require(SongEndpoint(address: "https://example.com"))
        let broadcaster = SongBroadcaster(endpoints: [endpoint], settle: .milliseconds(50), transport: server.transport) { _ in }
        for title in ["A", "B", "C"] { broadcaster.update(song(title)) }
        try await wait { broadcaster.status[endpoint.id] == .ok }
        #expect(try server.bodies().map { $0["title"] as? String } == ["C"])
    }

    @Test("Discord keeps one message, and makes a new one if it was deleted")
    @available(macOS 15, iOS 18, *)
    func discordMessage() async throws {
        let server = Server { request in
            if request.httpMethod == "PATCH" { return request.url!.path().hasSuffix("/7") ? ("{}", 404) : ("{}", 200) }
            return (#"{"id":"8"}"#, 200)
        }
        var endpoint = try #require(SongEndpoint(address: discord))
        endpoint.messageID = "7"
        var saved: [SongEndpoint] = []
        let broadcaster = SongBroadcaster(endpoints: [endpoint], settle: .zero, transport: server.transport) { saved = $0 }
        broadcaster.update(song("@everyone"))
        try await wait { saved.first?.messageID == "8" }
        broadcaster.update(song("B"))
        try await wait { server.requests.withLock { $0.count } == 3 }
        #expect(server.requests.withLock { $0.map(\.httpMethod) } == ["PATCH", "POST", "PATCH"])
        #expect(server.requests.withLock { $0[1].url?.query() } == "wait=true")
        for body in try server.bodies() { #expect((body["allowed_mentions"] as? [String: [String]]) == ["parse": []]) }
    }

    @Test("off sends nothing; turning off or removing clears the address")
    @available(macOS 15, iOS 18, *)
    func off() async throws {
        let server = Server()
        let endpoint = try #require(SongEndpoint(address: "https://example.com"))
        let broadcaster = SongBroadcaster(endpoints: [endpoint], settle: .zero, transport: server.transport) { _ in }
        broadcaster.setOn(false, for: endpoint.id)
        try await wait { server.requests.withLock { $0.count } == 1 }
        broadcaster.update(song("Secret"))
        try await Task.sleep(for: .milliseconds(60))
        broadcaster.setOn(true, for: endpoint.id)
        try await wait { broadcaster.status[endpoint.id] == .ok }
        broadcaster.remove(endpoint.id)
        try await wait { server.requests.withLock { $0.count } == 3 }
        #expect(try server.bodies().map { $0["event"] as? String } == ["stopped", "playing", "stopped"])
        #expect(broadcaster.endpoints.isEmpty)
    }

    @Test("failures say what happened")
    @available(macOS 15, iOS 18, *)
    func failures() async throws {
        let server = Server { _ in ("", 401) }
        let broadcaster = SongBroadcaster(endpoints: [], settle: .zero, transport: server.transport) { _ in }
        let endpoint = try #require(SongEndpoint(address: "https://example.com"))
        broadcaster.add(endpoint)
        try await wait { broadcaster.status[endpoint.id] == .refused(401) }
        let dead = SongBroadcaster(endpoints: [], settle: .zero, transport: { _ in throw URLError(.cannotFindHost) }) { _ in }
        dead.add(endpoint)
        try await wait { dead.status[endpoint.id] == .unreachable }
    }

    /// Run by hand: SONG_ENDPOINT=http://localhost:5199/api/now-playing SONG_KEY=… swift test --filter live
    @Test("live", .enabled(if: ProcessInfo.processInfo.environment["SONG_ENDPOINT"] != nil))
    func live() async throws {
        let environment = ProcessInfo.processInfo.environment
        let endpoint = try SongEndpoint(url: #require(URL(string: environment["SONG_ENDPOINT"]!)), key: environment["SONG_KEY"] ?? "")
        let broadcaster = SongBroadcaster(endpoints: [endpoint]) { _ in }
        broadcaster.update(song("Sent by cisum", at: 5))
        try await wait { broadcaster.status[endpoint.id] == .ok }
    }
}
