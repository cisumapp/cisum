package aaravgupta.cisum

import aaravgupta.cisum.ui.screens.album.albumKey
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class AlbumKeyTest {
    @Test fun soundtrackSuffixMatches() =
        assertEquals("Half Girlfriend".albumKey(), "Half Girlfriend (Original Motion Picture Soundtrack)".albumKey())

    @Test fun bracketsAndCaseIgnored() = assertEquals("aashiqui 2", "AASHIQUI 2 [Deluxe]".albumKey())

    @Test fun differentAlbumsDiffer() = assertNotEquals("Aashiqui".albumKey(), "Aashiqui 2".albumKey())
}
