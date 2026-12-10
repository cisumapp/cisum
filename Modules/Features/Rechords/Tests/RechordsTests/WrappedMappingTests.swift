import Foundation
import SpotifySDK
import Testing
@testable import Rechords

struct WrappedMappingTests {
    @Test func mapsWrappedToYearRecap() {
        var w = SpotifyWrapped()
        w.totalMinutes = 22291
        w.distinctArtists = 1233
        w.topSongs = [.init(name: "One", subtitle: "A", uri: "spotify:track:1", imageURL: nil)]
        w.topGenres = ["Desi Pop"]
        let r = RechordsRecap(wrapped: w)
        #expect(r.source == .spotifyWrapped)
        #expect(r.period == .year)
        #expect(r.totalMinutes == 22291)
        #expect(r.totalPlays == 0)
        #expect(r.topTracks.first?.name == "One")
        #expect(r.topTracks.first?.plays == 0)
        #expect(r.topGenres.map(\.name) == ["Desi Pop"])
    }
}
