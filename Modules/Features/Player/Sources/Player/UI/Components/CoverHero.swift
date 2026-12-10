//
//  CoverHero.swift
//  Player
//
//  The Animated Artwork theme's still cover, shared by the iOS player and the Mac's backdrop.
//

import Aesthetics
import Kingfisher
import SwiftUI
import Utilities

/// The album's palette colour for a cover: the one the cover hero fades into.
func albumBackdrop(for url: URL) async -> Color? {
    guard let value = try? await KingfisherManager.shared.retrieveImage(with: ImageColorExtractor.paletteURL(from: url)),
          let data = value.image.pngData(),
          let palette = await ImageColorExtractor.shared.extractPalette(from: data, cacheKey: url.absoluteString)
    else { return nil }
    return palette.background
}

/// The Animated Artwork theme when the album has no video, or before it arrives: the cover
/// full-bleed across the top, fading into its own edge colour (`ImageColorExtractor`). In lyrics
/// and queue the cover fades away and the colour fills the player.
///
/// Replaces a drifting, blurred cover that read as a generic Apple Music copy.
struct CoverHero: View {
    let url: URL?
    let showsCover: Bool
    let ascii: Bool
    var asciiCell = CGSize(width: 6, height: 9)
    var grain = 0.04
    var speed = 1.0
    let animates: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var backdrop: Color?
    @State private var isLightBackdrop = false

    /// How far down the screen the cover reaches; its last quarter is the fade.
    static let coverHeight = 0.62

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                (backdrop ?? Color.black).overlay(Color.black.opacity(isLightBackdrop ? 0.45 : 0))

                ArtworkImage(url: url, size: proxy.size.width)
                    .frame(width: proxy.size.width, height: proxy.size.height * Self.coverHeight)
                    .coverMotion(!reduceMotion, isPaused: !animates || !showsCover, grain: Float(grain), speed: speed)
                    .asciiArt(ascii, cell: asciiCell)
                    .mask {
                        LinearGradient(
                            stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    // Leaves the way the video does: softening as it fades into its colour.
                    .blur(radius: showsCover ? 0 : 24)
                    .opacity(showsCover ? 1 : 0)
            }
        }
        .ignoresSafeArea()
        .animation(.smooth(duration: 0.45), value: showsCover)
        .animation(.easeInOut(duration: 0.5), value: backdrop)
        .task(id: url) {
            // The palette's edge colour: what the cover's last rows already are, so the fade has no seam.
            guard let url else { backdrop = nil; return }
            guard let color = await albumBackdrop(for: url) else { return }
            backdrop = color
            // A light edge (a white cover) would sink the player's white text: dim it to stay readable.
            isLightBackdrop = PlatformColor(color).perceivedBrightness > 125
        }
    }
}
