import SwiftUI

// One glass surface for cisum.
//
// iOS 26 / macOS 26 and later: the system's own Liquid Glass (`glassEffect`), untouched.
// Earlier systems: a frosted approximation built only from public API. A system material for
// the blur, a tint wash for contrast, a gradient rim (bright top-left, faint bottom-right), an
// inner highlight and two layered shadows. It does not refract: there is no public way to bend
// the backdrop, so it reads as frosted glass rather than liquid glass.
//
// Clean-room: the layer recipe follows what is visible in any glass UI, no code from other apps.

/// Regular is for controls and bars that carry text. Clear is for small controls floating over
/// rich media; it has no tint wash, so the caller owns the contrast.
public enum CisumGlassVariant: Sendable {
    case regular
    case clear
}

/// Debug-only switches for the pre-26 tiers. Nothing here touches the iOS 26+ native path.
enum CisumGlassPolicy {
    /// Skip the private-API tier even when it is compiled in. Debug builds only (`-cisumPublicGlassOnly YES`);
    /// release builds always use it when `CISUM_PRIVATE_GLASS` is defined.
    static var publicOnly: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "cisumPublicGlassOnly")
        #else
        false
        #endif
    }

    /// Use cisum's own pre-26 glass instead of LiquidGlassKit. Debug builds only (`-cisumOwnGlass YES`),
    /// so the two can be compared on one build; release builds use LiquidGlassKit whenever it is compiled in.
    static var ownGlass: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "cisumOwnGlass")
        #else
        false
        #endif
    }

    /// Debug tuning knobs from launch arguments (`-cisumGlassWash 0.3`); release returns the default.
    static func tune(_ key: String, _ fallback: Double) -> Double {
        #if DEBUG
        UserDefaults.standard.object(forKey: key) == nil ? fallback : UserDefaults.standard.double(forKey: key)
        #else
        fallback
        #endif
    }

}

/// The glass itself, meant for `.background { }`. Its native branch is the exact call cisum made
/// before (`fill(.clear)` first, because an unfilled shape is painted in the inherited text colour).
public struct CisumGlassSurface<S: InsettableShape>: View {
    let shape: S
    var variant: CisumGlassVariant = .regular

    public init(in shape: S, variant: CisumGlassVariant = .regular) {
        self.shape = shape
        self.variant = variant
    }

    public var body: some View {
        #if os(macOS)
        // On the Mac every glass surface is the shell's: clear glass under a dark tint, so the
        // sidebar, transport bar, search and menus all read as one material. Small controls over
        // artwork (`.clear`) stay untinted; they own their contrast.
        if variant == .regular {
            MacGlassSurface(in: shape)
        } else {
            nativeOrFrosted
        }
        #else
        nativeOrFrosted
        #endif
    }

    @ViewBuilder
    private var nativeOrFrosted: some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            shape.fill(.clear).glassEffect(variant == .clear ? .clear : .regular, in: shape)
        } else {
            CisumFrostedGlass(shape: shape, variant: variant)
        }
    }
}

public extension View {
    /// Glass behind this view. Sugar for `.background { CisumGlassSurface(in:variant:) }`.
    func cisumGlass<S: InsettableShape>(
        in shape: S = Capsule(style: .continuous),
        variant: CisumGlassVariant = .regular
    ) -> some View {
        background { CisumGlassSurface(in: shape, variant: variant) }
    }
}

/// Press feedback for a glass control on iOS 17-18: a small spring dip and a lift of the fill.
/// Spring response 0.3, critically damped; no overshoot unless a flick drives it.
public struct CisumGlassButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .brightness(configuration.isPressed ? 0.04 : 0)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1), value: configuration.isPressed)
    }
}

// MARK: - The pre-26 tier

