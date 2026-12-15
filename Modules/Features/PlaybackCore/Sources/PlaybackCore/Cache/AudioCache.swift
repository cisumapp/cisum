#if canImport(AVFoundation) // Apple audio stack. Android: Media3 engine in Kotlin; analysis is phase 5 (docs/ANDROID-ARCHITECTURE.md)
//
//  AudioCache.swift
//  PlaybackCore
//
//  Progressive audio, fetched in bounded ranges and kept on disk, served to AVPlayer through a
//  resource loader. Design and measurements: docs/plans/audio-cache.md.
//

import AVFoundation
import CryptoKit
import Foundation
import os
import ProviderSDK
import UniformTypeIdentifiers
import Utilities

/// Hands AVPlayer assets whose bytes come from disk first and the network second.
///
/// AVPlayer gets a `cisum-cache://` URL it cannot load itself, so it asks the loader for every byte.
/// The loader fetches in ranges of at most `chunkSize` (googlevideo serves bounded ranges at line
/// rate; left to itself AVFoundation opens one long request, measured at 3–7 s before the first
/// sound), writes them to disk, and answers from disk next time.
///
/// Entries are keyed by track identity and rendition (`AudioCacheKey`), never by URL: googlevideo
/// URLs change on every resolve, the bytes behind them do not.
public final class AudioCache: Sendable {
    public static let shared = AudioCache(directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("AudioCache", isDirectory: true))

    /// Disk budget. Least recently played entries go first once it is exceeded.
    public static let budget: Int64 = 512 * 1024 * 1024

    let store: AudioCacheStore
    /// Keys whose bytes are all on disk, as each one completes. One consumer: the analyzer.
    let completions: AsyncStream<String>
    /// The keys of the last assets made: the two decks. Never evicted.
    private let recentKeys = OSAllocatedUnfairLock(initialState: [String]())

    init(directory: URL) {
        let (completions, continuation) = AsyncStream.makeStream(of: String.self, bufferingPolicy: .bufferingNewest(64))
        self.completions = completions
        store = AudioCacheStore(directory: directory, onComplete: { continuation.yield($0) })
    }

    /// The cache key for a candidate, or `nil` when its stream must not be cached: HLS (segment
    /// playlists, a different design) and streams the plugin marks single-use.
    public static func key(for candidate: PlaybackCandidate) -> String? {
        key(sourceID: candidate.sourceID, trackID: candidate.sourceTrackID, stream: candidate.stream)
    }

    static func key(sourceID: String, trackID: String, stream: SourceStream) -> String? {
        guard stream.kind == .direct, stream.isCacheable, stream.url.scheme?.hasPrefix("http") == true else { return nil }
        let query = URLComponents(url: stream.url, resolvingAgainstBaseURL: false)?.queryItems
        // A rendition per file: an AAC and an Opus of one track must never share an entry.
        let rendition = query?.first { $0.name == "itag" }?.value
            ?? [stream.mimeType, stream.bitrate.map(String.init)].compactMap { $0 }.joined(separator: "-")
        return "\(sourceID)|\(trackID)#\(rendition)"
    }

    /// An asset for `stream` served through the cache under `key`.
    ///
    /// `onRefused` runs once if the server answers a range with HTTP 403 after the asset was made. A
    /// stream can serve its first chunk and refuse every later one (googlevideo caps some URLs at
    /// about a fifth of the file); AVPlayer plays what it has buffered and then stalls without ever
    /// reporting a failure, so the loader says so itself.
    public func asset(for stream: SourceStream, key: String, onRefused: (@Sendable () -> Void)? = nil) -> AVURLAsset {
        recentKeys.withLock { keys in
            keys.removeAll { $0 == key }
            keys.append(key)
            keys = Array(keys.suffix(2))
        }
        var components = URLComponents()
        components.scheme = AudioCacheLoader.scheme
        components.host = "audio"
        components.path = "/" + AudioCacheStore.fileName(for: key)
        let asset = AVURLAsset(url: components.url!)
        let loader = AudioCacheLoader(key: key, stream: stream, store: store, onRefused: onRefused)
        asset.resourceLoader.setDelegate(loader, queue: AudioCacheLoader.queue)
        // The resource loader holds its delegate weakly: the asset keeps it alive instead.
        objc_setAssociatedObject(asset, &AudioCacheLoader.associationKey, loader, .OBJC_ASSOCIATION_RETAIN)

        let protected = recentKeys.withLock { $0 }
        Task { [store] in await store.evict(toFit: Self.budget, protecting: Set(protected)) }
        return asset
    }

