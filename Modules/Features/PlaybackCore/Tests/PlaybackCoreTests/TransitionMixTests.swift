//
//  TransitionMixTests.swift
//  PlaybackCoreTests
//

import AVFoundation
import Foundation
@testable import PlaybackCore
import Testing

/// Renders audio offline through an audio mix, the way AVPlayer would play it, and measures it.
@Suite("Transition mix", .serialized)
@MainActor
struct TransitionMixTests {
    private static let sampleRate = 44100.0

    /// A 3 s stereo 1 kHz tone at 0.3 amplitude, as a WAV file.
    private func makeTone() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tone-\(UUID().uuidString).wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 2)!
        let frames = AVAudioFrameCount(3 * Self.sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for channel in 0 ..< 2 {
            for i in 0 ..< Int(frames) {
                buffer.floatChannelData![channel][i] = Float(0.3 * sin(2 * Double.pi * 1000 * Double(i) / Self.sampleRate))
            }
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        return url
    }

    /// RMS of the left channel in each 0.2 s window, with `mix` applied.
    private func render(_ url: URL, mix: AVAudioMix?) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        let track = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: [track], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVNumberOfChannelsKey: 2,
            AVSampleRateKey: Self.sampleRate,
        ])
        output.audioMix = mix
        reader.add(output)
        #expect(reader.startReading())

        var samples: [Float] = []
        while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
            let length = CMBlockBufferGetDataLength(block)
            var data = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: &data)
            samples += data.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
        }
        let window = Int(0.2 * Self.sampleRate)
        return stride(from: 0, to: samples.count - window + 1, by: window).map { start in
            sqrt(samples[start ..< start + window].reduce(0) { $0 + $1 * $1 } / Float(window))
        }
    }

    /// A tone of amplitude `a` has RMS a / sqrt 2.
    private func rms(amplitude: Float) -> Float { amplitude / Float(2).squareRoot() }

    @Test("a volume ramp in an audio mix follows the item's own timeline")
    func rampsAlone() async throws {
        let url = try makeTone()
        defer { try? FileManager.default.removeItem(at: url) }
        let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: .audio).first)
        let mix = ItemMix.mix(track: track, tap: nil, ramps: [VolumeRamp(from: 1, to: 0, start: 1, duration: 1)])
        let levels = try await render(url, mix: mix)

        #expect(abs(levels[1] - rms(amplitude: 0.3)) < 0.01) // 0.2-0.4 s: before the ramp
        #expect(abs(levels[7] - rms(amplitude: 0.15)) < 0.02) // 1.4-1.6 s: halfway down
        #expect(levels[12] < 0.002) // 2.4-2.6 s: after it, silent
    }

    @Test("the equalizer's tap and a volume ramp work in one mix")
    func tapAndRampsTogether() async throws {
        let url = try makeTone()
        defer { try? FileManager.default.removeItem(at: url) }
        // +6 dB at 1 kHz doubles the tone.
        Equalizer.shared.update(isEnabled: true, gains: [0, 0, 0, 0, 0, 6, 0, 0, 0, 0])
        defer { Equalizer.shared.update(isEnabled: false, gains: Array(repeating: 0, count: 10)) }

        let tap = try #require(Equalizer.makeTap())
        let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: .audio).first)
        let mix = ItemMix.mix(track: track, tap: tap, ramps: [VolumeRamp(from: 1, to: 0, start: 1, duration: 1)])
        let levels = try await render(url, mix: mix)

        #expect(abs(levels[1] - rms(amplitude: 0.6)) < 0.03) // boosted by the tap, before the ramp
        #expect(levels[12] < 0.002) // and silenced by the ramp afterwards
        #expect(levels[7] < levels[1] * 0.7 && levels[7] > levels[1] * 0.3) // fading in between
    }

    @Test("a filter sweep in the tap follows the item's time, beside the equalizer and a volume ramp")
    func filtersInOneMix() async throws {
        let url = try makeTone()
        defer { try? FileManager.default.removeItem(at: url) }
        // The equalizer is on and flat, so the tap runs both it and the filters.
        Equalizer.shared.update(isEnabled: true, gains: Array(repeating: 0, count: 10))
        defer { Equalizer.shared.update(isEnabled: false, gains: Array(repeating: 0, count: 10)) }

        let automation = TapAutomation()
        // A 1 kHz tone, with a low-pass that closes from 1.0 s to 1.5 s into the item.
        automation.set(FilterAutomation(lowPass: [FilterSweep(from: 20000, to: 250, start: 1.0, duration: 0.5)]))
        let tap = try #require(Equalizer.makeTap(automation: automation))
        let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: .audio).first)
        let mix = ItemMix.mix(track: track, tap: tap, ramps: [VolumeRamp(from: 1, to: 1, start: 0, duration: 3)])
        let levels = try await render(url, mix: mix)

        #expect(abs(levels[1] - rms(amplitude: 0.3)) < 0.01) // 0.2-0.4 s: before the sweep, untouched
        #expect(levels[7] < levels[1] * 0.5) // 1.4-1.6 s: closing
        #expect(levels[12] < 0.005) // 2.4-2.6 s: two octaves above the cutoff, almost gone
    }

    @Test("the fade's straight pieces stay within 0.1 percent of the equal-power curve")
    func fadeShape() {
        let (outgoing, incoming) = VolumeRamp.fade(over: 6, outgoingStart: 100)
        #expect(outgoing.first?.start == 100 && incoming.first?.start == 0)
        #expect(outgoing.first?.from == 1 && incoming.first?.from == 0)
        #expect(abs((outgoing.last?.to ?? 1)) < 1e-6 && incoming.last?.to == 1)

        for progress in stride(from: 0.0, through: 1.0, by: 0.013) {
            func value(_ ramps: [VolumeRamp], _ origin: Double) -> Float {
                let t = origin + progress * 6
                let ramp = ramps.last { $0.start <= t + 1e-9 } ?? ramps[0]
                return ramp.from + (ramp.to - ramp.from) * Float(min((t - ramp.start) / ramp.duration, 1))
            }
            let exact = Crossfade.gains(at: progress)
            #expect(abs(value(outgoing, 100) - exact.outgoing) < 0.001)
            #expect(abs(value(incoming, 0) - exact.incoming) < 0.001)
        }
    }

    @Test("no ramps and no tap is no mix at all")
    func emptyMix() async throws {
        let url = try makeTone()
        defer { try? FileManager.default.removeItem(at: url) }
        let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: .audio).first)
        #expect(ItemMix.mix(track: track, tap: nil, ramps: []) == nil)
    }
}
