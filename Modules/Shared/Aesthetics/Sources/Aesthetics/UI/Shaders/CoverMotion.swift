//
//  CoverMotion.swift
//  Aesthetics
//
//  `.coverMotion()`: a still picture made to breathe. See `CoverMotion.metal`.
//

import SwiftUI

public extension View {
    /// Makes a still cover breathe: it swells and sinks slowly, warm and cool light take turns,
    /// and grain shimmers. One loop is 20 seconds at normal speed, drawn at 20 frames a second.
    ///
    /// Put it before `.asciiArt()`, which then redraws every frame as characters.
    ///
    /// - Parameters:
    ///   - isEnabled: `false` shows the picture as it is. The view keeps its identity either way,
    ///     so the image underneath is not reloaded.
    ///   - isPaused: stops the clock where it is, for when nothing is on screen or playing.
    ///   - grain: how strong the shimmer is. Under ASCII it flips the glyphs near a brightness
    ///     step; on a plain picture a little goes a long way.
    ///   - speed: 1 is normal, 2 twice as fast. Changing it carries on from where the animation is
    ///     rather than jumping.
    func coverMotion(
        _ isEnabled: Bool = true,
        isPaused: Bool = false,
        grain: Float = 0.04,
        speed: Double = 1
    ) -> some View {
        modifier(CoverMotion(isEnabled: isEnabled, isPaused: isPaused, grain: grain, speed: speed))
    }
}

private struct CoverMotion: ViewModifier {
    let isEnabled: Bool
    let isPaused: Bool
    let grain: Float
    let speed: Double

    /// Matches `kLoop` in the shader.
    private static let loop = 20.0

    /// The animation's phase (seconds into the loop) at `date`, and the speed it ran at since.
    /// A new speed starts a new anchor at the phase it had reached, so the picture never jumps.
    @State private var anchor = (date: Date.now, phase: 0.0, speed: 1.0)

    private func phase(at date: Date) -> Double {
        (anchor.phase + date.timeIntervalSince(anchor.date) * anchor.speed)
            .truncatingRemainder(dividingBy: Self.loop)
    }

    func body(content: Content) -> some View {
        // Always inside a timeline, so toggling `isEnabled` does not change the view's identity.
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !isEnabled || isPaused)) { context in
            let time = Float(phase(at: context.date))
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
        .onAppear { anchor.speed = speed }
        .onChange(of: speed) { _, new in
            let now = Date.now
            anchor = (now, phase(at: now), new)
        }
    }
}
