#if os(iOS) && CISUM_PRIVATE_GLASS

import SwiftUI
import UIKit

// Private-API glass tier. Compiled only with CISUM_PRIVATE_GLASS (debug builds; release has none
// of this). It uses the render server's own live backdrop instead of a CPU snapshot, so the
// see-through part costs the app nothing per frame and sees through sheets, modals and the zoom
// player alike.
//
//   body - a CABackdropLayer with a gaussian blur and a saturation boost: the glass itself.
//   rim  - CisumRimView (Metal, public), drawn once per size over this view: specular rim,
//          dispersion fringes, inner shade. A backdrop layer cannot feed pixels to our own shader
//          and the render server's displacement filters only exist from iOS 26, so this tier does
//          not bend the scene; the public snapshot tier does.
//
// Tried and dropped: a second, magnified backdrop layer masked to a ring. The render server drew
// nothing distinct for it.
//
// Names are assembled at runtime and every call is guarded, so a missing class or key leaves a
// plain layer instead of crashing.

final class CisumBackdropGlassView: UIView {
    struct Style: Equatable {
        var cornerRadius: CGFloat?       // nil = capsule
        var blur: CGFloat = 9
        var saturation: CGFloat = 1.6
        var contrast: CGFloat = 1       // <1 compresses the backdrop's range so labels stay readable
        var brightness: CGFloat = 0
    }

    var style = Style() { didSet { if style != oldValue { setNeedsLayout(); applyFilters() } } }

    private let body = CisumBackdropGlassView.makeBackdrop()
    private let bodyMask = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        layer.addSublayer(body)
        body.mask = bodyMask
        applyFilters()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static func makeBackdrop() -> CALayer {
        let name = ["CA", "Backdrop", "Layer"].joined()
        guard let cls = NSClassFromString(name) as? CALayer.Type else { return CALayer() }
        let l = cls.init()
        l.setValue(true, forKey: "enabled")
        l.setValue(1.0, forKey: "scale")
        l.setValue("cisumGlass", forKey: "groupName")
        l.setValue(true, forKey: "allowsInPlaceFiltering")
        return l
    }

    private static func filter(_ type: String, _ values: [String: Any]) -> NSObject? {
        guard let cls = NSClassFromString(["CA", "Filter"].joined()) as? NSObject.Type,
              let f = cls.perform(NSSelectorFromString("filterWithType:"), with: type)?.takeUnretainedValue() as? NSObject
        else { return nil }
        for (k, v) in values { f.setValue(v, forKey: k) }
        return f
    }

    private func applyFilters() {
        var filters: [NSObject] = []
        if let b = Self.filter("gaussianBlur", ["inputRadius": style.blur, "inputNormalizeEdges": true]) { filters.append(b) }
        if let s = Self.filter("colorSaturate", ["inputAmount": style.saturation]) { filters.append(s) }
        if style.contrast != 1, let c = Self.filter("colorContrast", ["inputAmount": style.contrast]) { filters.append(c) }
        if style.brightness != 0, let br = Self.filter("colorBrightness", ["inputAmount": style.brightness]) { filters.append(br) }
        body.setValue(filters, forKey: "filters")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let r = style.cornerRadius.map { min($0, min(bounds.width, bounds.height) / 2) } ?? min(bounds.width, bounds.height) / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.frame = bounds
        bodyMask.frame = bounds
        bodyMask.path = UIBezierPath(roundedRect: bounds, cornerRadius: r).cgPath
        CATransaction.commit()
    }
}

struct CisumBackdropGlassRepresentable: UIViewRepresentable {
    var style: CisumBackdropGlassView.Style
    func makeUIView(context: Context) -> CisumBackdropGlassView { CisumBackdropGlassView() }
    func updateUIView(_ view: CisumBackdropGlassView, context: Context) { view.style = style }
}

#endif
