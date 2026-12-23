import HomeCore
import Models
import SpotifySDK
import SwiftUI
import YouTubeSDK

public final class HomeModule {
    private let youtube: YouTube
    private let spotify: @MainActor () -> SpotifyAuthService

    private let recentPlays: @MainActor () async -> [PlayableRef]

    public init(
        youtube: YouTube,
        spotify: @escaping @MainActor () -> SpotifyAuthService = { .anonymous },
        recentPlays: @escaping @MainActor () async -> [PlayableRef] = { [] }
    ) {
        self.youtube = youtube
        self.spotify = spotify
        self.recentPlays = recentPlays
    }

    @MainActor
    public var view: some View {
        HomeView(viewModel: HomeViewModel(youtube: youtube, spotify: spotify, recentPlays: recentPlays))
    }
}
