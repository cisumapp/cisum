package aaravgupta.cisum

import aaravgupta.cisum.data.lyrics.Lyrics
import org.junit.Assert.assertEquals
import org.junit.Test

class LyricsTest {
    @Test fun parsesRepeatedStampsAndSorts() {
        val lines = Lyrics.parseLrc("[00:10.50]b\n[ar:x]\n[00:01.00][00:20.00] a \nno stamp")
        assertEquals(listOf(1.0 to "a", 10.5 to "b", 20.0 to "a"), lines.map { it.timestamp to it.text })
    }

    @Test fun estimatedWordsFitTheGap() {
        val words = Lyrics.estimatedWords("hi there", start = 5.0, gap = 1.0)
        assertEquals(2, words.size)
        assertEquals(5.0, words.first().second, 1e-9)
        assertEquals(5.875, words.last().third, 1e-9) // 0.35 + 0.075·7 = 0.875 s; min(max(0.6, 0.875), 1.575, 1.0)
    }
}
