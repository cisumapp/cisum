//
//  PlaybackControlSettings.swift
//  Player
//
//  User preferences for playback controls.
//

import Foundation
import Observation
import Utilities

/// Playback control preferences, backed by `UserDefaults`.
///
/// Writes are debounced. These are bound to sliders in Settings, so a drag produces a value change
/// per frame; writing each one straight through would mean roughly sixty synchronous
/// `UserDefaults` writes a second while the user's finger is down.
@MainActor
@Observable
public final class PlaybackControlSettings {
    public static let shared = PlaybackControlSettings()

    /// Whether holding a volume button skips tracks instead of changing volume.
    public var volumeButtonHoldSkipEnabled: Bool {
        didSet { scheduleWrite() }
    }

    /// How long the button must be held before it counts as a skip, in seconds.
    public var volumeButtonHoldThreshold: Double {
        didSet { scheduleWrite() }
    }

    /// Interval between repeat skips while the button stays held.
    public var volumeButtonHoldRepeatInterval: Double {
        didSet { scheduleWrite() }
    }

    /// How long to wait after release before treating the gesture as finished.
    public var volumeButtonHoldReleaseTimeout: Double {
        didSet { scheduleWrite() }
    }

    /// Whether to restore the pre-gesture volume afterwards.
    public var volumeButtonHoldRestoreVolume: Bool {
        didSet { scheduleWrite() }
    }

    /// Whether volume-up skips forward (rather than back).
    public var volumeButtonHoldUpSkipsForward: Bool {
        didSet { scheduleWrite() }
    }

    /// How one track hands over to the next.
    public enum TransitionMode: String, CaseIterable, Sendable {
        /// Tracks run into each other with no overlap.
        case off
        /// A plain fade of `crossfadeSeconds`.
        case crossfade
        /// AutoMix: beat-matched where the analysis allows it, the plain fade where it does not.
        case autoMix

        public var title: String {
            switch self {
            case .off: String(localized: "Off")
            case .crossfade: String(localized: "Crossfade")
            case .autoMix: String(localized: "AutoMix")
            }
        }
    }

    public var transitionMode: TransitionMode {
        didSet { scheduleWrite() }
    }

    /// Seconds one track fades into the next (the aim for AutoMix, which rounds to whole beats).
    public var crossfadeSeconds: Double {
        didSet { scheduleWrite() }
    }

    /// The overlap to ask for between two tracks: 0 when transitions are off, and at least a few
    /// seconds for AutoMix, which needs room to line up beats.
    public var requestedOverlap: Double {
        switch transitionMode {
        case .off: 0
        case .crossfade: crossfadeSeconds
        case .autoMix: max(crossfadeSeconds, 6)
        }
    }

    /// Lets the system spatialize stereo music (with head tracking on supported AirPods).
    public var spatializesStereo: Bool {
        didSet { scheduleWrite() }
    }

    /// Whether AirPods head gestures control playback.
    public var headGesturesEnabled: Bool {
        didSet { scheduleWrite() }
    }

    public var nodAction: HeadGestureAction {
        didSet { scheduleWrite() }
    }

    public var shakeAction: HeadGestureAction {
        didSet { scheduleWrite() }
    }

    /// Percent; over 100 a smaller movement counts.
    public var headGestureSensitivity: Double {
        didSet { scheduleWrite() }
    }

    private let defaults: UserDefaults
    private var writeTask: Task<Void, Never>?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        // `object(forKey:)` first, because `bool(forKey:)` cannot distinguish "false" from "never
        // set" — and the sensible default for two of these is true.
        self.volumeButtonHoldSkipEnabled = defaults.object(forKey: Key.skipEnabled) as? Bool ?? false
        self.volumeButtonHoldThreshold = defaults.object(forKey: Key.threshold) as? Double ?? 0.6
        self.volumeButtonHoldRepeatInterval = defaults.object(forKey: Key.repeatInterval) as? Double ?? 0.5
        self.volumeButtonHoldReleaseTimeout = defaults.object(forKey: Key.releaseTimeout) as? Double ?? 0.35
        self.volumeButtonHoldRestoreVolume = defaults.object(forKey: Key.restoreVolume) as? Bool ?? true
        self.volumeButtonHoldUpSkipsForward = defaults.object(forKey: Key.upSkipsForward) as? Bool ?? true
        let seconds = defaults.object(forKey: Key.crossfade) as? Double ?? 0
        self.crossfadeSeconds = seconds
        // Before there was a mode, a crossfade length of 0 meant off and anything else a crossfade.
        self.transitionMode = defaults.string(forKey: Key.transitionMode).flatMap(TransitionMode.init) ?? (seconds > 0 ? .crossfade : .off)
        self.spatializesStereo = defaults.bool(forKey: Key.spatialStereo)
        self.headGesturesEnabled = defaults.bool(forKey: Key.headGestures)
        // Nodding along to music looks like a double nod, so the nod does nothing until chosen.
        self.nodAction = defaults.string(forKey: Key.nodAction).flatMap(HeadGestureAction.init) ?? .nothing
        self.shakeAction = defaults.string(forKey: Key.shakeAction).flatMap(HeadGestureAction.init) ?? .next
        self.headGestureSensitivity = defaults.object(forKey: Key.headSensitivity) as? Double ?? 100
    }

    /// Writes any pending changes immediately.
    ///
    /// Called when the app backgrounds, since a debounced write scheduled a moment earlier would
    /// otherwise be lost if the process is suspended before it fires.
    public func flushPendingWrites() {
        writeTask?.cancel()
        writeTask = nil
        write()
    }

    private func scheduleWrite() {
        writeTask?.cancel()
        writeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.write()
        }
    }

    private func write() {
        defaults.set(volumeButtonHoldSkipEnabled, forKey: Key.skipEnabled)
        defaults.set(volumeButtonHoldThreshold, forKey: Key.threshold)
        defaults.set(volumeButtonHoldRepeatInterval, forKey: Key.repeatInterval)
        defaults.set(volumeButtonHoldReleaseTimeout, forKey: Key.releaseTimeout)
        defaults.set(volumeButtonHoldRestoreVolume, forKey: Key.restoreVolume)
        defaults.set(volumeButtonHoldUpSkipsForward, forKey: Key.upSkipsForward)
        defaults.set(crossfadeSeconds, forKey: Key.crossfade)
        defaults.set(transitionMode.rawValue, forKey: Key.transitionMode)
        defaults.set(spatializesStereo, forKey: Key.spatialStereo)
        defaults.set(headGesturesEnabled, forKey: Key.headGestures)
        defaults.set(nodAction.rawValue, forKey: Key.nodAction)
        defaults.set(shakeAction.rawValue, forKey: Key.shakeAction)
        defaults.set(headGestureSensitivity, forKey: Key.headSensitivity)
    }

    private enum Key {
        static let skipEnabled = "player.volumeHold.skipEnabled"
        static let threshold = "player.volumeHold.threshold"
        static let repeatInterval = "player.volumeHold.repeatInterval"
        static let releaseTimeout = "player.volumeHold.releaseTimeout"
        static let restoreVolume = "player.volumeHold.restoreVolume"
        static let upSkipsForward = "player.volumeHold.upSkipsForward"
        static let crossfade = "player.crossfadeSeconds"
        static let transitionMode = "player.transitionMode"
        static let spatialStereo = "player.spatializeStereo"
        static let headGestures = "player.headGestures.enabled"
        static let nodAction = "player.headGestures.nod"
        static let shakeAction = "player.headGestures.shake"
        static let headSensitivity = "player.headGestures.sensitivity"
    }
}
