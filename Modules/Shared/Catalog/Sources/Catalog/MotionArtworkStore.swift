//
//  MotionArtworkStore.swift
//  Catalog
//
//  Animated artwork downloaded once and kept on the device: Spotify's Canvas when the user is
//  signed in to Spotify and the track has a Spotify ID, otherwise Apple Music's motion artwork.
//  One video per album, so every track on it shares the file.
//

#if canImport(SwiftUI) // Android: needs MotionArtwork (Models), which is Apple-only for now
import Foundation
import iTunesKit
import Models
import Utilities

public actor MotionArtworkStore {
    /// Fetches the track's Spotify Canvas URL, finding the track by name when there is no Spotify
    /// ID; `nil` when signed out or the track has none.
    public typealias CanvasLookup = @Sendable (MotionArtworkRequest) async -> URL?
    /// Spotify's search results for a query, for finding a song's cover.
    public typealias CoverLookup = @Sendable (String) async -> [(title: String, artists: [String], cover: URL?)]

    /// Kept under this; the least recently played videos go first.
    static let budget: Int64 = 300 * 1024 * 1024
    /// An album with no animated artwork is not asked about again for a week.
    static let missRetryInterval: TimeInterval = 7 * 24 * 60 * 60

    nonisolated let directory: URL
    private let canvasLookup: CanvasLookup?
    private let coverLookup: CoverLookup?
    private let itunes = iTunesKit()
    private var inFlight: [String: Task<URL?, Never>] = [:]

    public init(coverLookup: CoverLookup? = nil, canvasLookup: CanvasLookup?) {
        self.coverLookup = coverLookup
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = base.appendingPathComponent("MotionArtwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        self.canvasLookup = canvasLookup
    }

    /// What the views use.
    public nonisolated var source: MotionArtworkSource {
        MotionArtworkSource(
            cachedVideo: { [self] in cachedVideo(for: $0) },
            fetch: { [self] in await fetch($0) },
            cover: { [self] in await cover($0) }
        )
    }

    // MARK: Cache

    nonisolated func cachedVideo(for request: MotionArtworkRequest) -> URL? {
        let file = videoURL(Self.key(request))
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        // Marks it recently used, for the eviction below.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
        return file
    }

    /// One video per album: the album when it is known, the track otherwise.
    nonisolated static func key(_ request: MotionArtworkRequest) -> String {
        // ponytail: "v2" retires the videos kept from the lookup that took any release of the artist.
        let name = "v2|\(request.artist)|\(request.album ?? request.title)"
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        // FNV-1a: stable across launches, unlike `hashValue`.
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in name.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01B3
        }
        return String(hash, radix: 16)
    }

    private nonisolated func videoURL(_ key: String) -> URL {
        directory.appendingPathComponent("\(key).mp4")
    }

    private nonisolated func missURL(_ key: String) -> URL {
        // ponytail: `.miss2`, not `.miss`, so the misses the single-release lookup wrote (it missed
        // most albums) are ignored rather than holding those albums back for a week. Bump again if
        // the lookup changes what it can find.
        directory.appendingPathComponent("\(key).miss2")
    }

    // MARK: Cover

    private var covers: [String: URL?] = [:]

    /// The Apple Music cover (1000²) for the song, when a result is surely it: the artist must match
    /// and so must the title, once YouTube's "(Official Video)" and "- Topic" are taken off. A wrong
    /// cover is worse than a video frame, so anything less returns `nil`.
    func cover(_ request: MotionArtworkRequest) async -> URL? {
        let key = "c1|" + Self.key(MotionArtworkRequest(title: request.title, artist: request.artist))
        if let known = covers[key] { return known }
        let artist = Self.clean(request.artist), title = Self.clean(request.title)
        guard !artist.isEmpty, !title.isEmpty else { return nil }
        func matches(_ name: String, _ song: String) -> Bool {
            let a = Self.clean(name), t = Self.clean(song)
            return (a.contains(artist) || artist.contains(a)) && (t == title || t.contains(title) || title.contains(t))
        }
        // Apple Music first, which serves 1000²; Spotify's covers stop at 640².
        var url: URL?
        if let results = try? await itunes.searchSongs(term: "\(title) \(artist)"),
           let match = results.first(where: { $0.artworkUrl100 != nil && matches($0.artistName ?? "", $0.trackName ?? "") })
        {
            url = match.artworkUrl100.flatMap { string in
                URL(string: string.replacingOccurrences(of: #"\d+x\d+bb"#, with: "1000x1000bb", options: .regularExpression))
            }
        }
        if url == nil, let candidates = await coverLookup?("\(title) \(artist)") {
            url = candidates.first { candidate in
                candidate.cover != nil && candidate.artists.contains { matches($0, candidate.title) }
            }?.cover
        }
        covers[key] = url
        if let url { PerfLog.info("Cover: Apple Music cover for '\(request.title)' by '\(request.artist)': \(url.lastPathComponent)") }
        return url
    }

    /// Lowercased, accents off, without bracketed asides or the words YouTube adds to names.
    nonisolated static func clean(_ text: String) -> String {
        var s = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        s = s.replacingOccurrences(of: #"[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        for word in [" - topic", "vevo", " official", " - official video", " - official audio", " - lyric video"] {
            s = s.replacingOccurrences(of: word, with: "")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Fetch

    func fetch(_ request: MotionArtworkRequest) async -> URL? {
        if let cached = cachedVideo(for: request) { return cached }
        let key = Self.key(request)
        if let task = inFlight[key] { return await task.value }
        if let missed = try? FileManager.default.attributesOfItem(atPath: missURL(key).path)[.modificationDate] as? Date,
           Date().timeIntervalSince(missed) < Self.missRetryInterval
        {
            return nil
        }

        let task = Task { await download(request, key: key) }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        return result
    }

    private func download(_ request: MotionArtworkRequest, key: String) async -> URL? {
        var data: Data?
        if let canvas = await canvasLookup?(request) {
            // Decoration: the OS serves it after the song's audio on a starved link.
            var get = URLRequest(url: canvas)
            get.networkServiceType = .background
            data = try? await URLSession.shared.data(for: get).0
            PerfLog.info("MotionArtwork: Spotify Canvas for '\(request.title)' (\(data?.count ?? 0) bytes)")
        }
        // The album name finds the album's video; the title is the fallback for a row whose album is
        // missing or named the way YouTube files it rather than Apple.
        var failed = false
        let terms = [request.album, request.title].compactMap { $0 }.reduce(into: [String]()) { terms, name in
            if !terms.contains(name) { terms.append(name) }
        }
        for name in terms where data == nil {
            do {
                if let resolution = try await itunes.resolveMotionArtwork(term: "\(name) \(request.artist)", artist: request.artist, title: request.title, album: request.album) {
                    data = try await Self.downloadHLS(resolution.sourceURL)
                    PerfLog.info("MotionArtwork: Apple Music motion artwork for '\(name)' (\(data?.count ?? 0) bytes)")
                }
            } catch {
                failed = true
                PerfLog.warning("MotionArtwork: Apple Music lookup for '\(name)' failed: \(error.localizedDescription)")
            }
        }

        guard let data, !data.isEmpty else {
            // Only a clean "no video" is remembered. A lookup that failed (offline, a timeout) is
            // asked again next play rather than written off for a week.
            if !failed {
                PerfLog.info("MotionArtwork: none for '\(request.album ?? request.title)' by '\(request.artist)'")
                FileManager.default.createFile(atPath: missURL(key).path, contents: nil)
            }
            return nil
        }
        let file = videoURL(key)
        do {
            try data.write(to: file, options: .atomic)
        } catch {
            return nil
        }
        evictIfNeeded()
        return file
    }

    /// Apple's motion artwork is HLS with fragmented MP4 segments. The initialisation segment
    /// followed by the media segments is itself a playable fragmented MP4, so one variant is
    /// fetched and joined into a single file — simpler than an offline asset download, and one
    /// file per album to keep and evict.
    ///
    /// Some of these videos run minutes long; the first `maxDuration` seconds loop well enough as
    /// a background and keep a file near 15 MB instead of 50.
    static func downloadHLS(_ playlist: URL, maxDuration: Double = 60) async throws -> Data? {
        let text = try await String(decoding: URLSession.shared.data(from: playlist).0, as: UTF8.self)
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }

        // A multivariant playlist: HEVC near 2 Mbit/s (664×886, as sharp for less), else H.264
        // near 1.5 Mbit/s.
        if lines.contains(where: { $0.hasPrefix("#EXT-X-STREAM-INF") }) {
            var variants: [(bandwidth: Int, isHEVC: Bool, url: URL)] = []
            for (index, line) in lines.enumerated() where line.hasPrefix("#EXT-X-STREAM-INF") {
                guard index + 1 < lines.count, let url = URL(string: lines[index + 1], relativeTo: playlist) else { continue }
                let bandwidth = line.range(of: #"(?<![A-Z-])BANDWIDTH=(\d+)"#, options: .regularExpression)
                    .flatMap { Int(line[$0].split(separator: "=").last ?? "") } ?? 0
                variants.append((bandwidth, line.contains("hvc1"), url))
            }
            let hevc = variants.filter(\.isHEVC)
            let pool = hevc.isEmpty ? variants : hevc
            let target = hevc.isEmpty ? 1_500_000 : 2_000_000
            guard let best = pool.min(by: { abs($0.bandwidth - target) < abs($1.bandwidth - target) }) else { return nil }
            return try await downloadHLS(best.url.absoluteURL, maxDuration: maxDuration)
        }

        guard let mapLine = lines.first(where: { $0.hasPrefix("#EXT-X-MAP") }),
              let range = mapLine.range(of: #"URI="([^"]+)""#, options: .regularExpression),
              let initURL = URL(string: String(mapLine[range].dropFirst(5).dropLast()), relativeTo: playlist)
        else { return nil }

        // Segments up to the duration cap, in order.
        var segments: [URL] = []
        var duration = 0.0
        var nextDuration = 0.0
        for line in lines {
            if line.hasPrefix("#EXTINF:") {
                nextDuration = Double(line.dropFirst("#EXTINF:".count).split(separator: ",").first ?? "") ?? 0
            } else if !line.isEmpty, !line.hasPrefix("#"), let url = URL(string: line, relativeTo: playlist) {
                guard duration < maxDuration else { break }
                segments.append(url.absoluteURL)
                duration += nextDuration
            }
        }

        // Byte-range playlists (`#EXT-X-BYTERANGE`) name one file for the init segment and every
        // media segment: that file is already the whole video, so it is fetched once.
        if Set(segments) == [initURL.absoluteURL] {
            return try await URLSession.shared.data(from: initURL.absoluteURL).0
        }

        // Fetched a few at a time, then joined in playlist order.
        var parts = [Data?](repeating: nil, count: segments.count)
        try await withThrowingTaskGroup(of: (Int, Data).self) { group in
            var next = 0
            func enqueue() {
                guard next < segments.count else { return }
                let index = next, url = segments[index]
                next += 1
                group.addTask { (index, try await URLSession.shared.data(from: url).0) }
            }
            for _ in 0 ..< 6 { enqueue() }
            while let (index, data) = try await group.next() {
                parts[index] = data
                enqueue()
            }
        }

        var file = try await URLSession.shared.data(from: initURL.absoluteURL).0
        for part in parts {
            guard let part else { return nil }
            file.append(part)
        }
        return file
    }

    private func evictIfNeeded() {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)
            .filter({ $0.pathExtension == "mp4" })
        else { return }
        let entries = files.compactMap { url -> (url: URL, size: Int64, used: Date)? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return (url, Int64(values.fileSize ?? 0), values.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.size }
        for entry in entries.sorted(by: { $0.used < $1.used }) where total > Self.budget {
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }
}
#endif
