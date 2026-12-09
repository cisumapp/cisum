import Foundation
import Testing
@testable import PlaybackCore

@Suite struct MixRecipeTests {
    private let blend = TransitionSpec(
        style: .beatBlend, overlap: 11.2, startTime: 201.5, incomingCue: 0.42,
        incomingRate: 0.994, incomingGain: 0.8, filter: .bassSwap
    )

    @Test func recipeKeepsItsSpec() {
        let recipe = MixRecipe(from: "a|x", to: "b|y", spec: blend)
        #expect(recipe.spec == blend)
    }

    @Test func bookSurvivesEncodingAndRelaunch() {
        var book = MixBook()
        book.set(MixRecipe(from: "a", to: "b", spec: blend))
        book.set(MixRecipe(from: "b", to: "c", spec: TransitionSpec(style: .filterSweep, overlap: 8, filter: .sweep), origin: .edited))
        let restored = MixBook(data: book.data)
        #expect(restored == book)
        #expect(restored.recipe(from: "a", to: "b")?.spec == blend)
        #expect(restored.recipe(from: "b", to: "c")?.origin == .edited)
        #expect(restored.recipe(from: "b", to: "a") == nil)
        #expect(book.data == restored.data)
    }

    @Test func unreadableDataIsAnEmptyBook() {
        #expect(MixBook(data: Data("not json".utf8)).isEmpty)
        #expect(MixBook(data: nil).isEmpty)
        #expect(MixBook().data == nil)
    }

    @Test func reorderingKeepsOnlyPairsStillAdjacent() {
        var book = MixBook()
        for pair in [("a", "b"), ("b", "c"), ("c", "d")] {
            book.set(MixRecipe(from: pair.0, to: pair.1, spec: blend))
        }
        book.prune(toOrder: ["a", "b", "d", "c"])
        #expect(book.recipe(from: "a", to: "b") != nil)
        #expect(book.recipe(from: "b", to: "c") == nil)
        #expect(book.recipe(from: "c", to: "d") == nil)
        #expect(book.count == 1)
    }

    @MainActor @Test func sessionHandsEveryChangeToTheStore() {
        var saved: [Data?] = []
        let session = MixSession(playlistID: "p", recipes: nil) { saved.append($0) }
        session.store(MixRecipe(from: "a", to: "b", spec: blend))
        #expect(saved.count == 1)
        #expect(MixBook(data: saved[0]).recipe(from: "a", to: "b") != nil)
        session.prune(toOrder: ["a", "b"]) // nothing to drop: nothing to save
        #expect(saved.count == 1)
        session.prune(toOrder: ["b", "a"])
        #expect(saved.count == 2)
        #expect(saved[1] == nil)
    }
}
