import Authentication
import Caching
import Networking
import Player
import SwiftUI
import YouTubeSDK

@MainActor
public final class ProfileModule {
    private let prefetchSettings: PrefetchSettings
    private let networkMonitor: NetworkPathMonitor
    private let playbackControlSettings: PlaybackControlSettings
    private let streamingProviderSettings: StreamingProviderSettings

    public init(
        prefetchSettings: PrefetchSettings,
        networkMonitor: NetworkPathMonitor,
        playbackControlSettings: PlaybackControlSettings,
        streamingProviderSettings: StreamingProviderSettings
    ) {
        self.prefetchSettings = prefetchSettings
        self.networkMonitor = networkMonitor
        self.playbackControlSettings = playbackControlSettings
        self.streamingProviderSettings = streamingProviderSettings
    }

    public var profileView: some View {
        ProfileView()
            .environment(prefetchSettings)
            .environment(networkMonitor)
            .environment(playbackControlSettings)
            .environment(streamingProviderSettings)
    }

    public var settingsView: some View {
        settingsView(layout: .embedded)
    }

    public func settingsView(layout: SettingsLayout) -> some View {
        SettingsView(layout: layout)
            .environment(prefetchSettings)
            .environment(networkMonitor)
            .environment(playbackControlSettings)
            .environment(streamingProviderSettings)
    }
}
