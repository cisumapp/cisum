#if CISUM_LIQUIDGLASSKIT && os(iOS)
import SwiftUI
import UIKit
import MetalKit
import LiquidGlassKit

// DnV1eX/LiquidGlassKit as the iOS 17-18 glass engine. Trial only: the package has no licence.
// cisum's own tiers (private-API backdrop + mesh, public refraction + frost) stay in CisumGlass.swift
// and take over again with `-cisumOwnGlass YES` (Debug) or by removing CISUM_LIQUIDGLASSKIT.

/// One LiquidGlassKit surface, filling the view it is the background of.
struct CisumLiquidGlassKitRepresentable: UIViewRepresentable {
    /// Corner radius in points; nil means a capsule (half the short side).
    var cornerRadius: CGFloat?
    var variant: CisumGlassVariant

    func makeUIView(context: Context) -> Host { Host(variant: variant) }

    func updateUIView(_ host: Host, context: Context) {
        host.cornerRadius = cornerRadius
        host.setNeedsLayout()
    }

    /// LiquidGlassKit takes its shape from the layer's `cornerRadius`, which a capsule needs to
    /// follow the view's height, so the effect view sits in a host that keeps it in step.
    final class Host: UIView {
        private let glass: LiquidGlassEffectView
        var cornerRadius: CGFloat?

        init(variant: CisumGlassVariant) {
            let effect = LiquidGlassEffect(style: variant == .clear ? .clear : .regular, isNative: false)
            glass = LiquidGlassEffectView(effect: effect)
            super.init(frame: .zero)
            backgroundColor = .clear
            isUserInteractionEnabled = false
            glass.isUserInteractionEnabled = false
            addSubview(glass)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func layoutSubviews() {
            super.layoutSubviews()
            let half = min(bounds.width, bounds.height) / 2
            // Radius first: the effect view copies it into its Metal view while it lays out.
            glass.layer.cornerRadius = min(cornerRadius ?? half, half)
            glass.layer.cornerCurve = .continuous
            glass.frame = bounds
            throttle()
        }

        // MARK: Cost
        //
        // The Kit's Metal view redraws at the display rate for ever, and each frame captures the
        // backdrop and blurs it on the main thread. Measured on the sim: ~15% of a core idle on
        // Home (cisum's own glass: ~0.2%), roughly 2% of a core per frame per second, so the main
        // thread saturates at a handful of frames a second across the surfaces.
        // Its MTKView is public API, so the redraw rate follows `CisumGlassActivity`: full speed
        // while a finger is down and just after, a few frames a second at rest, none while off
        // screen or inactive. Redrawing only when the backdrop changes would mean changing the
        // library itself.

        func throttle() { CisumGlassActivity.throttle(self) }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            if let window {
                CisumGlassActivity.shared.register(self, in: window)
                for name in [UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification] {
                    center.addObserver(self, selector: #selector(stateChanged), name: name, object: nil)
                }
            }
            throttle()
        }

        @objc private func stateChanged() { throttle() }
    }
}

/// When the glass needs to redraw: while the user is touching the screen or has just let go
/// (scrolling still decelerates), and at a low rate otherwise.
@MainActor
final class CisumGlassActivity {
    static let shared = CisumGlassActivity()

    private let hosts = NSHashTable<UIView>.weakObjects()
    private var trackedWindows = NSHashTable<UIWindow>.weakObjects()
    private var settle: Task<Void, Never>?
    private(set) var framesPerSecond = 30

    private var activeRate: Int { Int(CisumGlassPolicy.tune("cisumGlassFPS", 30)) }
    private var restingRate: Int { Int(CisumGlassPolicy.tune("cisumGlassIdleFPS", 1)) }

    func register(_ host: UIView, in window: UIWindow) {
        hosts.add(host)
        if !trackedWindows.contains(window) {
            trackedWindows.add(window)
            window.addGestureRecognizer(TouchWatcher())
        }
        touched() // a new surface has not drawn yet
    }

    func touched() {
        setRate(activeRate)
        settle?.cancel()
        settle = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self else { return }
            setRate(restingRate)
        }
    }

    private func setRate(_ fps: Int) {
        framesPerSecond = fps
        for host in hosts.allObjects { Self.throttle(host) }
    }

    /// Sets every Metal view under `root` (a surface, or a switch or slider with glass thumbs) to the
    /// current rate: paused while off screen or inactive.
    static func throttle(_ root: UIView) {
        let active = root.window != nil && UIApplication.shared.applicationState == .active
        var queue: [UIView] = [root]
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if let mtk = view as? MTKView {
                mtk.isPaused = !active
                mtk.preferredFramesPerSecond = shared.framesPerSecond
            }
            queue.append(contentsOf: view.subviews)
        }
    }

    /// Sees every touch in the window without taking part: it never recognises, so nothing is
    /// cancelled, delayed or blocked.
    private final class TouchWatcher: UIGestureRecognizer {
        init() {
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesBegan = false
            delaysTouchesEnded = false
        }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { CisumGlassActivity.shared.touched() }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { CisumGlassActivity.shared.touched() }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { CisumGlassActivity.shared.touched() }
        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    }
}
#endif
