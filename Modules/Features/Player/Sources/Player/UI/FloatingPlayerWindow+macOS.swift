//
//  FloatingPlayerWindow+macOS.swift
//  Player
//
//  The side player popped out of the app window: a panel that stays on every Space, sits at a normal
//  window level (it can go behind other windows), drags from the cover and remembers where it was left.
//

#if os(macOS)
import AppKit
import SwiftUI

@MainActor
final class FloatingPlayerWindow {
    static let shared = FloatingPlayerWindow()

    /// Room around the player for its own shadow, which the window would otherwise clip.
    static let shadowInset: CGFloat = 24

    private var panel: NSPanel?

    func show(_ content: AnyView) {
        let size = NSSize(
            width: NowPlayingPanel.width + Self.shadowInset * 2,
            height: NowPlayingPanel.floatingHeight + Self.shadowInset * 2
        )
        let panel = panel ?? makePanel(size: size)
        self.panel = panel
        panel.contentView = NSHostingView(rootView: content)
        panel.setContentSize(size)

        if !panel.setFrameUsingName(Self.frameName) { place(panel) }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; panel.animator().alphaValue = 1 }
    }

    func hide() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            panel.animator().alphaValue = 0
        }, completionHandler: { panel.orderOut(nil) })
    }

    private static let frameName = "cisum.floatingPlayer"

    private func makePanel(size: NSSize) -> NSPanel {
        // Non-activating: clicking a control must not pull the app forward over whatever it floats on.
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // An ordinary window level: other windows can cover it and it can be sent behind them,
        // rather than hovering over everything.
        panel.isFloatingPanel = false
        panel.level = .normal
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The player draws its own shadow, inside the inset.
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.setFrameAutosaveName(Self.frameName)
        return panel
    }

    /// First time out: the bottom-right corner of the screen the app is on.
    private func place(_ panel: NSPanel) {
        let area = (NSApp.mainWindow?.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        panel.setFrameOrigin(NSPoint(
            x: area.maxX - panel.frame.width - 12,
            y: area.minY + 12
        ))
    }
}
#endif
