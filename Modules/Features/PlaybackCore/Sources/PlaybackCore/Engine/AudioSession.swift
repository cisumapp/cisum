#if canImport(AVFoundation) // Apple audio stack. Android: Media3 engine in Kotlin; analysis is phase 5 (docs/ANDROID-ARCHITECTURE.md)
//
//  AudioSession.swift
//  Player
//
//  The single place the audio session is configured.
//

import Foundation
import Utilities

#if canImport(AVFAudio) && !os(macOS)
import AVFAudio

/// Configures and observes the shared audio session.
///
/// **One configuration point, deliberately.** The previous implementation set the category in two
/// separate files (`PlaybackEngine` and a `PlayerViewModel` extension), which meant whichever ran
/// last won and interruption handling was split across both.
@MainActor
public enum AudioSession {
    /// Configures for long-form music playback. Idempotent; safe to call more than once.
    ///
    /// Why this exact configuration (Spotify uses the same):
    /// - `.playback`: audio keeps going with the screen locked and the app in the background
    ///   (needs `UIBackgroundModes: audio`, set in iOS/cisum/Info.plist), and ignores the silent switch.
    /// - no `.mixWithOthers`: a mixing session is not the "Now Playing app", so the lock screen,
    ///   Control Centre and headphone buttons would not target cisum, and Siri could not resume it.
    /// - `.longFormAudio` policy: routes to AirPlay 2 / long-form outputs and tells the system this
    ///   is music the user will want back after an interruption.
    /// - Not `.moviePlayback` or `.spokenAudio` mode: those change ducking and EQ behaviour.
    /// Activation stays lazy (see `activate()`); an interruption is handled in
    /// `PlayerViewModel.handleAudioSession`, which resumes only when the system says `.shouldResume`.
    public static func configure() {
        do {
            try AVAudioSession.sharedInstance().setCategory(
                .playback,
                mode: .default,
                policy: .longFormAudio
            )
        } catch {
            PerfLog.error("Could not configure the audio session: \(error.localizedDescription)")
        }
    }

    /// Where activation and deactivation actually run.
    ///
    /// `setActive` blocks until the audio server answers, and iOS flags a call on the main thread as
    /// a "Hang Risk" runtime issue (it also is one: the call can take hundreds of milliseconds while
    /// the route settles). A serial queue keeps activate/deactivate in the order they were asked for.
    private static let queue = DispatchQueue(label: "cisum.audio-session", qos: .userInitiated)

    /// The call that talks to the audio server. Replaceable so a test can see which thread it runs on.
    nonisolated(unsafe) static var applyActive: @Sendable (Bool) throws -> Void = { active in
        if active {
            try AVAudioSession.sharedInstance().setActive(true)
        } else {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// Activates the session.
    ///
    /// Called at the moment playback actually starts rather than at launch, so cisum does not
    /// interrupt whatever else the user is listening to just by being opened. Returns immediately;
    /// the activation completes on a background queue (AVPlayer also activates the session itself
    /// when it starts, so playback does not wait on this).
    public static func activate() {
        let apply = applyActive
        queue.async {
            do {
                try apply(true)
            } catch {
                PerfLog.error("Could not activate the audio session: \(error.localizedDescription)")
            }
        }
    }

    public static func deactivate() {
        let apply = applyActive
        queue.async {
            try? apply(false)
        }
    }

    /// What the system did to the session.
    public enum Event: Sendable {
        /// Another app or a call took the audio (the system has already paused the player).
        case interruptionBegan
        /// The interruption is over and the system says playback may resume (`.shouldResume`).
        case interruptionEndedShouldResume
        /// The interruption is over and the system does not suggest resuming.
        case interruptionEnded
        /// The output device went away (headphones unplugged); stay paused.
        case routeLost
    }

    /// Observes interruptions (a phone call, Siri, another app's audio) and route changes.
    ///
    /// Resumption is only suggested when the system sets `.shouldResume`; honouring that rather
    /// than always resuming is what stops music restarting after the user deliberately paused it
    /// via another app. This is the Spotify behaviour: an interruption pauses, and when it ends
    /// with `.shouldResume` the song carries on by itself.
    public static func observe(onEvent: @escaping @MainActor (Event) -> Void) -> [NSObjectProtocol] {
        let center = NotificationCenter.default

        let interruption = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { notification in
            // Read everything out of the notification here, in the nonisolated callback.
            // `Notification` is not Sendable, so carrying it into the isolated closure below is a
            // data-race diagnostic under Swift 6; these two scalars are fine to hand over.
            guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw)
            else { return }

            let shouldResume = (notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                .map { AVAudioSession.InterruptionOptions(rawValue: $0).contains(.shouldResume) }
                ?? false

            MainActor.assumeIsolated {
                switch type {
                case .began:
                    onEvent(.interruptionBegan)
                case .ended:
                    onEvent(shouldResume ? .interruptionEndedShouldResume : .interruptionEnded)
                @unknown default:
                    break
                }
            }
        }

        let route = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { notification in
            guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
                  reason == .oldDeviceUnavailable
            else { return }

            // Headphones pulled out. Pausing is the expected behaviour; continuing on the speaker
            // is the thing users complain about.
            MainActor.assumeIsolated { onEvent(.routeLost) }
        }

        return [interruption, route]
    }
}

#else

/// macOS has no `AVAudioSession`; the system manages routing itself.
@MainActor
public enum AudioSession {
    public static func configure() {}
    public static func activate() {}
    public static func deactivate() {}

    public enum Event: Sendable { case interruptionBegan, interruptionEndedShouldResume, interruptionEnded, routeLost }

    public static func observe(onEvent _: @escaping @MainActor (Event) -> Void) -> [NSObjectProtocol] {
        []
    }
}

#endif
#endif