    /// What the disk holds for `key`, for the start trace: `hit`, `partial 40%` or `miss`.
    public func state(for key: String) -> String {
        store.peek(key)
    }
}

// MARK: - Store

/// The files: `<hash>.audio` holds a contiguous prefix of the stream from byte 0, `<hash>.json` its
/// total length and type. The prefix's length is the file's size, and it only ever grows by whole
/// chunks, so a crash mid-write is trimmed back to the last whole chunk on the next read.
///
/// ponytail: a contiguous prefix only. A seek past it streams from the network and is not kept;
/// sparse spans (plan §4, Milestone 4) if forward seeks measure slow.
actor AudioCacheStore {
    struct Meta: Codable, Equatable {
        let total: Int64
        let contentType: String
    }

    nonisolated let directory: URL
    private let session: URLSession
    /// Told when an entry's last byte lands on disk.
    private let onComplete: @Sendable (String) -> Void
    /// One fetch per chunk: a second reader of a chunk in flight awaits the same task.
    private var inFlight: [String: Task<Data, Error>] = [:]
    private var metas: [String: Meta] = [:]

    init(directory: URL, session: URLSession = .shared, onComplete: @escaping @Sendable (String) -> Void = { _ in }) {
        self.directory = directory
        self.session = session
        self.onComplete = onComplete
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    static func fileName(for key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    nonisolated func audioURL(_ key: String) -> URL { directory.appendingPathComponent(Self.fileName(for: key) + ".audio") }
    nonisolated func metaURL(_ key: String) -> URL { directory.appendingPathComponent(Self.fileName(for: key) + ".json") }
    /// What the analyzer learned about this entry's audio. Lives and is evicted with it.
    nonisolated func analysisURL(_ key: String) -> URL { directory.appendingPathComponent(Self.fileName(for: key) + ".analysis") }

    /// Range size: 256 KB, about 16 s of 128 kbps audio. It was 1 MB, which on a lossy link
    /// (Network Link Conditioner's Very Bad Network: 10% loss, 500 ms) never arrived: TCP manages
    /// ~90 kbps there, so a 1 MB range needed ~90 s and every one timed out, and the first sound
    /// waits on the whole first range. On a good link a range is a ~100 ms round trip either way.
    static func chunkSize(for url: URL) -> Int64 { 256 * 1024 }

    nonisolated func peek(_ key: String) -> String {
        guard let data = try? Data(contentsOf: metaURL(key)), let meta = try? JSONDecoder().decode(Meta.self, from: data),
              let size = Self.size(of: audioURL(key)), size > 0
        else { return "miss" }
        return size >= meta.total ? "hit" : "partial \(size * 100 / max(meta.total, 1))%"
    }

    private static func size(of url: URL) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
    }

    /// Length and type: from the index, or from the first chunk's response (which doubles as the
    /// probe that the URL works with its headers).
    func meta(for key: String, stream: SourceStream) async throws -> Meta {
        if let meta = metas[key] { return meta }
        if let data = try? Data(contentsOf: metaURL(key)), let meta = try? JSONDecoder().decode(Meta.self, from: data) {
            metas[key] = meta
            touch(key)
            return meta
        }
        _ = try await chunk(0, key: key, stream: stream)
        guard let meta = metas[key] else { throw URLError(.cannotParseResponse) }
        return meta
    }

    /// The bytes of chunk `index`: from disk when the prefix covers it, else fetched (once, however
    /// many readers ask) and appended when it extends the prefix.
    func chunk(_ index: Int64, key: String, stream: SourceStream) async throws -> Data {
        let size = Self.chunkSize(for: stream.url)
        let start = index * size
        if let meta = metas[key], let data = readPrefix(key, from: start, length: min(size, meta.total - start)) {
            return data
        }
        let id = "\(key)@\(index)"
        if let running = inFlight[id] { return try await running.value }
        let task = Task { try await fetch(index, key: key, stream: stream) }
        inFlight[id] = task
        defer { inFlight[id] = nil }
        return try await task.value
    }

    private func fetch(_ index: Int64, key: String, stream: SourceStream) async throws -> Data {
        let size = Self.chunkSize(for: stream.url)
        let start = index * size
        var request = URLRequest(url: stream.url)
        for (field, value) in stream.headers { request.setValue(value, forHTTPHeaderField: field) }
        let end = metas[key].map { min(start + size, $0.total) - 1 } ?? (start + size - 1)
        request.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")

        // A range that goes silent for 30 s is a stalled connection, not a slow one: a fresh
        // connection beats waiting out the 60 s default. Two retries. Not shorter: on a lossy link
        // TCP backs off 1, 2, 4, 8 s between resends, so 15 s cut off ranges that were still alive.
        request.timeoutInterval = 30
        // HTTP/3 (QUIC) from the first byte: it recovers lost packets without stalling the range.
        request.assumesHTTP3Capable = true
        let began = ContinuousClock.now
        var attempt = 0
        let (data, response): (Data, URLResponse)
        while true {
            do {
                (data, response) = try await session.data(for: request, delegate: FetchTimings(label: "#\(index) \(Self.label(key))"))
                break
            } catch let error as URLError where attempt < 2 && [.timedOut, .networkConnectionLost].contains(error.code) {
                attempt += 1
                PerfLog.warning("[CACHE] fetch #\(index) \(error.code == .timedOut ? "stalled" : "dropped"), retry \(attempt) (\(Self.label(key)))")
            }
        }
        let ms = PlaybackStartTrace.ms(ContinuousClock.now - began)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 206 || status == 200 else {
            PerfLog.error("[CACHE] fetch #\(index) HTTP \(status) after \(ms) ms (\(Self.label(key))): URL expired or refused")
            throw URLError(.badServerResponse, userInfo: ["status": status])
        }
        let total = Self.total(from: response as! HTTPURLResponse, bodyCount: data.count, start: start)
        let mbps = ms > 0 ? String(format: "%.1f", Double(data.count) * 8 / Double(ms) / 1000) : "∞"
        PerfLog.info("[CACHE] fetch #\(index) \(data.count / 1024) KB in \(ms) ms (\(mbps) Mbps) \(Self.label(key))")

        if let meta = metas[key], meta.total != total {
            // A different file under the same key: never splice. Drop the entry; the next read refetches.
            PerfLog.warning("[CACHE] length changed \(meta.total) → \(total) (\(Self.label(key))): entry dropped")
            remove(key)
            throw URLError(.cannotDecodeContentData)
        }
        if metas[key] == nil {
            let type = Self.contentType(for: stream.mimeType)
            let meta = Meta(total: total, contentType: type)
            metas[key] = meta
            try? JSONEncoder().encode(meta).write(to: metaURL(key))
        }
        // A 200 is the whole file whatever was asked: keep only this chunk of it.
        var body = status == 200 ? data.subdata(in: Int(start) ..< min(Int(start + size), data.count)) : data
        if index == 0, FragmentedMP4.zeroDeclaredDurations(&body) > 0 {
            PerfLog.info("[CACHE] fMP4 header: moov durations zeroed \(Self.label(key))")
        }
        append(body, at: start, key: key)
        return body
    }

    /// Bytes `[from, from + length)` if the prefix on disk covers them.
    private func readPrefix(_ key: String, from offset: Int64, length: Int64) -> Data? {
        guard length > 0, let handle = try? FileHandle(forReadingFrom: audioURL(key)) else { return nil }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd(), end >= UInt64(offset + length) else { return nil }
        try? handle.seek(toOffset: UInt64(offset))
        return try? handle.read(upToCount: Int(length))
    }

    /// Writes a chunk when it extends the prefix; anything else is not kept.
    private func append(_ data: Data, at offset: Int64, key: String) {
        let url = audioURL(key)
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd() else { return }
        let from = UInt64(offset), to = from + UInt64(data.count)
        // Already on disk, or a gap before it (a seek past the prefix): nothing to write.
        guard end < to, end >= from else { return }
        // A partial chunk from an interrupted write is rewritten whole.
        if end > from { try? handle.truncate(atOffset: from) }
        try? handle.seek(toOffset: from)
        try? handle.write(contentsOf: data)
        touch(key)
        if let total = metas[key]?.total, to >= UInt64(total) {
            PerfLog.info("[CACHE] complete \(total / 1024) KB \(Self.label(key))")
            onComplete(key)
        }
    }

    /// Marks an entry used, for LRU.
    private func touch(_ key: String) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: metaURL(key).path)
    }

    private func remove(_ key: String) {
        metas[key] = nil
        try? FileManager.default.removeItem(at: audioURL(key))
        try? FileManager.default.removeItem(at: metaURL(key))
        try? FileManager.default.removeItem(at: analysisURL(key))
    }

    /// Deletes least recently used entries until the cache fits `budget`. `protecting` names keys in use.
    func evict(toFit budget: Int64, protecting: Set<String>) {
        let keep = Set(protecting.map(Self.fileName(for:)))
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return }
        struct Entry { var name: String; var bytes: Int64 = 0; var used = Date.distantPast }
        var entries: [String: Entry] = [:]
        for file in files {
            let name = file.deletingPathExtension().lastPathComponent
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            var entry = entries[name] ?? Entry(name: name)
            entry.bytes += Int64(values?.fileSize ?? 0)
            if file.pathExtension == "json" { entry.used = values?.contentModificationDate ?? .distantPast }
            entries[name] = entry
        }
        var total = entries.values.reduce(0) { $0 + $1.bytes }
        guard total > budget else { return }
        for entry in entries.values.sorted(by: { $0.used < $1.used }) where total > budget && !keep.contains(entry.name) {
            try? fm.removeItem(at: directory.appendingPathComponent(entry.name + ".audio"))
            try? fm.removeItem(at: directory.appendingPathComponent(entry.name + ".json"))
            try? fm.removeItem(at: directory.appendingPathComponent(entry.name + ".analysis"))
            metas = metas.filter { Self.fileName(for: $0.key) != entry.name }
            total -= entry.bytes
            PerfLog.info("[CACHE] evicted \(entry.bytes / 1024) KB (now \(total / 1_048_576) MB of \(budget / 1_048_576) MB)")
        }
    }

    static func total(from response: HTTPURLResponse, bodyCount: Int, start: Int64) -> Int64 {
        // "bytes 0-1048575/3263000"
        if let range = response.value(forHTTPHeaderField: "Content-Range"), let slash = range.lastIndex(of: "/"),
           let total = Int64(range[range.index(after: slash)...])
        {
            return total
        }
        return response.statusCode == 200 ? Int64(bodyCount) : start + Int64(bodyCount)
    }

    static func contentType(for mimeType: String?) -> String {
        let base = mimeType?.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "audio/mp4"
        return UTType(mimeType: base)?.identifier ?? UTType.mpeg4Audio.identifier
    }

    /// `youtube_music|J7p4bzqLvCw#140` → `J7p4bzqLvCw#140`, short enough for a log line.
    static func label(_ key: String) -> String {
        key.split(separator: "|").last.map(String.init) ?? key
    }
}

