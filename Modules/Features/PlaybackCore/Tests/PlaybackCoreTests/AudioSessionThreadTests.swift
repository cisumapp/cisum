//
//  AudioSessionThreadTests.swift
//  PlaybackCoreTests
//
//  `AVAudioSession.setActive` blocks on the audio server. Called from the main thread it raises the
//  "AVAudioSession Hang Risk" runtime issue and can freeze the UI while the route settles. iOS only:
//  macOS has no audio session. Run with `xcodebuild test` against an iOS simulator.
//

#if canImport(AVFAudio) && !os(macOS)
import Foundation
@testable import PlaybackCore
import Testing

@MainActor
@Suite("Audio session threading", .serialized)
struct AudioSessionThreadTests {
    private final class Box: @unchecked Sendable {
        var onMain: [Bool] = []
    }

    @Test("activate and deactivate leave the main thread, in order")
    func offMainThread() async {
        let box = Box()
        let original = AudioSession.applyActive
        defer { AudioSession.applyActive = original }

        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            AudioSession.applyActive = { active in
                box.onMain.append(Thread.isMainThread)
                if !active { done.resume() }
            }
            AudioSession.activate()
            AudioSession.deactivate()
        }

        #expect(box.onMain == [false, false])
    }
}
#endif