private struct CisumFrostedGlass<S: InsettableShape>: View {
    let shape: S
    let variant: CisumGlassVariant

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.self) private var environment
    /// True once the Metal view has found a page behind the glass and is refracting it.
    @State private var refracting = false

    private var isDark: Bool { scheme == .dark }

    /// The uniform corner radius the shaders should use for this shape; nil means capsule.
    private var cornerRadiusHint: CGFloat? {
        if let r = shape as? RoundedRectangle { return r.cornerSize.width }
        if let u = shape as? UnevenRoundedRectangle {
            let c = u.cornerRadii
            return (c.topLeading + c.topTrailing + c.bottomLeading + c.bottomTrailing) / 4
        }
        return nil
    }
    /// LiquidGlassKit draws its own rim, glare and tint, so nothing of cisum's is layered on it.
    private var liquidGlassKit: Bool {
        #if CISUM_LIQUIDGLASSKIT && os(iOS)
        !CisumGlassPolicy.ownGlass
        #else
        false
        #endif
    }
    private var privateTier: Bool {
        #if CISUM_PRIVATE_GLASS && os(iOS)
        !CisumGlassPolicy.publicOnly
        #else
        false
        #endif
    }

    var body: some View {
        base
            // Rim: light catches the top-left edge, the far edge only keeps a hairline. While the
            // Metal view is refracting it lights the rim itself.
            .overlay { if (!privateTier && !liquidGlassKit) || reduceTransparency { shape.strokeBorder(rim, lineWidth: 1) } }
            // Inner highlight, one point inside the rim, fading out by the middle.
            .overlay { if (!privateTier && !liquidGlassKit) || reduceTransparency { shape.inset(by: 1).stroke(innerHighlight, lineWidth: 1) } }
            .overlay {
                if contrast == .increased {
                    shape.strokeBorder(Color.cisumChromeStrong, lineWidth: 1.5)
                }
            }
            .shadow(color: .black.opacity(isDark ? 0.34 : 0.13), radius: 14, y: 8)
            .shadow(color: .black.opacity(isDark ? 0.30 : 0.10), radius: 2, y: 1)
    }

    /// Reduce Transparency: no blur, a solid token surface, nothing to read through.
    @ViewBuilder
    private var base: some View {
        if reduceTransparency {
            shape.fill(Color.cisumSurface)
        } else {
            #if CISUM_LIQUIDGLASSKIT && os(iOS)
            if liquidGlassKit {
                CisumLiquidGlassKitRepresentable(cornerRadius: cornerRadiusHint, variant: variant)
            } else { ownBase }
            #else
            ownBase
            #endif
        }
    }

    /// cisum's own tiers: the private-API backdrop glass, else the public-API refraction and frost.
    @ViewBuilder
    private var ownBase: some View {
            #if CISUM_PRIVATE_GLASS && os(iOS)
            if !CisumGlassPolicy.publicOnly {
                let radius = cornerRadiusHint
                ZStack {
                    // Base: the render server's live backdrop, lightly blurred. Nothing else
                    // changes its colour: the system glass is the scene plus a flat white lift.
                    CisumBackdropGlassRepresentable(style: .init(
                        cornerRadius: radius,
                        blur: CGFloat(CisumGlassPolicy.tune("cisumGlassBlur", 2)),
                        saturation: CGFloat(CisumGlassPolicy.tune("cisumGlassSat", 1.05)),
                        bend: CGFloat(CisumGlassPolicy.tune("cisumGlassBend", variant == .clear ? 24 : 16)),
                        bendBand: variant == .clear ? 26 : 20
                    ))
                    // The lift. Measured on the system glass: about 13% white per layer in dark,
                    // invisible over a bright page in light.
                    shape.fill(Color.white.opacity(CisumGlassPolicy.tune("cisumGlassLift", variant == .regular ? (isDark ? 0.13 : 0.28) : 0.05)))
                    // A hairline rim, nothing more.
                    // The clear variant is the lifted lens: it has no body tint, so the rim carries it.
                    CisumRimRepresentable(style: .init(
                        cornerRadius: radius,
                        rim: variant == .clear ? (isDark ? 0.55 : 0.75) : (isDark ? 0.30 : 0.55),
                        fringe: variant == .clear ? 0.22 : (isDark ? 0.10 : 0.15),
                        shade: variant == .clear ? 0.2 : 0.10,
                        gloss: 0))
                }
                .clipShape(shape)
            } else { publicStack }
            #else
            publicStack
            #endif
    }

    private var publicStack: some View {
            ZStack {
                // Until the Metal view reports a page behind it, the blur and wash stand in.
                frost
                    .overlay {
                        if variant == .regular { shape.fill(Color.cisumBg.opacity(isDark ? 0.42 : 0.40)) }
                    }
                #if os(iOS)
                CisumRefractionRepresentable(style: refractionStyle) { refracting = $0 }
                    .clipShape(shape)
                #endif
            }
    }

    #if os(iOS)
    private var refractionStyle: CisumRefractionView.Style {
        let bg = Color.cisumBg.resolve(in: environment)
        let wash: Float = variant == .regular ? (isDark ? 0.30 : 0.42) : 0
        return .init(
            cornerRadius: cornerRadiusHint,
            tint: SIMD4(bg.red, bg.green, bg.blue, wash),
            look: SIMD4(0, isDark ? 0.3 : 0.45, 1.06, 1.2)
        )
    }
    #endif

    /// The blur. On iOS a dial-strength blur (a few percent of a system material) so the backdrop
    /// stays readable like glass; elsewhere the thinnest system material.
    @ViewBuilder
    private var frost: some View {
        #if os(iOS)
        CisumFrostRepresentable(intensity: variant == .regular ? 0.25 : 0.1, style: .systemUltraThinMaterial)
            .clipShape(shape)
        #else
        shape.fill(.ultraThinMaterial)
        #endif
    }

    private var rim: LinearGradient {
        // Both far corners catch light and the middle of the edge goes quiet; the top-left
        // corner is the stronger of the two.
        let stops: [Gradient.Stop] = isDark
            ? [.init(color: .white.opacity(0.50), location: 0),
               .init(color: .white.opacity(0.12), location: 0.35),
               .init(color: .white.opacity(0.03), location: 0.5),
               .init(color: .white.opacity(0.12), location: 0.7),
               .init(color: .white.opacity(0.30), location: 1)]
            // On the cream page a white rim alone vanishes, so the quiet middle turns to faint ink.
            : [.init(color: .white.opacity(1.0), location: 0),
               .init(color: .white.opacity(0.5), location: 0.3),
               .init(color: .black.opacity(0.07), location: 0.5),
               .init(color: .white.opacity(0.5), location: 0.7),
               .init(color: .white.opacity(0.9), location: 1)]
        return LinearGradient(stops: stops, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var innerHighlight: LinearGradient {
        LinearGradient(
            colors: [.white.opacity(isDark ? 0.20 : 0.60), .white.opacity(0)],
            startPoint: .top,
            endPoint: .center
        )
    }
}
