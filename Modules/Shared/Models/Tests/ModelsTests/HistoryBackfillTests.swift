import Foundation
import Testing
@testable import Models

struct HistoryBackfillTests {
    // Wednesday 2026-12-09 15:00 UTC, in UTC so weekdays are stable.
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private var now: Date { Date(timeIntervalSince1970: 1_796_828_400) }

    private func day(_ label: String) -> String? {
        HistoryBackfill.day(forLabel: label, now: now, calendar: calendar).map { calendar.dateComponents([.year, .month, .day], from: $0) }
            .map { "\($0.year!)-\($0.month!)-\($0.day!)" }
    }

    @Test func relativeLabels() {
        #expect(day("Today") == "2026-12-9")
        #expect(day("Yesterday") == "2026-12-8")
    }

    @Test func weekdayIsLastSevenDaysNeverToday() {
        #expect(day("Monday") == "2026-12-7")
        #expect(day("Wednesday") == "2026-12-2")
    }

    @Test func absoluteLabels() {
        #expect(day("Dec 1") == "2026-12-1")
        #expect(day("1 Nov") == "2026-11-1")
        #expect(day("December 1, 2025") == "2025-12-1")
        #expect(day("Dec 25") == "2025-12-25") // future this year, so last year
    }

    @Test func unknownLabelIsNil() {
        #expect(day("Recommended") == nil)
        #expect(day("") == nil)
    }

    @Test func newPlaysDropsStoredAndRepeats() {
        let d = calendar.startOfDay(for: now)
        func play(_ id: String, _ service: String = "youtube_music") -> ImportedPlay {
            ImportedPlay(mediaID: id, title: id, artist: "a", album: nil, artworkURL: nil, streamingService: service, day: d, seconds: 200)
        }
        let existing: [(service: String, mediaID: String, startedAt: Date, endedAt: Date?)] = [(service: "youtube_music", mediaID: "a", startedAt: now, endedAt: nil)]
        let fresh = HistoryBackfill.newPlays([play("a"), play("b"), play("b"), play("a", "spotify")], existing: existing, calendar: calendar)
        #expect(fresh.map(\.mediaID) == ["b", "a"])
        #expect(fresh.last?.streamingService == "spotify")
    }

    @Test func timedPlaysSkipOverlapKeepRepeats() {
        let end = now
        func timed(_ at: Date) -> ImportedPlay {
            ImportedPlay(mediaID: "t", title: "t", artist: "a", album: nil, artworkURL: nil, streamingService: "spotify", day: calendar.startOfDay(for: at), seconds: 200, playedAt: at)
        }
        // cisum logged it: started 200 s before `end`, ended at `end`.
        let existing: [(service: String, mediaID: String, startedAt: Date, endedAt: Date?)] = [(service: "spotify", mediaID: "t", startedAt: end.addingTimeInterval(-200), endedAt: end)]
        let fresh = HistoryBackfill.newPlays([timed(end.addingTimeInterval(5)), timed(end.addingTimeInterval(205)), timed(end.addingTimeInterval(205))], existing: existing, calendar: calendar)
        #expect(fresh.count == 1) // overlap dropped, repeat kept once (re-import of same moment)
        #expect(fresh[0].playedAt == end.addingTimeInterval(205))
    }
}
