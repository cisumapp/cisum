//
//  DetailPage.swift
//  Aesthetics
//
//  What the artist, album and playlist pages share: the fade that sinks the hero into the page,
//  and the glass buttons that sit under it. Each page keeps its own layout; these keep the
//  look and the behaviour the same.
//

import SwiftUI

/// The layers over a detail page's hero that stop it reading as a picture laid on the page.
///
/// Four layers. A uniform scrim holds the hero's brightness steady whatever the source image, so
/// the type and glass over it stay legible. A wash of the page's colour tints the upper part so
/// the canvas carries the artwork's colour. A short fade at the top stops the image meeting the
/// screen's edge abruptly. A long fade at the bottom, weighted towards its end, lets the image
/// keep its presence through the middle and then drop into the page, so the content below rises
/// out of it.
///
/// The fades end in `canvas`, so it has to be the colour painted behind the hero.
public struct DetailHeroBlends: View {
    let canvas: Color
    let washesTop: Bool

    public init(canvas: Color, washesTop: Bool = true) {
        self.canvas = canvas
        self.washesTop = washesTop
    }

    public var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack {
                Color.black.opacity(0.3)

                if washesTop {
                    LinearGradient(colors: [canvas.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: height * 0.75)
                        .frame(maxHeight: .infinity, alignment: .top)
                }

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: canvas.opacity(0.3), location: 0.5),
                        .init(color: canvas.opacity(0.88), location: 0.82),
                        .init(color: canvas, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: height * 0.62)
                .frame(maxHeight: .infinity, alignment: .bottom)

                LinearGradient(colors: [canvas.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: height * 0.14)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .allowsHitTesting(false)
    }
}

/// A Play, Shuffle or Follow button on a detail page, in the app's glass. `expands` fills the
/// row, for a pair of buttons that share it.
public struct DetailActionButton: View {
    let symbol: String
    let label: String?
    let expands: Bool
    let action: () -> Void

    public init(_ symbol: String, label: String? = nil, expands: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.expands = expands
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                if let label {
                    Text(label)
                }
            }
            .font(.subheadline.weight(.semibold))
            .padding(.vertical, 10)
            .padding(.horizontal, label == nil ? 10 : 12)
            .frame(maxWidth: expands ? .infinity : nil)
            .contentShape(.rect)
        }
        .cardGlassButtonStyle()
        // The glass takes the system scheme, not the page's palette, so its ink has to follow
        // the scheme too: `legibleForeground` reads the page and put white on a pale pill.
        .foregroundStyle(.primary)
        .accessibilityLabel(label ?? Self.name(for: symbol))
    }

    private static func name(for symbol: String) -> String {
        switch symbol {
        case "shuffle": String(localized: "Shuffle")
        case "play.fill": String(localized: "Play")
        default: symbol
        }
    }
}

/// Play and Shuffle side by side, sharing the row. The same pair on an album and a playlist.
public struct DetailPlayShuffleRow: View {
    let play: () -> Void
    let shuffle: () -> Void

    public init(play: @escaping () -> Void, shuffle: @escaping () -> Void) {
        self.play = play
        self.shuffle = shuffle
    }

    public var body: some View {
        HStack(spacing: 12) {
            DetailActionButton("play.fill", label: String(localized: "Play"), expands: true, action: play)
            DetailActionButton("shuffle", label: String(localized: "Shuffle"), expands: true, action: shuffle)
        }
    }
}
