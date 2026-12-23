package aaravgupta.cisum.data.lyrics

/** Models/LyricPick.swift: the run of lines picked for a share card, always consecutive and never too many. */
object LyricPick {
    const val LIMIT = 6

    /**
     * The run after tapping [index]: a line beside it (or a little further) joins it, a line at either
     * end leaves it, and any other line starts a new run. Null once nothing is picked.
     */
    fun tapping(index: Int, run: IntRange): IntRange? = when {
        run == index..index -> null
        index == run.first -> index + 1..run.last
        index == run.last -> run.first..index - 1
        // Inside the run: it ends here.
        index in run -> run.first..index
        else -> (minOf(run.first, index)..maxOf(run.last, index)).takeIf { it.last - it.first < LIMIT } ?: index..index
    }
}
