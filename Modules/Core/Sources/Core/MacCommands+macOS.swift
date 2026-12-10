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
import SwiftUI

public extension cisumModule {
    /// Opens the lyrics or queue panel, or closes it when it is already showing.
    func toggleNowPlayingMode(_ mode: NowPlayingMode) {
        player.toggleNowPlayingMode(mode)
    }

    func showTab(_ tab: TabItem) {
        navigationState.selectedTab = tab
    }

    func toggleSidebar() {
        navigationState.isSidebarCollapsed.toggle()
    }
}
#endif
