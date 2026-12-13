//
//  PerformanceLogger.swift
//  cisum
//
//  PURPOSE
//  -------
//  Minimal, unified performance logging system for debugging and optimization.
//  Automatically captures file, function, line, and execution time for easy pinpointing.
//
//  USAGE
//  -----
//  import Utilities
//
//  // Simple log with automatic context:
//  PerfLog.trace("Starting operation")
//
//  // Measure execution time:
//  PerfLog.measure("fetch-data") { await fetchData() }
//
//  // Manual timing:
//  let timer = PerfLog.start("complex-operation")
//  defer { PerfLog.end(timer) }
//
//  // Mark significant events:
//  PerfLog.mark("cache-hit")
//

import Foundation
#if canImport(OSLog)
import OSLog
#endif

/// Minimal performance logger that captures file/function/line and timing.
public enum PerfLog {
    /// Log level for filtering output
    public enum Level: Int, Comparable {
        case trace = 0
        case debug = 1
        case info = 2
        case warning = 3
        case error = 4

        public static func < (lhs: Level, rhs: Level) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// Current minimum log level (defaults to .trace in debug, .info in release)
    public nonisolated(unsafe) static var minLevel: Level = {
        #if DEBUG
        return .trace
        #else
        return .info
        #endif
    }()

    /// Called with every line that passes `minLevel`, as well as going to the unified log.
    ///
    /// For tests: lets one assert "this path logs no warning" instead of reading Console. Nil in
    /// the app. May be called from any thread; filter by message because tests run in parallel.
    public nonisolated(unsafe) static var observer: (@Sendable (Level, String) -> Void)?

    // MARK: - Simple Logging

    /// Log a trace message with automatic file/function/line capture
    @inlinable
    public static func trace(
        _ message: @autoclosure () -> String,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) {
        log(message(), level: .trace, file: file, function: function, line: line)
    }

    /// Log a debug message with automatic file/function/line capture
    @inlinable
    public static func debug(
        _ message: @autoclosure () -> String,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) {
        log(message(), level: .debug, file: file, function: function, line: line)
    }

    /// Log an info message with automatic file/function/line capture
    @inlinable
    public static func info(
        _ message: @autoclosure () -> String,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) {
        log(message(), level: .info, file: file, function: function, line: line)
    }

    /// Log a warning message with automatic file/function/line capture
    @inlinable
    public static func warning(
        _ message: @autoclosure () -> String,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) {
        log(message(), level: .warning, file: file, function: function, line: line)
    }

    /// Log an error message with automatic file/function/line capture
    @inlinable
    public static func error(
        _ message: @autoclosure () -> String,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) {
        log(message(), level: .error, file: file, function: function, line: line)
    }

    // MARK: - Performance Timing

    /// Timer for manual performance measurement
    public struct Timer {
        public let name: String
        public let start: ContinuousClock.Instant
        public let file: String
        public let function: String
        public let line: Int

        public init(name: String, start: ContinuousClock.Instant, file: String, function: String, line: Int) {
            self.name = name
            self.start = start
            self.file = file
            self.function = function
            self.line = line
        }
    }

    /// Start a manual performance timer
    @inlinable
    public static func start(
        _ name: String,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) -> Timer {
        Timer(
            name: name,
            start: .now,
            file: file,
            function: function,
            line: line
        )
    }

    /// End a manual performance timer and log the duration
    @inlinable
    public static func end(_ timer: Timer) {
        let duration = timer.start.duration(to: .now)
        let ms = Double(duration.components.seconds) * 1000.0 + Double(duration.components.attoseconds) / 1_000_000_000_000_000.0
        log(
            "\(timer.name) took \(String(format: "%.2f", ms))ms",
            level: .debug,
            file: timer.file,
            function: timer.function,
            line: timer.line
        )
    }

    /// Measure synchronous operation execution time
    @inlinable
    public static func measure<T>(
        _ name: String,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line,
        operation: () throws -> T
    ) rethrows -> T {
        let start = ContinuousClock.Instant.now
        let result = try operation()
        let duration = start.duration(to: .now)
        let ms = Double(duration.components.seconds) * 1000.0 + Double(duration.components.attoseconds) / 1_000_000_000_000_000.0
        log(
            "\(name) took \(String(format: "%.2f", ms))ms",
            level: .debug,
            file: file,
            function: function,
            line: line
        )
        return result
    }