// MARK: - Loader

/// Answers AVFoundation's requests for one asset. Each request runs as its own task, cancelled when
/// AVFoundation cancels the request (it does, often, while it probes and seeks).
final class AudioCacheLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let scheme = "cisum-cache"
    static let queue = DispatchQueue(label: "cisum.AudioCacheLoader")
    nonisolated(unsafe) static var associationKey: UInt8 = 0

    let key: String
    let stream: SourceStream
    let store: AudioCacheStore
    private let onRefused: (@Sendable () -> Void)?
    private let reportedRefusal = OSAllocatedUnfairLock(initialState: false)
    private let tasks = OSAllocatedUnfairLock(initialState: [ObjectIdentifier: Task<Void, Never>]())

    init(key: String, stream: SourceStream, store: AudioCacheStore, onRefused: (@Sendable () -> Void)? = nil) {
        self.key = key
        self.stream = stream
        self.store = store
        self.onRefused = onRefused
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        let id = ObjectIdentifier(loadingRequest)
        let request = UncheckedRequest(value: loadingRequest)
        let task = Task { [self] in
            await serve(request.value)
            _ = tasks.withLock { $0.removeValue(forKey: id) }
        }
        tasks.withLock { $0[id] = task }
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        tasks.withLock { $0.removeValue(forKey: ObjectIdentifier(loadingRequest)) }?.cancel()
    }

    private func serve(_ request: AVAssetResourceLoadingRequest) async {
        let began = ContinuousClock.now
        do {
            let meta = try await store.meta(for: key, stream: stream)
            if let info = request.contentInformationRequest {
                info.contentType = meta.contentType
                info.contentLength = meta.total
                info.isByteRangeAccessSupported = true
            }
            guard let wanted = request.dataRequest else {
                request.finishLoading()
                return
            }
            let size = AudioCacheStore.chunkSize(for: stream.url)
            let first = wanted.requestedOffset
            var offset = wanted.currentOffset
            let end = wanted.requestsAllDataToEndOfResource
                ? meta.total
                : min(wanted.requestedOffset + Int64(wanted.requestedLength), meta.total)
            while offset < end {
                try Task.checkCancellation()
                let index = offset / size
                // Read one range ahead on a second connection: on a lossy link each connection
                // gets its own (small) share, so two in flight roughly double the rate.
                if (index + 1) * size < meta.total {
                    Task { [store, key, stream] in _ = try? await store.chunk(index + 1, key: key, stream: stream) }
                }
                let chunk = try await store.chunk(index, key: key, stream: stream)
                let from = Int(offset - index * size)
                let to = min(chunk.count, Int(end - index * size))
                guard from < to else { throw URLError(.cannotDecodeContentData) }
                wanted.respond(with: chunk.subdata(in: from ..< to))
                offset += Int64(to - from)
            }
            request.finishLoading()
            // Only the bigger reads: AVFoundation's 2-byte probes would drown the log.
            if end - first > 64 * 1024 {
                PerfLog.info("[CACHE] served \(first)-\(end) (\((end - first) / 1024) KB) in \(PlaybackStartTrace.ms(ContinuousClock.now - began)) ms \(AudioCacheStore.label(key))")
            }
        } catch is CancellationError {
            // AVFoundation cancelled it: nothing to answer.
        } catch {
            PerfLog.error("[CACHE] request failed after \(PlaybackStartTrace.ms(ContinuousClock.now - began)) ms (\(AudioCacheStore.label(key))): \(error.localizedDescription)")
            request.finishLoading(with: error)
            let status = (error as NSError).userInfo["status"] as? Int
            if status == 403, !reportedRefusal.withLock({ let was = $0; $0 = true; return was }) { onRefused?() }
        }
    }
}

