//
//  AudioCacheTests.swift
//  PlaybackCoreTests
//

import Foundation
import os
@testable import PlaybackCore
import ProviderSDK
import Testing

/// A fake googlevideo: serves `StubServer.file` in ranges and counts the requests.
final class StubServer: URLProtocol {
    nonisolated(unsafe) static var file = Data()
    static let hits = OSAllocatedUnfairLock(initialState: 0)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        Self.hits.withLock { $0 += 1 }
        let file = Self.file
        // "bytes=a-b"
        let range = request.value(forHTTPHeaderField: "Range")!.dropFirst(6).split(separator: "-").map { Int($0)! }
        let end = min(range[1], file.count - 1)
        let response = HTTPURLResponse(url: request.url!, statusCode: 206, httpVersion: nil, headerFields: [
            "Content-Range": "bytes \(range[0])-\(end)/\(file.count)",
        ])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: file.subdata(in: range[0] ..< end + 1))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Suite(.serialized)
struct AudioCacheTests {
    let chunk = 1024 * 1024
    let stream = SourceStream(
        url: URL(string: "https://rr1.googlevideo.com/videoplayback?itag=140&c=VISIONOS")!,
        kind: .direct, mimeType: "audio/mp4", expiresAt: nil, isCacheable: true, headers: ["User-Agent": "test"],
        durationSeconds: nil
    )

    func makeStore() -> AudioCacheStore {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubServer.self]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return AudioCacheStore(directory: dir, session: URLSession(configuration: config))
    }

    init() {
        // 2.5 chunks of known bytes.
        StubServer.file = Data((0 ..< (chunk * 5 / 2)).map { UInt8($0 % 251) })
        StubServer.hits.withLock { $0 = 0 }
    }

    @Test func keySeparatesRenditionsAndSkipsUncacheable() {
        #expect(AudioCache.key(sourceID: "youtube_music", trackID: "abc", stream: stream) == "youtube_music|abc#140")
        let hls = SourceStream(url: URL(string: "https://x/a.m3u8")!, kind: .hls, mimeType: nil, expiresAt: nil,
                               isCacheable: true, headers: [:], durationSeconds: nil)
        #expect(AudioCache.key(sourceID: "s", trackID: "t", stream: hls) == nil)
        let single = SourceStream(url: stream.url, kind: .direct, mimeType: nil, expiresAt: nil, isCacheable: false,
                                  headers: [:], durationSeconds: nil)
        #expect(AudioCache.key(sourceID: "s", trackID: "t", stream: single) == nil)
    }

    @Test func chunkSizeFollowsClient() {
        #expect(AudioCacheStore.chunkSize(for: stream.url) == 1024 * 1024)
        #expect(AudioCacheStore.chunkSize(for: URL(string: "https://g/v?c=ANDROID_VR")!) == 512 * 1024)
    }

    @Test func fetchedChunksAreServedFromDiskAfterwards() async throws {
        let store = makeStore()
        let key = "s|t#140"
        let meta = try await store.meta(for: key, stream: stream)
        #expect(meta.total == Int64(StubServer.file.count))
        #expect(meta.contentType == "public.mpeg-4-audio")
        for index in 0 ..< 3 {
            let data = try await store.chunk(Int64(index), key: key, stream: stream)
            #expect(data == StubServer.file.subdata(in: index * chunk ..< min((index + 1) * chunk, StubServer.file.count)))
        }
        let fetched = StubServer.hits.withLock { $0 }
        #expect(fetched == 3)
        #expect(store.peek(key) == "hit")

        // A fresh store on the same directory: everything from disk, no network.
        let reopened = AudioCacheStore(directory: store.directory, session: URLSession(configuration: .ephemeral))
        _ = try await reopened.meta(for: key, stream: stream)
        let last = try await reopened.chunk(2, key: key, stream: stream)
        #expect(last.count == chunk / 2)
        #expect(StubServer.hits.withLock { $0 } == fetched)
    }

    @Test func concurrentReadersShareOneFetch() async throws {
        let store = makeStore()
        let key = "s|t#140"
        _ = try await store.meta(for: key, stream: stream)
        async let a = store.chunk(1, key: key, stream: stream)
        async let b = store.chunk(1, key: key, stream: stream)
        let (first, second) = try await (a, b)
        #expect(first == second)
        #expect(StubServer.hits.withLock { $0 } == 2) // chunk 0 for the meta, chunk 1 once
    }

    @Test func aChunkPastThePrefixIsServedButNotKept() async throws {
        let store = makeStore()
        let key = "s|t#140"
        _ = try await store.meta(for: key, stream: stream)
        _ = try await store.chunk(2, key: key, stream: stream) // a seek past chunk 1
        #expect(store.peek(key) == "partial 40%")
    }

    @Test func evictionDropsLeastRecentlyUsedButNotProtected() async throws {
        let store = makeStore()
        for name in ["a", "b", "c"] {
            _ = try await store.meta(for: "s|\(name)#140", stream: stream)
            try await Task.sleep(for: .milliseconds(20))
        }
        // Three 1 MB prefixes; room for two. "a" is oldest but protected, so "b" goes.
        await store.evict(toFit: 2 * Int64(chunk) + 4096, protecting: ["s|a#140"])
        #expect(store.peek("s|a#140") != "miss")
        #expect(store.peek("s|b#140") == "miss")
        #expect(store.peek("s|c#140") != "miss")
    }
}

