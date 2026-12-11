// Backfills Spotify's recently-played into ListeningHistoryEntry (opt-in, Rechords toggle).
#if canImport(SpotifySDK)
import Authentication
import Foundation
import Models
import Profile
import SpotifySDK

extension SpotifySessionCoordinator {
    /// The signed-in SDK, once the session has been restored from the Keychain.
    ///
    /// These imports start at launch, before the restore has finished, and read `sdk` as nil: Wrapped
    /// answered "Sign in to Spotify" to a signed-in user. Restoring is idempotent, and a second caller
    /// that arrives mid-restore waits for it instead of reading an empty session.
    @MainActor
    static func restoredSDK() async -> SpotifySDK? {
        await shared.restoreSessionIfNeeded()
        for _ in 0 ..< 75 where shared.isRestoringSession { try? await Task.sleep(for: .milliseconds(200)) }
        return shared.sdk
    }
}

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
              let sdk = await SpotifySessionCoordinator.restoredSDK(),
              let played = try? await sdk.restClient.fetchRecentlyPlayed() else { return 0 }
        return await store.importPlays(plays(from: played))
    }
}

enum SpotifyWrappedImport {
    /// Opt-in: fetches Spotify's Wrapped and caches the decoded result on this device for the Rechords screen.
    @MainActor
    static func run() async {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: HistoryBackfill.wrappedOptInKey) else { return }
        func status(_ text: String) { defaults.set(text, forKey: HistoryBackfill.wrappedStatusKey) }
        guard let sdk = await SpotifySessionCoordinator.restoredSDK() else { return status("Sign in to Spotify to load Wrapped") }
        do {
            let wrapped = try await sdk.spclient.wrapped()
            guard !wrapped.isEmpty else { return status("Spotify has no Wrapped live right now") }
            defaults.set(try JSONEncoder().encode(wrapped), forKey: HistoryBackfill.wrappedCacheKey)
            status("Wrapped loaded")
        } catch {
            // The message names the HTTP status, never a token.
            status("Couldn't load Wrapped: \(error.localizedDescription)")
        }
    }
}
#endif