/// AVFoundation's loading request crosses into the serving task; AVFoundation allows answering it
/// from any thread.
private struct UncheckedRequest: @unchecked Sendable {
    let value: AVAssetResourceLoadingRequest
}
#endif

/// Logs where a slow or failed range spent its time — DNS, connect, TLS, waiting for the first
/// byte — and over which protocol, so a stall on a bad link points at its cause.
/// ponytail: diagnostics only; drop once bad-network playback is settled.
private final class FetchTimings: NSObject, URLSessionTaskDelegate {
    let label: String
    init(label: String) { self.label = label }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard metrics.taskInterval.duration > 3 || task.error != nil, let t = metrics.transactionMetrics.last else { return }
        func ms(_ a: Date?, _ b: Date?) -> String {
            guard let a, let b else { return "–" }
            return "\(Int(b.timeIntervalSince(a) * 1000))"
        }
        PerfLog.warning("[CACHE] timings \(label): total \(Int(metrics.taskInterval.duration * 1000)) ms · \(t.networkProtocolName ?? "?") reused=\(t.isReusedConnection) · dns \(ms(t.domainLookupStartDate, t.domainLookupEndDate)) · connect \(ms(t.connectStartDate, t.connectEndDate)) · tls \(ms(t.secureConnectionStartDate, t.secureConnectionEndDate)) · first byte \(ms(t.requestStartDate, t.responseStartDate)) · body \(ms(t.responseStartDate, t.responseEndDate)) · got \(t.countOfResponseBodyBytesReceived) B · error \((task.error as? URLError)?.code.rawValue ?? 0)")
    }
}
