import Caching
import Networking
import Player
import SwiftUI

/// Settings. What it contains lives in `CisumSettings`, declared with SettingsKit; this reads the
/// app's settings objects from the environment and hands them over.
public struct SettingsView: View {
    private let layout: SettingsLayout

    public init(layout: SettingsLayout = .embedded) {
        self.layout = layout
    }

    @Environment(PrefetchSettings.self) private var prefetch
    @Environment(NetworkPathMonitor.self) private var networkMonitor
    @Environment(PlaybackControlSettings.self) private var playbackControlSettings
    @Environment(PlayerThemeSettings.self) private var playerThemeSettings
    /// The stream playback is using right now, for Diagnostics.
    @Environment(PlayerViewModel.self) private var player

    public var body: some View {
        CisumSettings(
            layout: layout,
            prefetch: prefetch,
            playback: playbackControlSettings,
            network: networkMonitor,
            themeSettings: playerThemeSettings,
            player: player
        )
    }
}
