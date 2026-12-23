//
//  LyricPick.swift
//  Models
//
//  The run of lyric lines picked for a share card: always consecutive, never too many for a card.
//

public enum LyricPick {
    public static let limit = 6

    /// The run after tapping `index`: a line beside it (or a little further) joins it, a line at
    /// either end leaves it, and any other line starts a new run. Nil once nothing is picked.
    public static func tapping(_ index: Int, in run: ClosedRange<Int>) -> ClosedRange<Int>? {
        if run == index ... index { return nil }
        if index == run.lowerBound { return index + 1 ... run.upperBound }
        if index == run.upperBound { return run.lowerBound ... index - 1 }
        // Inside the run: it ends here.
        if run.contains(index) { return run.lowerBound ... index }
        let grown = min(run.lowerBound, index) ... max(run.upperBound, index)
        return grown.count <= limit ? grown : index ... index
    }
}
