package aaravgupta.cisum

import aaravgupta.cisum.data.lyrics.LyricPick
import org.junit.Assert.assertEquals
import org.junit.Test

class LyricPickTest {
    @Test fun picksStayInOneRun() {
        assertEquals(4..5, LyricPick.tapping(5, 4..4))
        assertEquals(2..5, LyricPick.tapping(2, 4..5))
        assertEquals(5..6, LyricPick.tapping(4, 4..6))
        assertEquals(4..5, LyricPick.tapping(6, 4..6))
        assertEquals(4..5, LyricPick.tapping(5, 4..7))
        assertEquals(null, LyricPick.tapping(4, 4..4))
        assertEquals(20..20, LyricPick.tapping(20, 4..6))
    }
}
