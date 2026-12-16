import HomeCore
import SpotifySDK
import SwiftUI
import YouTubeSDK

public final class HomeModule {
    private let youtube: YouTube
    private let spotify: @MainActor () -> SpotifyAuthService

    public init(youtube: YouTube, spotify: @escaping @MainActor () -> SpotifyAuthService = { .anonymous }) {
        self.youtube = youtube
        self.spotify = spotify
    }

    @MainActor
    public var view: some View {
        HomeView(viewModel: HomeViewModel(youtube: youtube, spotify: spotify))
    }
}
