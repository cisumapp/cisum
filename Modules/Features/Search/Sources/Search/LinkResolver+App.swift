import Authentication
import SearchCore
import SpotifySDK
import YouTubeSDK

public extension LinkResolver {
    /// The resolver on the app's own sessions: Spotify's catalogue without a login, and playlists with
    /// the user's account when they have one.
    @MainActor
    static func app(youtube: YouTube) async -> LinkResolver {
        let coordinator = SpotifySessionCoordinator.shared
        if !coordinator.didAttemptRestore {
            await coordinator.restoreSessionIfNeeded()
        }
        let anonymous = coordinator.anonymousFallbackSdk ?? SpotifySDK(mode: .anonymous)
        return LinkResolver(music: youtube.music, spotify: anonymous.pathfinder, playlists: (coordinator.sdk ?? anonymous).playlists)
    }
}
