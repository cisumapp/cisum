#if os(iOS)

import SwiftUI
import UIKit

/// A `UIVisualEffectView` whose blur strength is a dial instead of a style: the blur effect is set
/// inside a paused `UIViewPropertyAnimator` and the animator is parked at `intensity`. A system
/// material is a fixed, heavy frost; this reaches the thin end (a few percent) that glass needs.
/// Public API only.
final class CisumFrostView: UIVisualEffectView {
    private var animator: UIViewPropertyAnimator?
    private var intensity: CGFloat = 0.1
    private var style: UIBlurEffect.Style = .systemUltraThinMaterial

    init() {
        super.init(effect: nil)
        isUserInteractionEnabled = false
        // The animator forgets its position when the app is backgrounded; park it again.
        NotificationCenter.default.addObserver(
            self, selector: #selector(rebuild), name: UIApplication.didBecomeActiveNotification, object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit { animator?.stopAnimation(true) }

    func configure(intensity: CGFloat, style: UIBlurEffect.Style) {
        guard intensity != self.intensity || style != self.style || animator == nil else { return }
        self.intensity = intensity
        self.style = style
        rebuild()
    }

    @objc private func rebuild() {
        animator?.stopAnimation(true)
        effect = nil
        let animator = UIViewPropertyAnimator(duration: 1, curve: .linear) { [style] in
            self.effect = UIBlurEffect(style: style)
        }
        animator.pausesOnCompletion = true
        animator.fractionComplete = intensity
        self.animator = animator
    }
}

struct CisumFrostRepresentable: UIViewRepresentable {
    let intensity: CGFloat
    let style: UIBlurEffect.Style

    func makeUIView(context: Context) -> CisumFrostView {
        let view = CisumFrostView()
        view.configure(intensity: intensity, style: style)
        return view
    }

    func updateUIView(_ view: CisumFrostView, context: Context) {
        view.configure(intensity: intensity, style: style)
    }
}

#endif
