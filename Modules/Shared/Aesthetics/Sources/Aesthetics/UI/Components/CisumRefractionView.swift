#if os(iOS)

import MetalKit
import SwiftUI
import UIKit

// The pre-26 glass's refraction. SwiftUI's own `layerEffect` cannot be used: it hands a shader
// empty pixels for ScrollView and for flat opaque content. So this reads the real rendered pixels
// instead: each tick it renders the page behind the glass (the navigation controller's view,
// which the bar and the mini player are not part of) into a small bitmap covering just the glass
// plus a margin, uploads it, and a Metal fragment shader bends and blurs it. Public API only.
//
// The work only runs while something behind the glass moves; an idle screen costs nothing.

final class CisumRefractionView: MTKView, MTKViewDelegate {
    struct Style: Equatable {
        var cornerRadius: CGFloat?       // nil = capsule
        var tint: SIMD4<Float>           // rgb surface colour, a wash amount
        var look: SIMD4<Float>           // lift, rim light, magnification, saturation
        var ringOnly = false             // draw only the rim band over a live backdrop
        var bevel: Float = 20            // width of the bent band, points
        var refraction: Float = 12       // how far the rim bends the sample point, points
        var dispersion: Float = 0.22
        var blur: Float = 4.5
    }

    var style = Style(cornerRadius: nil, tint: .zero, look: SIMD4(0.2, 0.6, 1.06, 1.3)) {
        didSet { if style != oldValue { lastSignature = nil; needsCapture = true } }
    }
    /// Called when refraction starts or stops being live (a page was found behind the glass).
    var onLive: ((Bool) -> Void)?

    private let margin: CGFloat = 40
    /// Extra snapshot above and below the glass: while the page scrolls, the shader slides over this
    /// instead of re-rendering, so the refraction follows the scroll without any per-frame render.
    private let marginY: CGFloat = 160
    /// The snapshot is blurred, so half the screen's pixel density is plenty and renders ~4x cheaper.
    private var snapshotScale: CGFloat { max(1, ((window?.screen.scale ?? 2) / 2).rounded(.up)) }
    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var texture: MTLTexture?
    private var bitmap: CGContext?
    private var link: CADisplayLink?
    private weak var source: UIView?
    private var scrollViews: [WeakBox<UIScrollView>] = []
    private var lastSearch: CFTimeInterval = 0
    private var lastSignature: Double?
    private var lastRefresh: CFTimeInterval = 0
    private var lastChange: CFTimeInterval = 0
    private var needsCapture = true
    private var isFading = false
    private var fadeTarget: CGFloat = 0
    private let settleDelay: CFTimeInterval = 0.2
    private var isLive = false
    private var capturedOrigin = CGPoint.zero
    private var capturedScroll = CGPoint.zero
    private var capturedSize = CGSize.zero
    private var lastSize = CGSize.zero
    private var validRect = CGRect.zero
    private weak var trackedScroll: UIScrollView?

