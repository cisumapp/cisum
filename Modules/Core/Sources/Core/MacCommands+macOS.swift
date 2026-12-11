//
//  MacCommands+macOS.swift
//  Core
//
//  What the Mac's menu bar and keyboard shortcuts drive. The window's views read the same state,
//  so a command and a click on the bar can never disagree.
//

#if os(macOS)
import Aesthetics
import Player
import Search
import SwiftUI

public extension cisumModule {
    /// Opens the lyrics or queue panel, or closes it when it is already showing.
    func toggleNowPlayingMode(_ mode: NowPlayingMode) {
        player.toggleNowPlayingMode(mode)
    }

    func showTab(_ tab: TabItem) {
        navigationState.selectedTab = tab
    }

    /// Jumps to Search from anywhere and puts the cursor in its field.
    func focusSearch() {
        let wasOnSearch = navigationState.selectedTab == .search
        navigationState.selectedTab = .search
        Task { @MainActor in
            // The field does not exist until the tab has switched.
            if !wasOnSearch { try? await Task.sleep(for: .milliseconds(200)) }
            container.appServices.searchOverlayController.present()
        }
    }

    func toggleSidebar() {
        navigationState.isSidebarCollapsed.toggle()
    }
}
#endif
