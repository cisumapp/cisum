import Foundation

/// A URL wrapped for `.sheet(item:)` presentation.
struct IdentifiableURL: Identifiable {
    let id = UUID()
    let url: URL
}

#if os(iOS)
import SwiftUI
import UIKit

/// Presents the system share sheet for a URL that had to be produced asynchronously (e.g. after a
/// shortener round-trip), where SwiftUI's declarative `ShareLink` can't be used directly.
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context _: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_: UIActivityViewController, context _: Context) {}
}
#endif

#if os(macOS)
import AppKit

/// The Mac's share picker for a URL that had to be produced asynchronously, anchored to the
/// window's content like a menu command's.
@MainActor
enum MacShare {
    static func present(_ url: URL) {
        guard let anchor = NSApp.keyWindow?.contentView else { return }
        let location = NSEvent.mouseLocation
        let inWindow = anchor.window?.convertPoint(fromScreen: location) ?? .zero
        let point = anchor.convert(inWindow, from: nil)
        NSSharingServicePicker(items: [url])
            .show(relativeTo: NSRect(origin: point, size: .zero), of: anchor, preferredEdge: .minY)
    }
}
#endif
