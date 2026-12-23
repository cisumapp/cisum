//
//  InstagramStory.swift
//  Player
//
//  Meta's "Sharing to Stories": the picture goes to Instagram's story editor through the pasteboard.
//  Meta gives apps no field for a link, so the song's link rides along as plain text, ready to paste
//  into Instagram's own Link sticker.
//

#if os(iOS)
import SwiftUI
import UIKit

@MainActor
enum InstagramStory {
    /// cisum's Meta app, as registered at developers.facebook.com. Public, not a secret.
    private static let appID = "1757666288741863"
    private static let url = URL(string: "instagram-stories://share?source_application=\(appID)")

    /// False without Instagram. Needs `instagram-stories` in `LSApplicationQueriesSchemes`.
    static var isAvailable: Bool {
        url.map(UIApplication.shared.canOpenURL) ?? false
    }

    /// A full 9:16 picture fills the story; anything smaller is a sticker on `color`.
    static func share(_ picture: Data, fillsStory: Bool, color: Color, link: URL?) {
        guard let url else { return }
        var item: [String: Any] = [:]
        if fillsStory {
            item["com.instagram.sharedSticker.backgroundImage"] = picture
        } else {
            item["com.instagram.sharedSticker.stickerImage"] = picture
            let hex = color.storyHex
            item["com.instagram.sharedSticker.backgroundTopColor"] = hex
            item["com.instagram.sharedSticker.backgroundBottomColor"] = hex
        }
        if let link { item["public.utf8-plain-text"] = link.absoluteString }
        UIPasteboard.general.setItems([item], options: [.expirationDate: Date.now.addingTimeInterval(300)])
        UIApplication.shared.open(url)
    }
}

private extension Color {
    var storyHex: String {
        let c = resolve(in: EnvironmentValues())
        func byte(_ value: Float) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.red), byte(c.green), byte(c.blue))
    }
}
#endif