    init() {
        let device = MTLCreateSystemDefaultDevice()
        super.init(frame: .zero, device: device)
        isOpaque = false
        backgroundColor = .clear
        layer.isOpaque = false
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        enableSetNeedsDisplay = true
        isPaused = true
        isUserInteractionEnabled = false
        alpha = 0
        delegate = self
        guard let device, let library = try? device.makeDefaultLibrary(bundle: .module) else { return }
        queue = device.makeCommandQueue()
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "cisumGlassVertex")
        desc.fragmentFunction = library.makeFunction(name: "cisumGlassFragment")
        desc.colorAttachments[0].pixelFormat = colorPixelFormat
        pipeline = try? device.makeRenderPipelineState(descriptor: desc)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    deinit { link?.invalidate() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil, pipeline != nil else { setLive(false); return }
        let proxy = LinkProxy(self)
        let l = CADisplayLink(target: proxy, selector: #selector(LinkProxy.tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        l.add(to: .main, forMode: .common)
        link = l
        lastSignature = nil
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { lastSignature = nil }

    // MARK: - Tick

    fileprivate func tick() {
        guard window != nil, bounds.width > 1, bounds.height > 1, !isHiddenInHierarchy else { return }
        guard let source = resolveSource() else { setLive(false); return }

        // Rendering the page on the CPU is the expensive part, so it only happens once everything
        // has been still for `settleDelay`. In between, the page behind the glass is a pure
        // translation (a scroll, or the bar sliding away), so the last snapshot is slid by that
        // distance in the shader every tick and the refraction follows in real time.
        let now = CACurrentMediaTime()
        let space = (window?.screen ?? UIScreen.main).coordinateSpace
        let origin = convert(bounds.origin, to: space)
        let scroll = trackedScroll?.contentOffset ?? .zero
        var signature = Double(origin.x) * 7.1 + Double(origin.y) * 3.7 + Double(scroll.x) * 1.0003 + Double(scroll.y) * 1.3
        for box in scrollViews { if let sv = box.value, sv.isTracking || sv.isDecelerating { signature += now } }
        let resized = bounds.size != capturedSize
        if bounds.size != lastSize {
            // Being resized (a menu opening): nothing to slide, wait for it to settle.
            lastSize = bounds.size
            lastChange = now
            needsCapture = true
            setShown(false)
        }
        if signature != lastSignature {
            lastSignature = signature
            lastChange = now
            needsCapture = true
            guard isLive, !resized else { return }
            let shift = CGPoint(x: origin.x - capturedOrigin.x + scroll.x - capturedScroll.x,
                                y: origin.y - capturedOrigin.y + scroll.y - capturedScroll.y)
            // Slid past the snapshot's margin: nothing valid to sample. Take a fresh one (at most
            // 4 per second) rather than smear the edge; the live blur carries the glass meanwhile.
            if abs(shift.x) > margin - 24 || abs(shift.y) > marginY - 24 {
                if now - lastRefresh > 0.25, recapture(source, origin: origin) { return }
                setShown(false)
                return
            }
            draw(shift: shift)
            setShown(true)
            return
        }
        // Images that load in while still: look again every couple of seconds.
        if !needsCapture, now - lastRefresh > 2 { needsCapture = true }
        guard needsCapture, now - lastChange >= settleDelay else { return }
        needsCapture = false
        if recapture(source, origin: origin) { setShown(true) } else { setLive(false) }
    }

    private func recapture(_ source: UIView, origin: CGPoint) -> Bool {
        lastRefresh = CACurrentMediaTime()
        trackedScroll = pickScrollView()
        guard capture(from: source) else { return false }
        capturedOrigin = convert(bounds.origin, to: (window?.screen ?? UIScreen.main).coordinateSpace)
        capturedScroll = trackedScroll?.contentOffset ?? .zero
        capturedSize = bounds.size
        setLive(true)
        draw(shift: .zero)
        setShown(true)
        return true
    }

    /// The scroll view the glass sits over: the largest one on screen that contains its centre.
    private func pickScrollView() -> UIScrollView? {
        let space = (window?.screen ?? UIScreen.main).coordinateSpace
        let centre = convert(CGPoint(x: bounds.midX, y: bounds.midY), to: space)
        var best: UIScrollView?
        var bestArea: CGFloat = 0
        for box in scrollViews {
            guard let sv = box.value, sv.window != nil, !sv.isHidden else { continue }
            let f = sv.convert(sv.bounds, to: space)
            if f.contains(centre), f.width * f.height > bestArea { best = sv; bestArea = f.width * f.height }
        }
        return best
    }

    private func setShown(_ shown: Bool) {
        let target: CGFloat = shown ? 1 : 0
        guard alpha != target, !isFading || fadeTarget != target else { return }
        isFading = true
        fadeTarget = target
        UIView.animate(withDuration: shown ? 0.25 : 0.1, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.alpha = target
        } completion: { _ in self.isFading = false }
    }

    private var isHiddenInHierarchy: Bool {
        // Start above this view: its own alpha is how the settled-snapshot logic fades it in and out.
        var v: UIView? = superview
        while let cur = v {
            if cur.isHidden || cur.alpha < 0.01 { return true }
            v = cur.superview
        }
        return false
    }

    private func setLive(_ live: Bool) {
        guard live != isLive else { return }
        isLive = live
        onLive?(live)
    }

    // MARK: - Finding the page behind the glass

    private func resolveSource() -> UIView? {
        if let s = source, s.window != nil, !s.isHidden, !isDescendant(of: s) { return s }
        let now = CACurrentMediaTime()
        guard now - lastSearch > 0.25, let window else { return nil }
        lastSearch = now
        // The page is the view of a navigation controller. The tab bar and the mini player are
        // drawn by the hosting view above it, so they are not in this snapshot. It may live in a
        // different window than the glass (the player is hosted in an overlay window), so match
        // in screen coordinates across every window of the scene.
        let space = window.screen.coordinateSpace
        let centre = convert(CGPoint(x: bounds.midX, y: bounds.midY), to: space)
        var best: UIView?
        var bestArea: CGFloat = 0
        func visit(_ v: UIView) {
            if v === self { return }
            if v.next is UINavigationController, !v.isHidden, v.alpha > 0.01 {
                let f = v.convert(v.bounds, to: space)
                if f.contains(centre), f.width * f.height > bestArea, !isDescendant(of: v) {
                    best = v; bestArea = f.width * f.height
                }
                return
            }
            for s in v.subviews { visit(s) }
        }
        for w in window.windowScene?.windows ?? [window] { visit(w) }
        source = best
        if let best { scrollViews = collectScrollViews(in: best) } else { scrollViews = [] }
        return best
    }

    private func collectScrollViews(in root: UIView) -> [WeakBox<UIScrollView>] {
        var out: [WeakBox<UIScrollView>] = []
        func visit(_ v: UIView) {
            if let sv = v as? UIScrollView { out.append(WeakBox(sv)) }
            v.subviews.forEach(visit)
        }
        visit(root)
        return out
    }

    // MARK: - Snapshot and upload

    private func capture(from source: UIView) -> Bool {
        guard let device else { return false }
        let scale = snapshotScale
        let space = (window?.screen ?? UIScreen.main).coordinateSpace
        let region = source.convert(convert(bounds, to: space), from: space).insetBy(dx: -margin, dy: -marginY)
        let pw = Int((region.width * scale).rounded(.up)), ph = Int((region.height * scale).rounded(.up))
        let clip = region.intersection(source.bounds)
        validRect = clip.isNull ? .zero : CGRect(x: clip.minX - region.minX, y: clip.minY - region.minY, width: clip.width, height: clip.height)
        guard pw > 0, ph > 0, pw < 4096, ph < 4096 else { return false }

        if bitmap == nil || bitmap!.width != pw || bitmap!.height != ph {
            bitmap = CGContext(
                data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )
            let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: pw, height: ph, mipmapped: true)
            td.usage = [.shaderRead, .renderTarget]
            texture = device.makeTexture(descriptor: td)
        }
        guard let ctx = bitmap, let tex = texture, let data = ctx.data else { return false }

        ctx.saveGState()
        ctx.clear(CGRect(x: 0, y: 0, width: pw, height: ph))
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: -region.minX, y: -region.minY)
        source.layer.render(in: ctx)
        ctx.restoreGState()

        tex.replace(region: MTLRegionMake2D(0, 0, pw, ph), mipmapLevel: 0, withBytes: data, bytesPerRow: pw * 4)
        return true
    }

