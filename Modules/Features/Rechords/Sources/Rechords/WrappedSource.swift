import Foundation
import SpotifySDK

extension RechordsRecap {
    /// Spotify's own Wrapped as a year recap. Wrapped states ranks and a few totals, not per-item
    /// plays, so plays/minutes on ranked rows and the play-based fields stay 0 and the screen hides them.
    init(wrapped w: SpotifyWrapped) {
        func rows(_ items: [SpotifyWrapped.Item]) -> [Ranked] {
            items.map { Ranked(id: $0.uri ?? $0.name + "|" + ($0.subtitle ?? ""), name: $0.name, subtitle: $0.subtitle, artworkURL: $0.imageURL, plays: 0, minutes: 0) }
        }
        self.init(
            source: .spotifyWrapped,
            period: .year,
            totalMinutes: w.totalMinutes ?? 0,
            totalPlays: 0,
            distinctArtists: w.distinctArtists ?? 0,
            distinctTracks: 0,
            topArtists: rows(w.topArtists),
            topTracks: rows(w.topSongs),
            topAlbums: rows(w.topAlbums),
            topGenres: w.topGenres.map { Ranked(id: $0, name: $0, subtitle: nil, artworkURL: nil, plays: 0, minutes: 0) },
            busiestDay: nil,
            longestStreakDays: 0,
            playsByHour: [Int](repeating: 0, count: 24)
        )
    }
}
