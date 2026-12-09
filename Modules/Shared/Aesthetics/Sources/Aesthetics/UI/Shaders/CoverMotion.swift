//
//  CoverMotion.swift
//  Aesthetics
//
//  `.coverMotion()`: a still picture made to breathe. See `CoverMotion.metal`.
//

import SwiftUI

public extension View {
    /// Makes a still cover breathe: it swells and sinks slowly, warm and cool light take turns,
    /// and grain shimmers. A 20 second loop at 20 frames a second.
    ///
    /// Put it before `.asciiArt()`, which then redraws every frame as characters.
    ///
    /// - Parameters:
    ///   - isEnabled: `false` shows the picture as it is. The view keeps its identity either way,
    ///     so the image underneath is not reloaded.
    ///   - isPaused: stops the clock where it is, for when nothing is on screen or playing.
    ///   - grain: how strong the shimmer is. Under ASCII it flips the glyphs near a brightness
    ///     step; on a plain picture a little goes a long way.
    func coverMotion(_ isEnabled: Bool = true, isPaused: Bool = false, grain: Float = 0.04) -> some View {
        modifier(CoverMotion(isEnabled: isEnabled, isPaused: isPaused, grain: grain))
    }
}

private struct CoverMotion: ViewModifier {
    let isEnabled: Bool
    let isPaused: Bool
    let grain: Float

    /// Matches `kLoop` in the shader.
    private static let loop = 20.0

    func body(content: Content) -> some View {
        // Always inside a timeline, so toggling `isEnabled` does not change the view's identity.
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !isEnabled || isPaused)) { context in
            let time = Float(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.loop))
            let library = ShaderLibrary.bundle(.module)
            content
                // The swell moves a pixel up to a few points from where it reads, so it may sample
                // a little outside the layer.
                .distortionEffect(
                    library.coverBreath(.float(time), .boundingRect),
                    maxSampleOffset: CGSize(width: 12, height: 12),
                    isEnabled: isEnabled
                )
                .colorEffect(library.coverLight(.float(time), .float(grain)), isEnabled: isEnabled)
        }
    }
}
