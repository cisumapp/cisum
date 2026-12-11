//
//  MainWindow.swift
//  cisum (macOS)
//
//  Creates the app's window directly in AppKit, the way the Ora browser does.
//
//  Why not a SwiftUI `WindowGroup`: SwiftUI owns the window it creates and applies
//  `.windowStyle(.hiddenTitleBar)` to it, which rewrites `styleMask` after any
//  `NSViewRepresentable` in the tree has run. Every attempt to opt into
//  `.fullSizeContentView` from inside the view hierarchy was racing that write, which is why
//  the strip across the top of the window kept surviving. Owning the window means the mask
//  is set once, at construction, and never touched again.
//
//  The mask is deliberately titled. Per Apple's documentation for `fullSizeContentView`,
//  it is "respected only for windows with a title bar", and a borderless window cannot
//  become key — which would silently break type-ahead, ⌘C/⌘V and every text field. Titled
//  also keeps the system corner radius and the native resize edges.
//
//  `.fullSizeContentView` makes the content view span the whole window. What removes the
//  remaining strip is `ignoresSafeArea(.all)` on the SwiftUI content, because AppKit lays
//  views out against the window's *content layout rect*, which still excludes the title bar.
//

import AppKit
import SwiftUI

@MainActor
enum MainWindowFactory {
    /// The window's opening size, in points.
    ///
    /// Chosen to frame the shell well: enough width that the sidebar and the record band sit
    /// side by side without the content columns going cramped, and a height (about 16:10)
    /// that shows the transport and a row of the grid below it.
    static let defaultSize = NSSize(width: 1098, height: 690)

    /// Smallest the window is allowed to get, in points: as wide as it opens, so the layout
    /// is only ever seen at the width it was designed for.
    ///
    /// The floor is also a guard. Without it the window collapsed to 611×98 — 190 (sidebar
    /// minimum) + 420 (detail minimum) + the divider — which is the split view's smallest
    /// legal width and almost no height.
    static let minimumSize = NSSize(width: defaultSize.width, height: 560)

    static func make(rootView: some View) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: defaultSize),
            // `fullSizeContentView` is the whole point; the rest keep the window a normal
            // Mac window.
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        // Nothing drawn in the title bar, and no separator line under it.
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // The canvas is the record, which is dark on any appearance, and the design is dark throughout.
        // Left to follow the system, the sidebar's glass and scrim resolved to their light variants
        // on a light Mac: a pale grey panel beside a dark window.
        window.appearance = NSAppearance(named: .darkAqua)
        window.titlebarSeparatorStyle = .none
        // An empty unified toolbar gives the window macOS 26's larger corner radius, the one the
        // floating sidebar is drawn concentric with (`RootView.sidebarCornerRadius`).
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unified
        // Dragging comes from `WindowDragRegion` strips (the sidebar header and the strip above the
        // player bar), not from the whole background: with `isMovableByWindowBackground` a press on
        // a control that sat near the top could start a window drag instead of the click, so the
        // side player's top-bar buttons did nothing.
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        // On a display narrower than the window, the screen is the limit.
        let screenWidth = NSScreen.main?.visibleFrame.width ?? minimumSize.width
        window.contentMinSize = NSSize(width: min(minimumSize.width, screenWidth), height: minimumSize.height)

        let hosting = NSHostingController(rootView: rootView)
        // The window draws its own chrome (nav pills, sidebar). Left on, SwiftUI copies every page's
        // `.toolbar`, `.searchable` and back button into the empty NSToolbar above, over the traffic
        // lights and the sidebar.
        hosting.sceneBridgingOptions = []
        // The user sizes the window, not the page. By default the hosting controller resizes the
        // window to SwiftUI's ideal size, so a tall page (search results) stretched it to the
        // full height of the screen.
        hosting.sizingOptions = []
        window.contentViewController = hosting
        applyInitialFrame(to: window)
        return window
    }

    /// Places the window at `defaultSize`, centred on the screen.
    ///
    /// Called again once the window is on screen: showing it is what triggers the hosted
    /// content's first layout pass, which is when the window would otherwise shrink itself.
    static func applyInitialFrame(to window: NSWindow) {
        guard let screen = window.screen ?? NSScreen.main else {
            window.setContentSize(defaultSize)
            return
        }
        // Never open larger than the screen can show, so the window is fully visible on a
        // smaller display.
        let available = screen.visibleFrame
        let size = NSSize(
            width: min(defaultSize.width, available.width),
            height: min(defaultSize.height, available.height)
        )
        window.setContentSize(size)
        window.setFrameOrigin(
            NSPoint(
                x: available.midX - size.width / 2,
                y: available.midY - size.height / 2
            )
        )
    }
}
