import Observation
import SwiftUI

// Refraction for the pre-26 glass.
//
// SwiftUI cannot read what is behind a view, but a `layerEffect` can bend the pixels of the layer
// it is applied to. So: glass surfaces register where they are on screen (`CisumGlassRegistry`),
// the page content that sits under them applies `cisumRefractedBackdrop()`, and a Metal shader
// bends and blurs that content inside each registered shape. The glass itself is drawn above the
// page, so its own labels are never bent. Public API only (iOS 17+).
//
// Limit: `layerEffect` cannot rasterize UIKit-backed views (NavigationStack, TabView, List,
// UIViewRepresentable). Apply the modifier to the page *inside* the NavigationStack.

struct CisumGlassShape: Equatable {
    /// In global (screen) coordinates.
    var rect: CGRect
    var radius: CGFloat
}

@MainActor @Observable
final class CisumGlassRegistry {
    static let shared = CisumGlassRegistry()
    private(set) var shapes: [UUID: CisumGlassShape] = [:]
    /// Pages currently applying the refraction. Glass drops its own blur while one is live.
    private(set) var backdrops = 0

    func backdropAppeared() { backdrops += 1 }
    func backdropDisappeared() { backdrops = max(0, backdrops - 1) }

    func set(_ shape: CisumGlassShape?, for id: UUID) {
        if shapes[id] != shape { shapes[id] = shape }
    }
}

/// Reports a glass frame to the registry.
struct CisumGlassFrameReporter: ViewModifier {
    let radiusHint: (CGSize) -> CGFloat
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                CisumGlassRegistry.shared.set(
                    frame.isEmpty ? nil : CisumGlassShape(rect: frame, radius: radiusHint(frame.size)),
                    for: id
                )
            }
            .onDisappear { CisumGlassRegistry.shared.set(nil, for: id) }
    }
}

public extension View {
    /// Page content that glass floats over: bends and blurs it inside every glass on screen.
    /// `background` is the page colour behind the content (see the note in the shader).
    func cisumRefractedBackdrop(background: Color = .cisumBg) -> some View {
        modifier(CisumRefractedBackdrop(background: background))
    }
}

private struct CisumRefractedBackdrop: ViewModifier {
    let background: Color

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.self) private var environment
    @Environment(\.colorScheme) private var scheme
    @State private var origin: CGPoint = .zero

    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            content
        } else {
            #if os(iOS)
            refracted(content)
                .onAppear { CisumGlassRegistry.shared.backdropAppeared() }
                .onDisappear { CisumGlassRegistry.shared.backdropDisappeared() }
            #else
            content
            #endif
        }
    }

    #if os(iOS)
    @ViewBuilder
    private func refracted(_ content: Content) -> some View {
        let local = CisumGlassRegistry.shared.shapes.values.map {
            CisumGlassShape(rect: $0.rect.offsetBy(dx: -origin.x, dy: -origin.y), radius: $0.radius)
        }
        if reduceTransparency || local.isEmpty {
            content.onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { origin = $0 }
        } else {
            let bg = background.resolve(in: environment)
            let isDark = scheme == .dark
            content
                .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { origin = $0 }
                .layerEffect(
                    ShaderLibrary.bundle(.module).cisumGlass(
                        .boundingRect,
                        .floatArray(local.flatMap { s in
                            [s.rect.midX, s.rect.midY, s.rect.width / 2, s.rect.height / 2, s.radius].map(Float.init)
                        }),
                        // bevel width, refraction, dispersion, blur radius (points)
                        .float4(20, 12, 0.22, 4.5),
                        .float4(bg.red, bg.green, bg.blue, 1),
                        // lift, rim light, magnification, saturation
                        .float4(isDark ? 0.12 : 0.28, isDark ? 0.55 : 0.9, 1.06, 1.3)
                    ),
                    maxSampleOffset: CGSize(width: 40, height: 40)
                )
        }
    }
    #endif
}
