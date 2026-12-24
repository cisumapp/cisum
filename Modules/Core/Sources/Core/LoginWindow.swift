#if os(macOS)
import AppKit
import SwiftUI
import Utilities

/// Sign-in pages (Spotify web view, YouTube device code) open in their own window on macOS,
/// so the embedded browser has room and the main window keeps its layout.
@MainActor
private final class LoginWindowController: NSObject, NSWindowDelegate {
    static let shared = LoginWindowController()
    private var windows: [AppRoute: NSWindow] = [:]

    func show(_ route: AppRoute, title: String, size: NSSize, content: some View) {
        if let existing = windows[route] {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        let root = NavigationStack { content }
            .frame(minWidth: size.width, minHeight: size.height)
            .environment(\.dismissLoginWindow, { [weak window] in window?.close() })
        let hosting = NSHostingController(rootView: root)
        // Keep the size above: by default the hosting controller shrinks the window to the page's ideal size.
        hosting.sizingOptions = []
        hosting.sceneBridgingOptions = []
        window.contentViewController = hosting
        window.setContentSize(size)
        window.contentMinSize = size
        window.center()
        windows[route] = window
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow else { return }
        windows = windows.filter { $0.value !== closing }
    }
}

extension cisumModule {
    func showLoginWindow(_ route: AppRoute) {
        switch route {
        case .spotifyLogin:
            #if canImport(SpotifySDK)
            LoginWindowController.shared.show(
                route, title: String(localized: "Sign in to Spotify"), size: NSSize(width: 520, height: 720),
                content: applyEnvironment(to: spotifyLoginView)
            )
            #endif
        case .youtubeLogin:
            LoginWindowController.shared.show(
                route, title: String(localized: "Sign in to YouTube"), size: NSSize(width: 460, height: 520),
                content: applyEnvironment(to: youtubeLoginView)
            )
        default:
            break
        }
    }
}
#endif
