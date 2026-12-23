@testable import Models
import Testing

@Test func lyricPicksStayInOneRun() {
    #expect(LyricPick.tapping(5, in: 4 ... 4) == 4 ... 5)
    #expect(LyricPick.tapping(2, in: 4 ... 5) == 2 ... 5)
    #expect(LyricPick.tapping(4, in: 4 ... 6) == 5 ... 6)
    #expect(LyricPick.tapping(6, in: 4 ... 6) == 4 ... 5)
    #expect(LyricPick.tapping(5, in: 4 ... 7) == 4 ... 5)
    #expect(LyricPick.tapping(4, in: 4 ... 4) == nil)
    #expect(LyricPick.tapping(20, in: 4 ... 6) == 20 ... 20)
}
