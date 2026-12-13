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

    /// Observes interruptions (a phone call) and route changes (headphones unplugged).
    ///
    /// - Parameter onInterruption: `true` when playback should stop, `false` when it may resume.
    ///   Resumption is only suggested when the system sets `.shouldResume`; honouring that rather
    ///   than always resuming is what stops music restarting after the user deliberately paused it
    ///   via another app.
    public static func observe(onInterruption: @escaping @MainActor (Bool) -> Void) -> [NSObjectProtocol] {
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
                    onInterruption(true)
                case .ended:
                    onInterruption(!shouldResume)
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
            MainActor.assumeIsolated { onInterruption(true) }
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

    public static func observe(onInterruption _: @escaping @MainActor (Bool) -> Void) -> [NSObjectProtocol] {
        []
    }
}

#endif
#endif