    /// Measure asynchronous operation execution time
    @inlinable
    public static func measure<T>(
        _ name: String,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line,
        operation: () async throws -> T
    ) async rethrows -> T {
        let start = ContinuousClock.Instant.now
        let result = try await operation()
        let duration = start.duration(to: .now)
        let ms = Double(duration.components.seconds) * 1000.0 + Double(duration.components.attoseconds) / 1_000_000_000_000_000.0
        log(
            "\(name) took \(String(format: "%.2f", ms))ms",
            level: .debug,
            file: file,
            function: function,
            line: line
        )
        return result
    }

    /// Mark a significant event (zero-duration)
    @inlinable
    public static func mark(
        _ name: String,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) {
        log("\(name)", level: .debug, file: file, function: function, line: line)
    }

    // MARK: - Internal Implementation

    /// The subsystem every cisum log line is filed under — the app's bundle id, which is also what
    /// the SDKs' loggers use, so one `subsystem == "<bundle id>"` filter shows app and SDK together.
    public static let subsystem = Bundle.main.bundleIdentifier ?? "cisum"

    @usableFromInline
    static func log(
        _ message: @autoclosure () -> String,
        level: Level,
        file: String,
        function: String,
        line: Int
    ) {
        guard level >= minLevel else { return }

        // `#fileID` is "Module/File.swift": the module is the category, so Console.app can filter to
        // one feature (`category:PlaybackCore`) without any call site naming itself.
        let module = file.split(separator: "/").first.map(String.init) ?? "cisum"
        let fileName = (file as NSString).lastPathComponent
        let text = "[\(fileName):\(line) \(function)] \(message())"
        observer?(level, text)

        // The unified log rather than stdout: `print` never reaches Console.app, `log show`, or a
        // device sysdiagnose, and it interleaved with nothing the SDKs wrote. Messages are written to
        // keep signed URLs and tokens out, so they are logged as public.
        #if canImport(OSLog)
        let logger = Logger(subsystem: subsystem, category: module)
        switch level {
        case .trace, .debug: logger.debug("\(text, privacy: .public)")
        case .info: logger.notice("\(text, privacy: .public)")
        case .warning: logger.warning("\(text, privacy: .public)")
        case .error: logger.error("\(text, privacy: .public)")
        }
        #else
        // Android has no unified log. `observer` carries the line to Kotlin (logcat); this launch's
        // lines are also kept for `getLogFileURL`.
        AndroidLogBuffer.shared.append("\(Date().formatted(.iso8601)) [\(module)] \(text)")
        #endif
    }

    // MARK: - Diagnostics

    /// This launch's cisum log, app and SDKs together, written to a file for the share sheet.
    ///
    /// Read back from the unified log, so it holds exactly what Console.app shows for this process.
    /// ponytail: synchronous read of the whole process log; move off the main thread if the Profile
    /// screen ever stutters building its share link.
    public static func getLogFileURL() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cisum-diagnostics.log")
        let lines: [String]
        #if canImport(OSLog)
        do {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            lines = try store.getEntries()
                .compactMap { $0 as? OSLogEntryLog }
                .filter { $0.subsystem == subsystem }
                .map { "\($0.date.formatted(.iso8601)) [\($0.category)] \($0.composedMessage)" }
        } catch {
            lines = ["Could not read the log: \(error.localizedDescription)"]
        }
        #else
        lines = AndroidLogBuffer.shared.lines
        #endif
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

#if !canImport(OSLog)
/// This launch's log lines on Android, capped so a long session can't grow without bound.
/// ponytail: one lock around an array; fine at log rates, a ring buffer if it ever shows in a profile.
final class AndroidLogBuffer: @unchecked Sendable {
    static let shared = AndroidLogBuffer()
    private let lock = NSLock()
    private var storage: [String] = []
    private let cap = 5_000

    func append(_ line: String) {
        lock.lock(); defer { lock.unlock() }
        storage.append(line)
        if storage.count > cap { storage.removeFirst(storage.count - cap) }
    }

    var lines: [String] { lock.lock(); defer { lock.unlock() }; return storage }
}
#endif
