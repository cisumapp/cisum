//
//  MainThreadWatchdog.swift
//  Utilities
//
//  Logs every time the main thread stops answering long enough to be felt.
//

import Foundation

/// A background thread that pings the main queue and logs how long the answer took when it is
/// late: `[HITCH]` from 100 ms (a visible stutter), `[HANG]` from 500 ms (a frozen UI).
///
/// The log lines are timestamped like everything else, so a hitch reads in context: grep
/// `\[HITCH\]\|\[HANG\]\|\[START` and the stutter sits next to the playback start it hurt.
///
/// ponytail: one ping per 100 ms, so a hitch shorter than the ping interval can be under-measured
/// by up to 100 ms; Instruments' Hangs track is the precise tool when a number here needs one.
public enum MainThreadWatchdog {
    public static let hitchThreshold: Duration = .milliseconds(100)
    public static let hangThreshold: Duration = .milliseconds(500)

    private static let startOnce: Void = {
        let thread = Thread {
            while true {
                let sent = ContinuousClock.now
                let answered = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { answered.signal() }
                if answered.wait(timeout: .now() + .milliseconds(100)) == .timedOut {
                    answered.wait()
                    let blocked = ContinuousClock.now - sent
                    let ms = Int(blocked.components.seconds * 1000 + blocked.components.attoseconds / 1_000_000_000_000_000)
                    if blocked >= hangThreshold {
                        PerfLog.error("[HANG] main thread blocked \(ms) ms")
                    } else if blocked >= hitchThreshold {
                        PerfLog.warning("[HITCH] main thread blocked \(ms) ms")
                    }
                }
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
        thread.name = "cisum.MainThreadWatchdog"
        thread.qualityOfService = .utility
        thread.start()
    }()

    /// Starts watching. Idempotent.
    public static func start() {
        _ = startOnce
    }
}
