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

    @Test("tempo matching is offered only with two trusted grids of near tempos, and runs a whole number of beats")
    func tempoMatch() {
        #expect(!editor(analysis(bpm: 120), analysis(bpm: 90)).canMatchTempo)
        #expect(!editor(analysis(bpm: 120), nil).canMatchTempo)
        var e = editor(analysis(bpm: 120), analysis(bpm: 122))
        #expect(e.canMatchTempo)
        e.setMatchTempo(true)
        e.setOverlap(7.3)
        let beats = e.overlap / 0.5
        #expect(abs(beats - beats.rounded()) < 1e-9)
        let spec = e.recipe.spec
        #expect(spec.style == .beatBlend)
        #expect(abs(spec.incomingRate - 120.0 / 122.0) < 1e-4)
    }

    @Test("matching a tempo that cannot be matched changes nothing")
    func unavailable() {
        var e = editor(analysis(bpm: 120), analysis(bpm: 90))
        e.setMatchTempo(true)
        #expect(!e.matchTempo && e.recipe.spec.style == .equalPower)
    }

    @Test("presets fill the lanes, changing a lane makes it custom, and the lanes reach the spec")
    func lanes() {
        var e = editor(analysis(bpm: 120), analysis(bpm: 90))
        #expect(e.preset == .fade && e.volume == .fade && e.eq == .off && e.effect == .none)
        e.setPreset(.blend)
        #expect(e.volume == .hold && e.eq == .bassSwap && e.effect == .lowPass)
        var spec = e.recipe.spec
        #expect(spec.volume == .hold && spec.filter == .bassSwap && spec.effect == .lowPass)
        e.setEffect(.none)
        #expect(e.preset == .custom)
        e.setEffect(.lowPass)
        #expect(e.preset == .blend)
        e.setPreset(.fade)
        spec = e.recipe.spec
        #expect(spec.volume == .fade && spec.filter == .none && spec.effect == .none)
    }

    @Test("lanes, cues and length survive a store round trip; the recipe of an old build still decodes")
    func roundTrip() throws {
        var e = editor(analysis(bpm: 120), analysis(bpm: 90))
        e.setOutCue(120)
        e.setInCue(8)
        e.setPreset(.blend)
        var book = MixBook()
        book.set(e.recipe)
        let again = editor(analysis(bpm: 120), analysis(bpm: 90), recipe: MixBook(data: book.data).recipe(from: "a", to: "b"))
        #expect(again.preset == .blend && again.outCue == e.outCue && again.inCue == e.inCue && again.overlap == e.overlap)
        // A recipe stored before the lanes existed has no volume or effect keys.
        let old = #"[{"fromKey":"a","toKey":"b","style":"equalPower","overlap":6,"incomingCue":0,"incomingRate":1,"incomingGain":1,"filter":"none","origin":"auto"}]"#
        let recipe = try #require(MixBook(data: Data(old.utf8)).recipe(from: "a", to: "b"))
        #expect(recipe.spec.volume == .fade && recipe.spec.effect == .none)
    }

    @Test("the Auto preset restores AutoMix's plan")
    func auto() {
        let plan = TransitionSpec(style: .beatBlend, overlap: 8, startTime: 150, incomingCue: 2, incomingRate: 0.98, filter: .bassSwap)
        var e = MixEditor(recipe: nil, auto: plan, fromKey: "a", toKey: "b", outgoing: analysis(bpm: 120), incoming: analysis(bpm: 122),
                          outgoingDuration: 200, incomingDuration: 200)
        #expect(e.preset == .auto && e.eq == .bassSwap && e.matchTempo)
        e.setOutCue(100)
        e.setVolume(.hold)
        e.setPreset(.auto)
        #expect(abs(e.outCue - 150) < 0.5 && e.volume == .fade)
    }

    @Test("hold keeps the incoming track unramped and takes the outgoing one down at the end")
    func holdRamps() {
        let r = VolumeRamp.hold(over: 8, outgoingStart: 100)
        #expect(r.incoming.isEmpty && r.outgoing.count == 1)
        #expect(r.outgoing[0].from == 1 && r.outgoing[0].to == 0 && abs(r.outgoing[0].start + r.outgoing[0].duration - 108) < 1e-9)
    }

    @Test("the low-pass effect closes the outgoing track and opens the incoming one, on top of a bass swap")
    func effectFilters() {
        let f = FilterAutomation.transition(.bassSwap, effect: .lowPass, over: 8, outgoingStart: 100, incomingStart: 0)
        #expect(f.outgoing.lowPass.count == 1 && f.incoming.lowPass.count == 1)
        #expect(f.outgoing.highPass.count == 1 && f.incoming.highPass.count == 1)
        #expect(f.outgoing.lowPass[0].to < f.outgoing.lowPass[0].from && f.incoming.lowPass[0].to > f.incoming.lowPass[0].from)
    }

    @Test("a player position maps onto one shared timeline, the incoming song's seconds scaled by its rate")
    func windowTime() {
        var e = editor(analysis(bpm: 120), analysis(bpm: 122))
        e.setOutCue(150)
        e.setInCue(4)
        // Cues snap to the nearest beat, so measure from where they landed.
        #expect(abs(e.windowTime(position: e.outCue - 3, isOutgoing: true) - (-3)) < 1e-9)
        #expect(e.windowTime(position: e.inCue, isOutgoing: false) == 0)
        e.setMatchTempo(true)
        let rate = e.incomingRate
        #expect(abs(e.windowTime(position: e.inCue + 2 * rate, isOutgoing: false) - 2) < 1e-9)
    }

    @Test("drawing a node starts from the lane's shape, keeps the end nodes at 1, and survives a store round trip")
    func drawnCurve() throws {
        var e = editor(analysis(bpm: 120), analysis(bpm: 90))
        e.setNode(.volume, outgoing: true, index: 4, level: 0.9)
        #expect(e.preset == .custom)
        let curve = try #require(e.recipe.spec.volumeCurve)
        #expect(abs(curve.outgoing[4] - 0.9) < 1e-6)
        // Untouched nodes are the fade's values.
        #expect(abs(Double(curve.incoming[2]) - sin(0.25 * .pi / 2)) < 1e-5)
        e.setNode(.volume, outgoing: true, index: 0, level: 0.2)
        e.setNode(.volume, outgoing: false, index: LaneCurve.nodes - 1, level: 0.2)
        #expect(e.nodes(.volume).outgoing[0] == 1 && e.nodes(.volume).incoming[LaneCurve.nodes - 1] == 1)
        var book = MixBook()
        book.set(e.recipe)
        let again = editor(analysis(bpm: 120), analysis(bpm: 90), recipe: MixBook(data: book.data).recipe(from: "a", to: "b"))
        #expect(again.curves[.volume] == e.curves[.volume] && again.preset == .custom)
        // Choosing a shape again takes the lane back from the drawing.
        e.setVolume(.hold)
        #expect(e.curves[.volume] == nil && e.recipe.spec.volumeCurve == nil)
    }

    @Test("a drawn volume curve becomes one ramp per segment, over the whole overlap")
    func drawnRamps() {
        let c = LaneCurve(outgoing: [1, 1, 0.5, 0.5, 0, 0, 0, 0, 0], incoming: [0, 0, 0, 0, 0.5, 1, 1, 1, 1])
        let r = VolumeRamp.curve(c, over: 8, outgoingStart: 100, incomingStart: 2, incomingSpeed: 0.5)
        #expect(r.outgoing.count == 8 && r.incoming.count == 8)
        #expect(r.outgoing[7].start + r.outgoing[7].duration == 108)
        #expect(abs(r.incoming[7].start + r.incoming[7].duration - (2 + 8 * 0.5)) < 1e-9)
        #expect(r.outgoing[2].from == 0.5 && r.outgoing[2].to == 0.5)
        #expect(VolumeRamp.curve(LaneCurve(outgoing: [1], incoming: [1]), over: 8, outgoingStart: 0).outgoing.isEmpty)
    }

    @Test("drawn EQ and effect curves become cutoff sweeps; a flat cut still filters")
    func drawnFilters() {
        let down: [Float] = [1, 1, 0.5, 0, 0, 0, 0, 0, 0], up: [Float] = [0, 0, 0, 0, 0, 0.5, 1, 1, 1]
        let f = FilterAutomation.transition(.none, eqCurve: LaneCurve(outgoing: down, incoming: up), over: 8, outgoingStart: 100)
        #expect(!f.outgoing.highPass.isEmpty && f.outgoing.lowPass.isEmpty)
        #expect(f.outgoing.highPass.last!.to == FilterAutomation.bassCut)
        #expect(f.incoming.highPass.last!.to == FilterAutomation.openHighPass)
        let flat = FilterAutomation.transition(.none, effectCurve: LaneCurve(outgoing: [1] + Array(repeating: 0.5, count: 8), incoming: Array(repeating: 0.5, count: 8) + [1]), over: 8, outgoingStart: 0)
        #expect(!flat.incoming.lowPass.isEmpty)
        let open = FilterAutomation.transition(.none, effectCurve: LaneCurve(outgoing: Array(repeating: 1, count: 9), incoming: Array(repeating: 1, count: 9)), over: 8, outgoingStart: 0)
        #expect(open.outgoing.lowPass.isEmpty && open.incoming.lowPass.isEmpty)
    }
}
