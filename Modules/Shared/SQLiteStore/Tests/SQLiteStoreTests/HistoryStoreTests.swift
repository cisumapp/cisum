import Foundation
import Models
import SQLiteStore
import Testing

@Test func searchHistoryMergesAndRanks() async throws {
    let store = try SQLiteSearchHistoryStore(path: ":memory:")
    await store.recordSearch(query: "Daft Punk")
    await store.recordSearch(query: "  daft punk ")
    await store.recordSearch(query: "drake")
    await store.recordSearch(query: "   ")
    let all = await store.topCandidates(prefix: "", limit: 10)
    #expect(all.map(\.query) == ["  daft punk ", "drake"])
    #expect(all.first?.searchCount == 2)
    #expect(await store.topCandidates(prefix: "PUNK", limit: 10).count == 1)
    #expect(await store.topCandidates(prefix: "%", limit: 10).isEmpty)
    await store.removeSearch(query: "DRAKE")
    #expect(await store.topCandidates(prefix: "", limit: 10).count == 1)
}

@Test func listeningHistoryDedupesAndFilters() async throws {
    let store = try SQLiteListeningHistoryStore(path: ":memory:")
    func ref(_ id: String) -> PlayableRef {
        PlayableRef(songID: nil, sourceID: "youtube", sourceTrackID: id, title: id, artist: "A", artworkURL: nil, album: nil)
    }
    let t0 = Date(timeIntervalSince1970: 1000)
    await store.recordPlay(ref("a"), startedAt: t0, listenedSeconds: 120)
    await store.recordPlay(ref("b"), startedAt: t0.addingTimeInterval(10), listenedSeconds: 5)
    await store.recordPlay(ref("a"), startedAt: t0.addingTimeInterval(20), listenedSeconds: 60)
    #expect(await store.recentPlays(limit: 200, minimumSeconds: 30).map(\.sourceTrackID) == ["a"])
    #expect(await store.jumpBackIn().map(\.sourceTrackID) == ["a", "b"])
}
