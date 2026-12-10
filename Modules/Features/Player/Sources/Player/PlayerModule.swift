//
//  PlayerModule.swift
//  Player
//
//  The package's front door.
//

import Aesthetics
import Models
import SwiftUI

/// What `PlayerModule` needs to exist.
@MainActor
public struct PlayerDependencies {
    public let viewModel: PlayerViewModel

    public init(viewModel: PlayerViewModel) {
        self.viewModel = viewModel
    }
}

/// The surface other feature modules call.
///
/// Views are handed out through methods rather than as types so callers never construct a player
/// view directly, and so the environment injection below stays in one place. A caller that built
/// `ExpandablePlayer()` itself would get a crash at runtime on the first missing
/// `@Environment` — which is exactly the failure mode this avoids.
@MainActor
public final class PlayerModule {
    private let viewModel: PlayerViewModel

    public init(dependencies: PlayerDependencies) {
        self.viewModel = dependencies.viewModel
    }

    // MARK: - Properties other modules read

    /// Accent colour derived from the current artwork, for tinting surrounding chrome.
    public var accentColor: Color {
        viewModel.nowPlaying.accentColor
    }

    /// The playing track's source-specific id, or `nil` when stopped.
    ///
    /// Named for history — callers used it to correlate with YouTube. It is now whatever the
    /// active source calls the track, and is only meaningful alongside `currentSourceID`.
    public var currentVideoId: String? {
        viewModel.nowPlaying.ref?.sourceTrackID
    }

    /// Commands, for callers that start playback.
    public var commands: any PlaybackCommands {
        viewModel
    }

    // MARK: - Views

    // Both hand out the real views and inject what they read. `viewModel` covers the 25 members
    // the UI binds to; `progress` is injected alongside so views that display a moving clock can
    // observe it directly rather than through the view model.

    /// The collapsed player strip.
    public func miniPlayer(isExpanded: Binding<Bool>, namespace: Namespace.ID) -> some View {
        #if os(iOS)
        DynamicPlayerIsland(isPlayerExpanded: isExpanded, namespace: namespace)
            .environment(viewModel)
            .environment(viewModel.progress)
            .environment(PlayerThemeSettings.shared)
        #elseif os(macOS)
        // The macOS island reads `PlayerViewModel` and `ProgressState` from the
        // environment just like the iOS one, so it needs the same two injections —
        // it has no namespace-driven transitions, hence no `namespace` here.
        DynamicPlayerIsland()
            .environment(viewModel)
            .environment(viewModel.progress)
        #endif
    }

    /// The full-screen player.
    public func expandablePlayer(
        show: Binding<Bool>,
        isExpanded: Binding<Bool>,
        collapsedFrame: CGRect
    ) -> some View {
        #if os(iOS)
        ExpandablePlayer(show: show, isPlayerExpanded: isExpanded, collapsedFrame: collapsedFrame)
            .environment(viewModel)
            .environment(viewModel.progress)
            .environment(PlayerThemeSettings.shared)
        #elseif os(macOS)
        EmptyView()
        #endif
    }

    /// The full player for the iOS 26 zoom cover.
    ///
    /// Distinct from `expandablePlayer` because that one carries the hand-rolled expansion — pan
    /// gesture, window stacking, collapsed geometry — which the system provides on the cover path.
    public func zoomedPlayer() -> some View {
        #if os(iOS)
        ZoomedPlayerView()
            .environment(viewModel)
            .environment(viewModel.progress)
            .environment(PlayerThemeSettings.shared)
        #elseif os(macOS)
        EmptyView()
        #endif
    }

    /// The persistent macOS transport bar. Handed out here for the same reason as the views
    /// above: constructing `PlayerBar()` directly would skip the environment injection and
    /// crash on the first missing `@Environment`.
    public func playerBar() -> some View {
        #if os(iOS)
        EmptyView()
        #elseif os(macOS)
        PlayerBar()
            .environment(viewModel)
            .environment(viewModel.progress)
        #endif
    }

    /// The macOS lyrics and queue panel, which floats over the content's trailing edge.
    /// Opens the side player on `mode`, or closes it when it is already showing that.
    public func toggleNowPlayingMode(_ mode: NowPlayingMode) {
        withAnimation(.spring(duration: 0.35)) {
            if viewModel.showsSidePanel, viewModel.nowPlayingMode == mode {
                viewModel.showsSidePanel = false
            } else {
                viewModel.nowPlayingMode = mode
                if !viewModel.showsFloatingPlayer { viewModel.showsSidePanel = true }
            }
        }
    }

    /// Whether the Mac's side player is open: the chrome above the content is shorter then.
    public var showsSidePanel: Bool {
        viewModel.showsSidePanel
    }

    /// The full-window disc player, drawn above everything while `showsDiscPlayer` is on.
    public func discPlayer() -> some View {
        #if os(iOS)
        EmptyView()
        #elseif os(macOS)
        DiscPlayer()
            .environment(viewModel)
            .environment(viewModel.progress)
        #endif
    }

    public func nowPlayingPanel() -> some View {
        #if os(iOS)
        EmptyView()
        #elseif os(macOS)
        NowPlayingPanel()
            .environment(viewModel)
            .environment(viewModel.progress)
        #endif
    }

    /// The rotating record behind everything on macOS. Owned by the player module so the
    /// backdrop can spin with the transport rather than needing its own copy of that state.
    public func vinylBackdrop(leadingInset: CGFloat = 0) -> some View {
        #if os(iOS)
        EmptyView()
        #elseif os(macOS)
        ThemedVinylBackdrop(leadingInset: leadingInset)
            .environment(viewModel)
        #endif
    }

    /// The current track's artwork, washed out behind the macOS record band.
    ///
    /// Sits beside `vinylBackdrop` rather than replacing it: with a track loaded the band's
    /// imagery comes from the artwork, which is what ties the band to what is actually
    /// playing, and with nothing loaded there is no artwork to show so the record stands in.
    /// Both are handed out here rather than read from the shell so neither needs its own copy
    /// of the view model.
    public func artworkBackdrop() -> some View {
        #if os(iOS)
        EmptyView()
        #elseif os(macOS)
        ThemedArtworkBackdrop()
            .environment(viewModel)
        #endif
    }

    // MARK: - Lifecycle

    public func handleScenePhaseChange(_ phase: ScenePhase) {
        viewModel.handleScenePhaseChange(phase)
    }
}
