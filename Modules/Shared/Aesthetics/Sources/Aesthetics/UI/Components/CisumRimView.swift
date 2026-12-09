#if os(iOS)

import MetalKit
import SwiftUI
import UIKit

/// The glass's own light: specular rim, dispersion fringes, inner shade, gloss. A Metal fragment
/// shader draws it once when the size or style changes, and it never reads the backdrop, so it
/// costs nothing while content scrolls. Sits over a live backdrop blur.
final class CisumRimView: MTKView, MTKViewDelegate {
    struct Style: Equatable {
        var cornerRadius: CGFloat?   // nil = capsule
        var rim: Float = 0.9
        var fringe: Float = 0.30
        var shade: Float = 0.10
        var gloss: Float = 0.10
    }

    var style = Style(cornerRadius: nil) { didSet { if style != oldValue { setNeedsDisplay() } } }

    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?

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
        delegate = self
        guard let device, let library = try? device.makeDefaultLibrary(bundle: .module) else { return }
        queue = device.makeCommandQueue()
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "cisumGlassVertex")
        desc.fragmentFunction = library.makeFunction(name: "cisumRimFragment")
        desc.colorAttachments[0].pixelFormat = colorPixelFormat
        pipeline = try? device.makeRenderPipelineState(descriptor: desc)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { setNeedsDisplay() }

    func draw(in view: MTKView) {
        guard let queue, let pipeline, let drawable = currentDrawable, let pass = currentRenderPassDescriptor,
              let cmd = queue.makeCommandBuffer(), let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        var u = RimUniforms(
            size: SIMD2(Float(bounds.width), Float(bounds.height)),
            scale: Float(window?.screen.scale ?? UIScreen.main.scale),
            radius: Float(style.cornerRadius ?? min(bounds.width, bounds.height) / 2),
            rim: style.rim, fringe: style.fringe, shade: style.shade, gloss: style.gloss
        )
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&u, length: MemoryLayout<RimUniforms>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}

private struct RimUniforms {
    var size: SIMD2<Float>
    var scale: Float
    var radius: Float
    var rim: Float
    var fringe: Float
    var shade: Float
    var gloss: Float
}

struct CisumRimRepresentable: UIViewRepresentable {
    var style: CisumRimView.Style
    func makeUIView(context: Context) -> CisumRimView { CisumRimView() }
    func updateUIView(_ view: CisumRimView, context: Context) { view.style = style }
}

#endif