    // MARK: - Draw

    func draw(in view: MTKView) { draw(shift: .zero) }

    private func draw(shift: CGPoint) {
        guard let queue, let pipeline, let texture, let drawable = currentDrawable,
              let pass = currentRenderPassDescriptor, let cmd = queue.makeCommandBuffer() else { return }
        cmd.makeBlitCommandEncoder().map { $0.generateMipmaps(for: texture); $0.endEncoding() }
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        let scale = Float(window?.screen.scale ?? UIScreen.main.scale)
        var u = GlassUniforms(
            size: SIMD2(Float(bounds.width), Float(bounds.height)),
            texSize: SIMD2(Float(texture.width), Float(texture.height)),
            margin: Float(margin), scale: scale,
            radius: Float(style.cornerRadius ?? min(bounds.width, bounds.height) / 2),
            bevel: style.bevel, refraction: style.refraction, dispersion: style.dispersion, blur: style.blur, adapt: 0.9, texScale: Float(snapshotScale), ringOnly: style.ringOnly ? 1 : 0,
            tint: style.tint, look: style.look, shift: SIMD2(Float(shift.x), Float(shift.y)), marginY: Float(marginY),
            valid: SIMD4(Float(validRect.minX), Float(validRect.minY), Float(validRect.maxX), Float(validRect.maxY))
        )
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&u, length: MemoryLayout<GlassUniforms>.stride, index: 0)
        enc.setFragmentTexture(texture, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}

private struct GlassUniforms {
    var size: SIMD2<Float>
    var texSize: SIMD2<Float>
    var margin: Float
    var scale: Float
    var radius: Float
    var bevel: Float
    var refraction: Float
    var dispersion: Float
    var blur: Float
    var adapt: Float
    var texScale: Float
    var ringOnly: Float
    var tint: SIMD4<Float>
    var look: SIMD4<Float>
    var shift: SIMD2<Float>
    var marginY: Float
    var valid: SIMD4<Float>
}

private final class WeakBox<T: AnyObject> {
    weak var value: T?
    init(_ v: T) { value = v }
}

private final class LinkProxy {
    weak var target: CisumRefractionView?
    init(_ t: CisumRefractionView) { target = t }
    @objc func tick() { target?.tick() }
}

private extension UIView {
    func isDescendant(of ancestor: UIView) -> Bool {
        var v: UIView? = self
        while let cur = v { if cur === ancestor { return true }; v = cur.superview }
        return false
    }
}

struct CisumRefractionRepresentable: UIViewRepresentable {
    var style: CisumRefractionView.Style
    var onLive: (Bool) -> Void

    func makeUIView(context: Context) -> CisumRefractionView { CisumRefractionView() }

    func updateUIView(_ view: CisumRefractionView, context: Context) {
        view.style = style
        view.onLive = onLive
    }
}

#endif
