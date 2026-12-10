// Backfills Spotify's recently-played into ListeningHistoryEntry (opt-in, Rechords toggle).
#if canImport(SpotifySDK)
import Authentication
import Foundation
import Models
import Profile
import SpotifySDK

enum SpotifyHistoryImport {
    static func plays(from played: [SpotifyPlayedTrack], calendar: Calendar = .current) -> [ImportedPlay] {
        played.map { item in
            ImportedPlay(
                mediaID: item.track.id,
                title: item.track.name,
                artist: item.track.artists.map(\.name).joined(separator: ", "),
                album: item.track.album?.name,
                artworkURL: item.track.album?.images.first?.url.absoluteString,
                streamingService: "spotify",
                day: calendar.startOfDay(for: item.playedAt),
                // ponytail: no listen time in the list, so each counts as the whole track.
                seconds: Double(item.track.durationMS) / 1000,
                playedAt: item.playedAt
            )
        }
    }

    /// Spotify keeps only the last 50 plays, so this runs at every launch to catch what it can.
    /// Returns plays added (0 when off, not signed in, or the call fails).
    @MainActor @discardableResult
    static func run(store: ListeningHistoryStore) async -> Int {
        guard UserDefaults.standard.bool(forKey: HistoryBackfill.spotifyOptInKey),
              let sdk = SpotifySessionCoordinator.shared.sdk,
              let played = try? await sdk.restClient.fetchRecentlyPlayed() else { return 0 }
        return await store.importPlays(plays(from: played))
    }
}
#endif
