//
//  MacGlassSurface.swift
//  Aesthetics
//
//  The floating surfaces of the macOS shell (sidebar, transport bar, navigation pill).
//
//  On macOS 26 and later this is Apple's see-through Liquid Glass (`.clear`), which refracts
//  whatever is behind it. Before that there is no such material, so it falls back to the dark
//  blur the shell used before: a material under a scrim, with a hairline and a top highlight.
//

#if os(macOS)
import SwiftUI

/// Measurements the shell's floating surfaces share so their corners stay concentric with the
/// window's.
public enum MacWindowMetrics {
    /// The window's own corner radius. macOS 26 and later fix it (no custom radius any more), so
    /// the surfaces inside match it rather than the other way round. Measured from the window's
    /// alpha channel on macOS 27 (titled, full-size content, no toolbar): a 16pt continuous corner.
    public static let cornerRadius: CGFloat = 16

    /// How far a floating surface sits from the window edge.
    public static let surfaceInset: CGFloat = 8

    /// Concentric with the window corner at `surfaceInset`: the gap between the two edges keeps
    /// one width all the way round the bend.
    public static let surfaceCornerRadius: CGFloat = cornerRadius - surfaceInset
}

public struct MacGlassSurface<S: InsettableShape>: View {
    private let shape: S
    private let scrim: Double
    private let tint: Double

    /// - Parameter scrim: how much canvas black is laid over the blur on the fallback path.
    ///   Ignored on macOS 26, where the glass draws its own rim and highlight.
    ///   Also the strength of the dark tint on the glass itself (the shell is always dark).
    public init(in shape: S, scrim: Double = 0.2, tint: Double = 0.35) {
        self.shape = shape
        self.scrim = scrim
        self.tint = tint
    }

    public var body: some View {
        if #available(macOS 26.0, *) {
            Color.clear
                .glassEffect(.clear.tint(.black.opacity(tint)), in: shape)
                .environment(\.colorScheme, .dark)
        } else {
            shape.fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
                .overlay { shape.fill(Color.black.opacity(scrim)) }
                .overlay { shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 1) }
                // The edge catches light along the top.
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.25), .clear], startPoint: .top, endPoint: .center),
                        lineWidth: 1
                    )
                }
        }
    }
}
#endif
