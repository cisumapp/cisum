import AirbudsKit
import Foundation
import Testing
@testable import Rechords

@Suite struct TunesimoMappingTests {
    // Same shape as the LastWeeklyRecap response; values are made up.
    let json = """
    {"artistsPlayedCount":2,"tracksTotalPlayedCount":30,"totalMusicDurationMinutes":95,
     "artists":[{"artists":[{"id":"a1","openable":{"id":"a1","name":"Artist One","artworkURL":"https://x/a.jpg"}}],"playCount":20,"totalArtistDurationMinutes":70}],
     "songs":[{"tracks":[{"id":"t1","openable":{"id":"t1","name":"Song One","artistName":"Artist One"}}],"playCount":9}],
     "albums":[{"albums":[{"id":"b1","openable":{"id":"b1","name":"Album One","artistName":"Artist One"}}]}],
     "genres":[{"genres":["soul_funk"],"playCount":12}]}
    """

    @Test func mapsAggregate() throws {
        let a = try JSONDecoder().decode(MusicAggregate.self, from: Data(json.utf8))
        let r = RechordsRecap(tunesimo: a)
        #expect(r.source == .tunesimo)
        #expect(r.period == .week)
        #expect(r.totalMinutes == 95)
        #expect(r.totalPlays == 30)
        #expect(r.distinctArtists == 2)
        #expect(r.topArtists.first?.name == "Artist One")
        #expect(r.topArtists.first?.minutes == 70)
        #expect(r.topTracks.first?.subtitle == "Artist One")
        #expect(r.topAlbums.first?.name == "Album One")
        #expect(r.topGenres.first?.name == "Soul Funk")
    }

    @Test func emptyAggregateDoesNotCrash() throws {
        let a = try JSONDecoder().decode(MusicAggregate.self, from: Data("{}".utf8))
        #expect(RechordsRecap(tunesimo: a).totalPlays == 0)
    }

    @Test func parsesCreatedAt() {
        #expect(TunesimoSource.parse("2025-04-12T10:00:00Z") != nil)
        #expect(TunesimoSource.parse("2025-04-12T10:00:00.123Z") != nil)
    }

    @Test func decodesCurrentWeeklyShape() throws {
        let body = """
        {"data":{"me":{"createdAt":"2025-04-12T10:00:00Z","weeklyRecapAggregates":{"items":[\(json)]}}}}
        """
        let r = try TunesimoSource.decodeWeek(Data(body.utf8))
        #expect(r.recap?.totalMinutes == 95)
        #expect(r.joinedAt != nil)
    }

    @Test func surfacesGraphQLErrors() {
        let body = #"{"errors":[{"message":"nope"}]}"#
        #expect(throws: TunesimoSource.SourceError.self) { try TunesimoSource.decodeWeek(Data(body.utf8)) }
    }
}