struct FragmentedMP4Tests {
    func box(_ type: String, _ payload: [UInt8]) -> [UInt8] {
        let size = UInt32(payload.count + 8)
        return [UInt8(size >> 24), UInt8(size >> 16 & 0xFF), UInt8(size >> 8 & 0xFF), UInt8(size & 0xFF)] + Array(type.utf8) + payload
    }

    /// ftyp + moov(mvhd v0, mvex, trak(tkhd v1, mdia(mdhd v0))) + a fragment, durations all 0xAA.
    func header(fragmented: Bool = true) -> Data {
        let d4 = [UInt8](repeating: 0xAA, count: 4), d8 = [UInt8](repeating: 0xAA, count: 8)
        let mvhd = box("mvhd", [0, 0, 0, 0] + [UInt8](repeating: 0, count: 12) + d4 + [UInt8](repeating: 1, count: 80))
        let tkhd = box("tkhd", [1, 0, 0, 3] + [UInt8](repeating: 0, count: 24) + d8 + [UInt8](repeating: 1, count: 60))
        let mdhd = box("mdhd", [0, 0, 0, 0] + [UInt8](repeating: 0, count: 12) + d4 + [0x55, 0xC4, 0, 0])
        let moov = box("moov", mvhd + (fragmented ? box("mvex", [0, 0, 0, 0]) : []) + box("trak", tkhd + box("mdia", mdhd)))
        return Data(box("ftyp", Array("dash".utf8)) + moov + box("moof", [1, 2, 3, 4]))
    }

    @Test func zeroesTheThreeDurationsAndNothingElse() {
        var data = header()
        let original = data
        #expect(FragmentedMP4.zeroDeclaredDurations(&data) == 3)
        #expect(data.count == original.count)
        let changed = zip(data, original).enumerated().filter { $0.element.0 != $0.element.1 }.map(\.offset)
        #expect(changed.count == 4 + 8 + 4)
        #expect(changed.allSatisfy { data[$0] == 0 })
    }

    @Test func leavesUnfragmentedAndTruncatedFilesAlone() {
        var plain = header(fragmented: false)
        #expect(FragmentedMP4.zeroDeclaredDurations(&plain) == 0)
        var cut = header().prefix(40)
        #expect(FragmentedMP4.zeroDeclaredDurations(&cut) == 0)
    }
}
