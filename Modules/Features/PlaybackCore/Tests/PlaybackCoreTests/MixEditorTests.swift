//
//  MixEditorTests.swift
//  PlaybackCoreTests
//

import Foundation
@testable import PlaybackCore
import Testing

@Suite("Mix editor")
struct MixEditorTests {
    private func analysis(bpm: Double, duration: Double = 200, strength: Double = 0.6) -> TrackAnalysis {
        let beats = Array(stride(from: 0.5, to: duration, by: 60 / bpm))
        return TrackAnalysis(duration: duration, bpm: bpm, tempoStrength: strength, beats: beats, key: nil,
                             introEnd: nil, outroStart: nil, loudness: -14)
    }

    private func editor(_ out: TrackAnalysis?, _ into: TrackAnalysis?, recipe: MixRecipe? = nil) -> MixEditor {
        MixEditor(recipe: recipe, fromKey: "a", toKey: "b", outgoing: out, incoming: into,
                  outgoingDuration: out?.duration ?? 200, incomingDuration: into?.duration ?? 200)
    }

    @Test("with nothing stored it starts as a plain fade at the end of the outgoing track")
    func defaults() {
        let e = editor(analysis(bpm: 120), analysis(bpm: 120))
        #expect(e.overlap == MixEditor.defaultOverlap)
        #expect(e.outCue == 200 - MixEditor.defaultOverlap)
        #expect(e.inCue == 0)
        #expect(e.recipe.origin == .edited)
    }

    @Test("a cue snaps to the nearest beat")
    func snapping() {
        var e = editor(analysis(bpm: 120), analysis(bpm: 120)) // a beat every 0.5 s, from 0.5
        e.setOutCue(100.3)
        #expect(abs(e.outCue - 100.5) < 1e-9)
        e.setInCue(10.2)
        #expect(abs(e.inCue - 10.0) < 1e-9)
    }

    @Test("without a grid a cue rounds to a tenth")
    func noGrid() {
        var e = editor(nil, nil)
        e.setOutCue(100.34)
        #expect(e.outCue == 100.3)
    }

    @Test("cue and overlap stay inside both tracks, whatever is asked")
    func clamping() {
        var e = editor(analysis(bpm: 120, duration: 100), analysis(bpm: 120, duration: 50))
        e.setOverlap(500)
        #expect(e.overlap <= MixEditor.overlapRange.upperBound)
        e.setOutCue(1000)
        #expect(e.outCue + e.overlap <= 100 + 1e-9)
        e.setInCue(1000)
        #expect(e.inCue + e.overlap <= 50 + 1e-9)
        e.setOutCue(-5)
        #expect(e.outCue >= 0)
    }

    @Test("beat match is offered only with two trusted grids of near tempos, and runs a whole number of beats")
    func beatMatch() {
        #expect(editor(analysis(bpm: 120), analysis(bpm: 90)).availablePresets == [.fade, .rise])
        #expect(editor(analysis(bpm: 120), nil).availablePresets == [.fade, .rise])
        var e = editor(analysis(bpm: 120), analysis(bpm: 122))
        #expect(e.availablePresets.first == .beatMatch)
        e.setPreset(.beatMatch)
        e.setOverlap(7.3)
        let beats = e.overlap / 0.5
        #expect(abs(beats - beats.rounded()) < 1e-9)
        let spec = e.recipe.spec
        #expect(spec.style == .beatBlend && spec.filter == .bassSwap)
        #expect(abs(spec.incomingRate - 120.0 / 122.0) < 1e-4)
    }

    @Test("choosing a preset that is not available changes nothing")
    func unavailable() {
        var e = editor(analysis(bpm: 120), analysis(bpm: 90))
        e.setPreset(.beatMatch)
        #expect(e.preset == .fade)
    }

    @Test("fade and rise carry the cues and the right filter, and survive a store round trip")
    func presets() throws {
        var e = editor(analysis(bpm: 120), analysis(bpm: 90))
        e.setOutCue(120)
        e.setInCue(8)
        e.setPreset(.rise)
        let spec = e.recipe.spec
        #expect(spec.style == .filterSweep && spec.filter == .sweep)
        #expect(spec.startTime == e.outCue && spec.incomingCue == e.inCue)
        var book = MixBook()
        book.set(e.recipe)
        let again = editor(analysis(bpm: 120), analysis(bpm: 90), recipe: MixBook(data: book.data).recipe(from: "a", to: "b"))
        #expect(again.preset == .rise && again.outCue == e.outCue && again.inCue == e.inCue && again.overlap == e.overlap)
    }
}
