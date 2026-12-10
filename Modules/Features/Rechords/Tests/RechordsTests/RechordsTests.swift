import Foundation
import Models
import Testing
@testable import Rechords

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

private func day(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
}

private func play(_ title: String, _ artist: String, album: String? = nil, at date: Date, seconds: Double = 180) -> ListeningHistoryEntry {
    ListeningHistoryEntry(mediaID: title, title: title, artist: artist, album: album, streamingService: "yt", startedAt: date, listenedSeconds: seconds)
}

@Suite struct RecapTests {
    let now = day(2026, 12, 11)

    @Test func importedPlaysCountButStayOutOfHourChart() {
        let imported = play("i", "A", at: day(2026, 12, 10, hour: 12))
        imported.origin = HistoryBackfill.importedOrigin
        let r = RechordsRecap.make(from: [imported, play("n", "A", at: day(2026, 12, 10, hour: 20))], period: .allTime, now: now, calendar: cal)
        #expect(r.totalPlays == 2)
        #expect(r.importedPlays == 1)
        #expect(r.playsByHour[12] == 0)
        #expect(r.playsByHour[20] == 1)
    }

    @Test func skipsAreNotListens() {
        let r = RechordsRecap.make(from: [play("a", "A", at: now, seconds: 10), play("b", "B", at: now)], period: .allTime, now: now, calendar: cal)
        #expect(r.totalPlays == 1)
    }

    @Test func periodFiltersAndRanks() {
        let entries = [
            play("old", "Z", at: day(2025, 12, 31)),
            play("x", "A", album: "Alb", at: day(2026, 12, 1)),
            play("x", "A", album: "Alb", at: day(2026, 12, 2)),
            play("y", "B", at: day(2026, 12, 3), seconds: 600),
        ]
        let month = RechordsRecap.make(from: entries, period: .month, now: now, calendar: cal)
        #expect(month.totalPlays == 3)
        #expect(month.topTracks.first?.name == "x")
        #expect(month.topArtists.first?.name == "B")  // 10 min beats 6 min
        #expect(month.topAlbums.map(\.name) == ["Alb"])
        #expect(RechordsRecap.make(from: entries, period: .year, now: now, calendar: cal).totalPlays == 3)
        #expect(RechordsRecap.make(from: entries, period: .allTime, now: now, calendar: cal).totalPlays == 4)
    }

    @Test func streakAndBusiestDay() {
        let entries = [1, 2, 3, 5, 5, 5].map { play("t\($0)", "A", at: day(2026, 12, $0)) }
        let r = RechordsRecap.make(from: entries, period: .month, now: now, calendar: cal)
        #expect(r.longestStreakDays == 3)
        #expect(r.busiestDay?.plays == 3)
    }

    @Test func weekIsCurrentCalendarWeek() {
        let entries = [play("this", "A", at: day(2026, 12, 10)), play("last", "A", at: day(2026, 11, 20))]
        #expect(RechordsRecap.make(from: entries, period: .week, now: now, calendar: cal).totalPlays == 1)
    }

    @Test func peakHourBucket() {
        let r = RechordsRecap.make(from: [play("a", "A", at: day(2026, 12, 1, hour: 19))], period: .month, now: now, calendar: cal)
        #expect(r.playsByHour[19] == 1)
    }
}

@Suite struct TenureTests {
    @Test(arguments: [(0, TenureTier.bronze), (29, .bronze), (30, .silver), (89, .silver), (90, .gold), (180, .platinum), (364, .platinum), (365, .diamond), (2000, .diamond)])
    func tiers(days: Int, tier: TenureTier) { #expect(TenureTier(days: days) == tier) }

    @Test func line() {
        #expect(Tenure(joinedAt: day(2026, 12, 11), now: day(2026, 12, 11), calendar: cal).line == "You joined cisum today")
        #expect(Tenure(joinedAt: day(2026, 12, 10), now: day(2026, 12, 11), calendar: cal).line == "You joined cisum 1 day ago")
        #expect(Tenure(joinedAt: day(2025, 4, 12), now: day(2026, 12, 11), calendar: cal).days == 608)
    }

    @Test func nextTier() {
        #expect(TenureTier.bronze.next(afterDays: 10)?.daysAway == 20)
        #expect(TenureTier.diamond.next(afterDays: 400) == nil)
    }
}


@Suite struct FlashbackTests {
    let now = day(2026, 12, 11)

    private func burst(_ artist: String, from start: Date, plays n: Int) -> [ListeningHistoryEntry] {
        (0 ..< n).map { i in
            let d = cal.date(byAdding: .day, value: i % 5, to: start)!
            return ListeningHistoryEntry(mediaID: "\(artist)\(i % 3)", title: "Song \(i % 3)", artist: artist, streamingService: "yt", startedAt: d, listenedSeconds: 180)
        }
    }

    @Test func findsABurstAndLabelsIt() {
        let entries = burst("Joji", from: day(2026, 8, 29), plays: 12) + burst("Other", from: day(2026, 3, 1), plays: 2)
        let found = Flashback.detect(from: entries, now: now, calendar: cal)
        #expect(found.count == 1)
        #expect(found[0].artist == "Joji")
        #expect(found[0].plays == 12)
        #expect(found[0].topTracks.count == 3)
        #expect(found[0].ago(now: now, calendar: cal) == "3 months ago")
    }

    @Test func spreadOutListeningIsNotABurst() {
        // 10 plays, one a week for 10 weeks.
        let spread = (0 ..< 10).map { i in
            ListeningHistoryEntry(mediaID: "s\(i)", title: "s", artist: "Slow", streamingService: "yt", startedAt: cal.date(byAdding: .day, value: i * 7, to: day(2026, 1, 1))!, listenedSeconds: 180)
        }
        #expect(Flashback.detect(from: spread, now: now, calendar: cal).isEmpty)
    }

    @Test func aBurstStillHappeningIsNotAFlashback() {
        #expect(Flashback.detect(from: burst("Now", from: day(2026, 12, 8), plays: 12), now: now, calendar: cal).isEmpty)
    }

    @Test func crowdedWindowIsNotADominantArtist() {
        // 8 plays of A, but 40 plays of others in the same days: share < 25%.
        let crowd = burst("A", from: day(2026, 5, 1), plays: 8) + burst("B", from: day(2026, 5, 1), plays: 40)
        let found = Flashback.detect(from: crowd, now: now, calendar: cal)
        #expect(found.map(\.artist) == ["B"])
    }

    @Test func importedHistoryDoesNotMoveTheJoinDate() {
        let imported = play("old", "A", at: day(2024, 1, 1))
        imported.origin = HistoryBackfill.importedOrigin
        let tenure = Tenure(entries: [imported, play("new", "A", at: day(2026, 12, 1))], now: now, calendar: cal)
        #expect(tenure?.days == 10)
    }
}
