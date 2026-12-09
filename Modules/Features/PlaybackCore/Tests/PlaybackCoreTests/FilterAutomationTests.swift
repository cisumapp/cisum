//
//  FilterAutomationTests.swift
//  PlaybackCoreTests
//

import Foundation
@testable import PlaybackCore
import Testing

@Suite("Filter automation")
struct FilterAutomationTests {
    private static let rate = 44100.0

    @Test("a sweep glides in octaves: halfway between 20 kHz and 250 Hz is their geometric mean")
    func sweepShape() {
        let sweep = FilterSweep(from: 20000, to: 250, start: 10, duration: 4)
        #expect(sweep.cutoff(at: 9) == 20000)
        #expect(sweep.cutoff(at: 20) == 250)
        #expect(abs(sweep.cutoff(at: 12) - Float((20000.0 * 250).squareRoot())) < 1)
    }

    @Test("sweeps in a row hold between them")
    func holds() {
        let automation = FilterAutomation(highPass: [
            FilterSweep(from: 20, to: 180, start: 10, duration: 2),
            FilterSweep(from: 180, to: 20, start: 20, duration: 2),
        ])
        #expect(automation.highPassCutoff(at: 5) == 20)
        #expect(automation.highPassCutoff(at: 15) == 180)
        #expect(automation.highPassCutoff(at: 30) == 20)
        #expect(automation.lowPassCutoff(at: 15) == nil)
    }

    @Test("a bass swap cuts the outgoing bass and releases the incoming one around the middle")
    func bassSwap() throws {
        let (out, into) = FilterAutomation.transition(.bassSwap, over: 8, outgoingStart: 100, incomingStart: 0.3, incomingSpeed: 1.05)
        // Middle of the overlap: the outgoing bass is on its way out, the incoming on its way in.
        #expect(try #require(out.highPassCutoff(at: 100 + 3)) == FilterAutomation.openHighPass)
        #expect(try #require(out.highPassCutoff(at: 100 + 5)) == FilterAutomation.bassCut)
        #expect(try #require(into.highPassCutoff(at: 0.3 + 3 * 1.05)) == FilterAutomation.bassCut)
        #expect(try #require(into.highPassCutoff(at: 0.3 + 5 * 1.05)) == FilterAutomation.openHighPass)
        // Only one of them has the low end at the centre of the overlap.
        let middleOut = try #require(out.highPassCutoff(at: 104)), middleIn = try #require(into.highPassCutoff(at: 0.3 + 4 * 1.05))
        #expect(abs(middleOut - middleIn) < 1)
    }

    @Test("a sweep closes the outgoing low-pass and opens the incoming high-pass across the overlap")
    func sweepTransition() throws {
        let (out, into) = FilterAutomation.transition(.sweep, over: 8, outgoingStart: 100)
        #expect(try #require(out.lowPassCutoff(at: 100)) == FilterAutomation.openLowPass)
        #expect(try #require(out.lowPassCutoff(at: 108)) == FilterAutomation.sweepFloor)
        #expect(try #require(into.highPassCutoff(at: 0)) == FilterAutomation.sweepFloor)
        #expect(try #require(into.highPassCutoff(at: 8)) == FilterAutomation.openHighPass)
        #expect(FilterAutomation.transition(.none, over: 8, outgoingStart: 0).outgoing.isEmpty)
    }

    private func sine(_ hz: Double, seconds: Double = 1, amplitude: Float = 0.5) -> [Float] {
        (0 ..< Int(seconds * Self.rate)).map { amplitude * Float(sin(2 * Double.pi * hz * Double($0) / Self.rate)) }
    }

    /// RMS of the last half of the signal, once the filter has settled.
    private func settledRMS(_ x: [Float]) -> Float {
        let tail = x[(x.count / 2)...]
        return sqrt(tail.reduce(0) { $0 + $1 * $1 } / Float(tail.count))
    }

    private func run(_ input: [Float], _ automation: FilterAutomation, start: Double = 0) -> [Float] {
        var samples = input
        let bank = FilterBank(sampleRate: Self.rate, channels: 1)
        // Odd block sizes, as a player delivers them.
        var offset = 0
        while offset < samples.count {
            let count = min(1000 + (offset / 1000) % 37, samples.count - offset)
            samples.withUnsafeMutableBufferPointer {
                bank.process($0.baseAddress! + offset, channel: 0, frames: count, start: start + Double(offset) / Self.rate, automation: automation)
            }
            offset += count
        }
        return samples
    }

    private func dB(_ ratio: Float) -> Float { 20 * log10(ratio) }

    @Test("a fixed low-pass passes what is below it and removes what is above, steeply")
    func lowPass() {
        let automation = FilterAutomation(lowPass: [FilterSweep(from: 1000, to: 1000, start: 0, duration: 1)])
        let below = dB(settledRMS(run(sine(100), automation)) / settledRMS(sine(100)))
        let above = dB(settledRMS(run(sine(8000), automation)) / settledRMS(sine(8000)))
        #expect(abs(below) < 0.5)
        #expect(above < -40) // three octaves above a 24 dB per octave filter
    }

    @Test("a fixed bass cut removes a 60 Hz kick and leaves a 2 kHz voice alone")
    func highPass() {
        let automation = FilterAutomation(highPass: [FilterSweep(from: 180, to: 180, start: 0, duration: 1)])
        let kick = dB(settledRMS(run(sine(60), automation)) / settledRMS(sine(60)))
        let voice = dB(settledRMS(run(sine(2000), automation)) / settledRMS(sine(2000)))
        #expect(kick < -20)
        #expect(abs(voice) < 0.5)
    }

    @Test("an open filter changes nothing")
    func bypass() {
        let automation = FilterAutomation(
            lowPass: [FilterSweep(from: 20000, to: 20000, start: 0, duration: 1)],
            highPass: [FilterSweep(from: 20, to: 20, start: 0, duration: 1)]
        )
        let input = sine(440)
        #expect(run(input, automation) == input)
    }

    @Test("a sweep follows the item's own time: the same audio is dark late in the item and bright early")
    func followsItemTime() {
        let automation = FilterAutomation(lowPass: [FilterSweep(from: 20000, to: 250, start: 50, duration: 4)])
        let early = settledRMS(run(sine(4000), automation, start: 0))
        let late = settledRMS(run(sine(4000), automation, start: 100))
        #expect(abs(dB(early / settledRMS(sine(4000)))) < 0.5)
        #expect(dB(late / settledRMS(sine(4000))) < -40)
    }

    @Test("no clicks while the cutoff moves: no sample-to-sample jump beyond the tone's own")
    func noClicks() {
        // 440 Hz at 0.5 steps at most 0.5 * 2 pi * 440 / 44100 = 0.031 per sample.
        let automation = FilterAutomation(
            lowPass: [FilterSweep(from: 20000, to: 250, start: 0, duration: 1.5)],
            highPass: [FilterSweep(from: 250, to: 20, start: 0, duration: 1.5)]
        )
        let out = run(sine(440, seconds: 2), automation)
        let jump = zip(out.dropFirst(), out).map { abs($0 - $1) }.max() ?? 0
        #expect(jump < 0.045, "largest step \(jump)")
    }
}
