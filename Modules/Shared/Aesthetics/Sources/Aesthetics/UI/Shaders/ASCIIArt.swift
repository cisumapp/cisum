//
//  ASCIIArt.swift
//  Aesthetics
//
//  `.asciiArt()`: any view redrawn as characters by `ASCIIArt.metal`.
//

import SwiftUI

/// How the characters are coloured.
public enum ASCIIArtStyle: Sendable, Equatable {
    /// Each character takes the colour of the picture under it.
    case colored
    /// Every character in one colour; only brightness survives.
    case mono(Color)
}

public extension View {
    /// Redraws the view as ASCII art: a grid of `cell`-sized characters, each picked from `ramp`
    /// by the brightness under it.
    ///
    /// Toggling `isEnabled` keeps the view's identity, so the artwork underneath is not reloaded.
    ///
    /// Only SwiftUI-drawn content can be redrawn. A view backed by UIKit or AppKit, such as
    /// `LoopingVideo`'s player layer, renders as a placeholder under any shader.
    ///
    /// - Parameters:
    ///   - cell: one character's size in points. Smaller is finer and less legible as text. Free
    ///     on the GPU: every pixel takes the same five layer samples and one atlas sample whatever
    ///     the cell size.
    ///   - ramp: glyphs from least ink to most. The first is drawn for black, the last for white.
    ///   - edges: draw strong edges as line glyphs (`| / - \`) instead of ramp glyphs.
    ///   - background: what shows between the characters.
    func asciiArt(
        _ isEnabled: Bool = true,
        cell: CGSize = CGSize(width: 6, height: 9),
        ramp: String = ASCIIGlyphAtlas.defaultRamp,
        edges: Bool = true,
        style: ASCIIArtStyle = .colored,
        background: Color = .black
    ) -> some View {
        modifier(ASCIIArt(isEnabled: isEnabled, cell: cell, ramp: ramp, edges: edges, style: style, background: background))
    }
}

private struct ASCIIArt: ViewModifier {
    let isEnabled: Bool
    let cell: CGSize
    let ramp: String
    let edges: Bool
    let style: ASCIIArtStyle
    let background: Color

    /// How much brighter one neighbouring cell must be than the opposite one for a line: enough
    /// that a soft gradient stays shading and an outline becomes a stroke.
    private static let edgeThreshold: Float = 0.25

    func body(content: Content) -> some View {
        let atlas = ASCIIGlyphAtlas.image(ramp: ramp + ASCIIGlyphAtlas.lineGlyphs, cell: cell)
        let ink: Color = if case let .mono(color) = style { color } else { .white }

        content
            // A cell samples its centre and its neighbours' centres, up to a cell and a half from
            // any of its pixels; without the offset, the cells along the edges would sample outside
            // the layer and read black.
            .layerEffect(
                ShaderLibrary.bundle(.module).asciiArt(
                    .float2(cell),
                    .image(atlas ?? Image(systemName: "questionmark")),
                    .float(Float(ramp.count)),
                    .float(edges ? Self.edgeThreshold : 0),
                    .color(ink),
                    .float(style == .colored ? 1 : 0),
                    .boundingRect
                ),
                maxSampleOffset: CGSize(width: cell.width * 1.5, height: cell.height * 1.5),
                isEnabled: isEnabled && atlas != nil
            )
            .background {
                if isEnabled { background }
            }
    }
}

/// The ramp's glyphs, then the line glyphs, rendered once into a strip the shader reads: one
/// `cell` per glyph, white on clear, so the shader uses only the alpha.
@MainActor
public enum ASCIIGlyphAtlas {
    /// Ordered by ink: a space for black, `@` for white.
    public static let defaultRamp = " .:-=+*#%@"

    /// Drawn after the ramp in every atlas, in the order the shader indexes them.
    static let lineGlyphs = "|/-\\"

    /// Rendered at this scale whatever the screen, so glyphs stay crisp when the shader stretches
    /// one atlas cell over a cell of screen pixels.
    static let scale: CGFloat = 3

    // ponytail: unbounded, one entry per (ramp, cell) pair actually used; that is a handful.
    private static var cache: [String: Image] = [:]

    static func image(ramp: String, cell: CGSize) -> Image? {
        let key = "\(ramp)|\(cell.width)x\(cell.height)"
        if let cached = cache[key] { return cached }
        guard let strip = render(ramp: ramp, cell: cell) else { return nil }
        let image = Image(decorative: strip, scale: scale)
        cache[key] = image
        return image
    }

    static func render(ramp: String, cell: CGSize) -> CGImage? {
        guard !ramp.isEmpty else { return nil }
        let renderer = ImageRenderer(content: GlyphStrip(ramp: Array(ramp), cell: cell))
        renderer.scale = scale
        return renderer.cgImage
    }
}

private struct GlyphStrip: View {
    let ramp: [Character]
    let cell: CGSize

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ramp.indices, id: \.self) { index in
                Text(String(ramp[index]))
                    // Monospaced, so every glyph sits the same way in its cell; sized off the
                    // cell's height, which also fits its width at the usual 2:3 cell.
                    .font(.system(size: cell.height * 0.8, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .frame(width: cell.width, height: cell.height)
            }
        }
    }
}
