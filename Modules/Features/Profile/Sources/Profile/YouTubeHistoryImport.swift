// Backfills YouTube Music's own history into ListeningHistoryEntry so Rechords works for plays made outside cisum.
import Foundation
import Models
import SwiftData
import YouTubeSDK

public extension ListeningHistoryStore {
    /// Stores plays not already known; returns how many were added. Imports are tagged
    /// `origin = "imported"` and dated to the day the provider shows, at noon, since no clock time exists.
    @discardableResult
    func importPlays(_ plays: [ImportedPlay], calendar: Calendar = .current) -> Int {
        guard let oldest = plays.map(\.day).min() else { return 0 }
        let descriptor = FetchDescriptor<ListeningHistoryEntry>(predicate: #Predicate { $0.startedAt >= oldest })
        let existing = ((try? modelContext.fetch(descriptor)) ?? []).map { (service: $0.streamingService, mediaID: $0.mediaID, startedAt: $0.startedAt) }
        let fresh = HistoryBackfill.newPlays(plays, existing: existing, calendar: calendar)
        for play in fresh {
            let noon = calendar.date(byAdding: .hour, value: 12, to: play.day) ?? play.day
            modelContext.insert(ListeningHistoryEntry(
                mediaID: play.mediaID,
                title: play.title,
                artist: play.artist,
                album: play.album,
                artworkURL: play.artworkURL,
                streamingService: play.streamingService,
                startedAt: noon,
                endedAt: noon,
                listenedSeconds: play.seconds,
                origin: HistoryBackfill.importedOrigin
            ))
        }
        try? modelContext.save()
        return fresh.count
    }
}

public enum YouTubeHistoryImport {
    /// ponytail: a provider history has no listen time, so each play counts as the full track (or 3 min if unknown).
    static let fallbackSeconds: Double = 180

    public static func plays(from sections: [YouTubeMusicSection], now: Date = .now, calendar: Calendar = .current) -> [ImportedPlay] {
        sections.flatMap { section -> [ImportedPlay] in
            guard let day = HistoryBackfill.day(forLabel: section.title, now: now, calendar: calendar) else { return [] }
            return section.items.compactMap { item in
                guard case let .song(song) = item else { return nil }
                return ImportedPlay(
                    mediaID: song.videoId,
                    title: song.title,
                    artist: song.artists.joined(separator: ", "),
                    album: song.album,
                    artworkURL: song.thumbnailURL?.absoluteString,
                    streamingService: "youtube_music",
                    day: day,
                    seconds: song.duration ?? fallbackSeconds
                )
            }
        }
    }

    /// Opt-in, signed-in only. Returns plays added (0 when off, signed out or the fetch fails).
    @MainActor @discardableResult
    public static func run(youtube: YouTube, store: ListeningHistoryStore) async -> Int {
        guard UserDefaults.standard.bool(forKey: HistoryBackfill.youtubeMusicOptInKey), youtube.isAuthenticated,
              let sections = try? await youtube.music.getHistoryByDay() else { return 0 }
        return await store.importPlays(plays(from: sections))
    }
}
