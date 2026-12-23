@testable import HomeCore
import Models
import PlaybackCore
import Testing

@MainActor
struct ListenerPicksTests {
    private func play(_ title: String, _ artist: String) -> PlayableRef {
        PlayableRef(songID: nil, sourceID: "youtube_music", sourceTrackID: title, title: title, artist: artist)
    }

    @Test func seedsLeadWithTheNewestPlayAndNeverRepeatAnArtist() {
        let plays = [play("a", "One"), play("b", "One"), play("c", "Two"), play("d", "Three")]
        let seeds = ListenerPicks.seeds(from: plays, excluding: [], startingWithNewest: true)
        #expect(seeds.first?.title == "a")
        #expect(Set(seeds.map(\.artist)) == ["One", "Two", "Three"])
        #expect(seeds.count == 3)
    }

    @Test func usedSeedsAreNotPickedAgain() {
        let plays = [play("a", "One"), play("c", "Two")]
        let used = Set(plays.map(PlaybackQueue.songKey))
        #expect(ListenerPicks.seeds(from: plays, excluding: used, startingWithNewest: false).isEmpty)
    }

    @Test func rowsTakeTurns() {
        #expect(ListenerPicks.interleave([[1, 4], [2], [3, 5]]) == [1, 2, 3, 4, 5])
    }
}
