//
//  LiquidGlassView.swift
//  LiquidGlass
//
//  Created by Alexey Demin on 2025-12-05.
//

import UIKit
internal import simd
internal import MetalKit
internal import MetalPerformanceShaders

struct LiquidGlass {

    /// Maximum number of rectangles supported in the shader.
    static let maxRectangles = 16

    /// Mirror the Metal 'ShaderUniforms' exactly for buffer binding.
    struct ShaderUniforms {
        var resolution: SIMD2<Float> = .zero        // Frame size in pixels.
        var contentsScale: Float = .zero            // Scale factor. 2 for Retina; 3 for Super Retina.
        var touchPoint: SIMD2<Float> = .zero        // Touch position in points (upper-left origin).
        var shapeMergeSmoothness: Float = .zero     // Specifies the distance between elements at which they begin to merge (spacing).
        var cornerRadius: Float = .zero             // Base rounding (e.g., 24 for subtle chamfer). Circle if half the side.
        var cornerRoundnessExponent: Float = 2      // 1 = diamond; 2 = circle; 4 = squircle.
        var materialTint: SIMD4<Float> = .zero      // RGBA; e.g., subtle cyan (0.2, 0.8, 1.0, 1.0)
        var glassThickness: Float                   // Fake parallax depth (e.g., 8-16 px)
        var refractiveIndex: Float                  // 1.45-1.52 for borosilicate glass feel
        var dispersionStrength: Float               // 0.0-0.02; prismatic color split on edges
        var fresnelDistanceRange: Float             // px falloff from silhouette (e.g., 32)
        var fresnelIntensity: Float                 // 0.0-1.0; rim lighting boost
        var fresnelEdgeSharpness: Float             // Power 1.0=linear, 8.0=crisp
        var glareDistanceRange: Float               // Similar to fresnel, but for specular streaks
        var glareAngleConvergence: Float            // 0.0-π; focuses rays toward light dir
        var glareOppositeSideBias: Float            // >1.0 amplifies back-side highlights
        var glareIntensity: Float                   // 1.0-4.0; bloom-like edge fire
        var glareEdgeSharpness: Float               // Matches fresnel for consistency
        var glareDirectionOffset: Float             // Radians; tilts streak asymmetry
        var rectangleCount: Int32 = .zero           // Number of active rectangles
        var rectangles: (                           // Array of rectangles (x, y, width, height) in points, upper-left origin.
            SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
            SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
            SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
            SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>
        ) = (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero,
             .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)
    }

    let shaderUniforms: ShaderUniforms
    let backgroundTextureSizeCoefficient: Double
    let backgroundTextureScaleCoefficient: Double
    let backgroundTextureBlurRadius: Double
    var tintColor: UIColor?
    var shadowOverlay: Bool = false

    static func thumb(magnification: Double = 1) -> Self {
        .init(
            shaderUniforms: .init(
                materialTint: .init(x: 0.9, y: 0.95, z: 1.0, w: 0.15), // Near-clear with cool bias.
                glassThickness: 10,
                refractiveIndex: 1.11,
                dispersionStrength: 5,
                fresnelDistanceRange: 70,
                fresnelIntensity: 0,
                fresnelEdgeSharpness: 0,
                glareDistanceRange: 30,
                glareAngleConvergence: 0,
                glareOppositeSideBias: 0,
                glareIntensity: 0.01,
                glareEdgeSharpness: -0.2,
                glareDirectionOffset: .pi * 0.9,
            ),
            backgroundTextureSizeCoefficient: 1 / magnification,
            backgroundTextureScaleCoefficient: magnification,
            backgroundTextureBlurRadius: 0,
            shadowOverlay: true,
        )
    }

    static let lens = Self.init(
        shaderUniforms: .init(
            glassThickness: 6,
            refractiveIndex: 1.1,
            dispersionStrength: 15,
            fresnelDistanceRange: 70,
            fresnelIntensity: 0,
            fresnelEdgeSharpness: 0,
            glareDistanceRange: 30,
            glareAngleConvergence: 0.1,
            glareOppositeSideBias: 1,
            glareIntensity: 0.1,
            glareEdgeSharpness: -0.1,
            glareDirectionOffset: -.pi / 4,
        ),
        backgroundTextureSizeCoefficient: 1.1,
        backgroundTextureScaleCoefficient: 0.8,
        backgroundTextureBlurRadius: 0,
        shadowOverlay: true,
    )

    static let regular = Self.init(
        shaderUniforms: .init(
            glassThickness: 10,
            refractiveIndex: 1.5,
            dispersionStrength: 5,
            fresnelDistanceRange: 70,
            fresnelIntensity: 0,
            fresnelEdgeSharpness: 0,
            glareDistanceRange: 30,
            glareAngleConvergence: 0.1,
            glareOppositeSideBias: 1,
            glareIntensity: 0.1,
            glareEdgeSharpness: -0.15,
            glareDirectionOffset: -.pi / 4,
        ),
        backgroundTextureSizeCoefficient: 1,
        backgroundTextureScaleCoefficient: 0.2,
        backgroundTextureBlurRadius: 0.3,
        tintColor: UIColor { $0.userInterfaceStyle == .dark ? #colorLiteral(red: 0.13, green: 0.13, blue: 0.14, alpha: 0.78) /* cisum: neutral grey; upstream is navy (0, 0.05, 0.10) */ : #colorLiteral(red: 0.9023525731, green: 0.9509486998, blue: 1, alpha: 0.8002892298) }//.systemBackground.withAlphaComponent(0.8),
    )
}

final class BackdropView: UIView {

    override class var layerClass: AnyClass {
        // CABackdropLayer is a private API that captures content behind the layer
        NSClassFromString("CABackdropLayer") ?? CALayer.self
    }

    init() {
        super.init(frame: .zero)

        // Configure backdrop view
        isUserInteractionEnabled = false
        layer.setValue(false, forKey: "layerUsesCoreImageFilters")

        // Configure backdrop layer properties (private API)
        layer.setValue(true, forKey: "windowServerAware")
        layer.setValue(UUID().uuidString, forKey: "groupName")
//        layer.setValue(1.0, forKey: "scale")  // Full resolution for capture
//        layer.setValue(0.0, forKey: "bleedAmount")
//        layer.setValue(false, forKey: "allowsHitTesting")
//        layer.setValue(true, forKey: "captureOnly")
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

final class ShadowView: UIView {

    init() {
        super.init(frame: .zero)

        isUserInteractionEnabled = false
        backgroundColor = .clear
        layer.compositingFilter = "multiplyBlendMode"
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let shadowRadius = 3.5
        let path = UIBezierPath(roundedRect: bounds.insetBy(dx: -1, dy: -shadowRadius / 2), cornerRadius: bounds.height / 2)
        let innerPill = UIBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: shadowRadius / 2), cornerRadius: bounds.height / 2).reversing()
        path.append(innerPill)
        layer.shadowPath = path.cgPath
        layer.shadowRadius = shadowRadius
        layer.shadowOpacity = 0.2
        layer.shadowOffset = .init(width: 0, height: shadowRadius + 2)
    }
}

final class LiquidGlassRenderer {
    @MainActor static let shared = LiquidGlassRenderer()

    let device: MTLDevice
    let pipelineState: MTLRenderPipelineState

    private init() {
        guard let device = MTLCreateSystemDefaultDevice() else {
            fatalError("Metal not supported")
        }
        self.device = device

#if SWIFT_PACKAGE
        let library = try! device.makeDefaultLibrary(bundle: .module)
#else
        let mainBundle = Bundle(for: LiquidGlassView.self)
        let bundleURL = mainBundle.url(forResource: "LiquidGlassKitShaderResources", withExtension: "bundle")!
        let library = try! device.makeDefaultLibrary(bundle: Bundle(url: bundleURL)!)
#endif

        let vertexFunction = library.makeFunction(name: "fullscreenQuad")!
        let fragmentFunction = library.makeFunction(name: "liquidGlassEffect")!

        let pipelineDescriptor = MTLRenderPipelineDescriptor()
        pipelineDescriptor.vertexFunction = vertexFunction
        pipelineDescriptor.fragmentFunction = fragmentFunction
        pipelineDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm  // Match MTKView

        self.pipelineState = try! device.makeRenderPipelineState(descriptor: pipelineDescriptor)
    }
}

final class LiquidGlassView: MTKView {

    let liquidGlass: LiquidGlass

    var commandQueue: MTLCommandQueue!
    var uniformsBuffer: MTLBuffer!
    var zeroCopyBridge: ZeroCopyBridge!

    // cisum: snapshot buffers the GPU has not finished with; draw() skips a frame rather than wait.
    private let slotsFree = DispatchSemaphore(value: ZeroCopyBridge.depth)
    // cisum: the blur kernel is built once per sigma, not once per frame.
    private var blurKernel: MPSImageGaussianBlur?
    private var blurSigma: Float = 0
    /// cisum: when this view last took a snapshot (the governor lets the stalest through first).
    var lastCapture: CFTimeInterval = 0

    // Background texture for the shader
    private var backgroundTexture: MTLTexture?

    /// Whether to automatically capture superview on each frame. 
    /// Set to false for manual control via `captureBackground()`.
    var autoCapture: Bool = true

    var touchPoint: CGPoint? = nil

    var frames: [CGRect] = []

    // Shadow overlay subview
    private weak var shadowView: ShadowView?

    // Backdrop capture view (stays in superview, contains only CABackdropLayer)
    private let backdropView = BackdropView()

    init(_ liquidGlass: LiquidGlass) {
        self.liquidGlass = liquidGlass

        super.init(frame: .zero, device: LiquidGlassRenderer.shared.device)
        
        if liquidGlass.shadowOverlay {
            let shadowView = ShadowView()
            addSubview(shadowView)
            self.shadowView = shadowView
        }
        setupMetal()
//        layer.shouldRasterize = true
//        preferredFramesPerSecond = 30
//        clipsToBounds = true
//        autoResizeDrawable = false
//        contentMode = .center
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) not implemented")
    }

    func setupMetal() {
        guard let device else { return }

        commandQueue = device.makeCommandQueue()!

        // Uniforms buffer (update per frame)
        uniformsBuffer = device.makeBuffer(length: MemoryLayout<LiquidGlass.ShaderUniforms>.stride, options: [])!

        zeroCopyBridge = .init(device: device)

        // Make view transparent so we can see the effect
        isOpaque = false
        layer.isOpaque = false

        autoResizeDrawable = false // cisum: sized from the animated geometry in `trackAnimatedGeometry`
        isPaused = false // Enable to manually control drawing via `draw(_:)`
//        enableSetNeedsDisplay = true  // Allow setNeedsDisplay() to trigger draws
    }

    // MARK: - Background Capture

    func captureBackground(commandBuffer: MTLCommandBuffer? = nil) {
        let started = CACurrentMediaTime()
        defer {
            let spent = CACurrentMediaTime() - started
            lastCapture = started
            LiquidGlassBudget.shared.spend(spent)
            LiquidGlassStats.recordCapture(spent)
        }
        if #available(iOS 26.2, *) {
            captureRootView(commandBuffer: commandBuffer)
        } else {
            captureBackdrop(commandBuffer: commandBuffer)
        }
    }

    /// cisum: whether any of this view can be seen: in a window, not hidden or transparent
    /// anywhere up its layer chain (SwiftUI fades with layer opacity), and inside the window's bounds.
    var isOnScreen: Bool {
        guard let window, !isHidden, alpha > 0.01 else { return false }
        var current: CALayer? = layer
        while let l = current {
            if l.isHidden || l.opacity < 0.01 { return false }
            current = l.superlayer
        }
        let presented = layer.presentation() ?? layer
        return presented.convert(presented.bounds, to: window.layer).intersects(window.bounds)
    }

    /// Captures the background content via root View using (presentation) Layer render.
    /// High CPU usage.
    func captureRootView(commandBuffer: MTLCommandBuffer?) {
        guard let rootView = findRootView() else { return }

        let sizeCoefficient = liquidGlass.backgroundTextureSizeCoefficient
        let scaleCoefficient = layer.contentsScale * liquidGlass.backgroundTextureScaleCoefficient

        // Determine our on-screen rect in the root view coordinate space.
        // IMPORTANT: During `UIView.animate`, the view's *model* layer jumps to the final frame
        // immediately; the in-flight position lives in the *presentation* layer. Using the
        // presentation layer makes the captured background track the view while it animates.
        let currentLayer = layer.presentation() ?? layer
        let frameInRoot = currentLayer.convert(currentLayer.bounds, to: rootView.layer)

        // Expand capture area around the MTKView center (in root view coordinates)
        let captureSize = CGSize(width: frameInRoot.width * sizeCoefficient,
                                 height: frameInRoot.height * sizeCoefficient)
        let captureRectInRoot = CGRect(x: frameInRoot.midX - captureSize.width / 2,
                                       y: frameInRoot.midY - captureSize.height / 2,
                                       width: captureSize.width,
                                       height: captureSize.height)

        backgroundTexture = zeroCopyBridge.render { context in
            // Hide self temporarily for clean background capture
            let wasHidden = isHidden
            isHidden = true
            defer { isHidden = wasHidden }

            // Transform to render the portion of root view under our capture rect:
            context.scaleBy(x: scaleCoefficient, y: scaleCoefficient)
            context.translateBy(x: -captureRectInRoot.origin.x, y: -captureRectInRoot.origin.y)
//            context.interpolationQuality = .none

            let rootViewLayer = rootView.layer.presentation() ?? rootView.layer
            rootViewLayer.render(in: context)
        }

        blurTexture(in: commandBuffer)
    }

    /// Captures the background content via CABackdropLayer using drawHierarchy.
    /// Noticeable rendering delay.
    func captureBackdrop(commandBuffer: MTLCommandBuffer?) {
        guard let superview else { return }
        
        let sizeCoefficient = liquidGlass.backgroundTextureSizeCoefficient

        // Calculate frame using presentation layer for smooth animation tracking
        let currentLayer = layer.presentation() ?? layer
        let frameInSuperview = currentLayer.convert(currentLayer.bounds, to: superview.layer)
        let captureSize = CGSize(width: frameInSuperview.width * sizeCoefficient,
                                 height: frameInSuperview.height * sizeCoefficient)
        let captureOrigin = CGPoint(x: frameInSuperview.midX - captureSize.width / 2,
                                    y: frameInSuperview.midY - captureSize.height / 2)
        
        // Position backdrop view and layer
        let backdropFrame = CGRect(origin: captureOrigin, size: captureSize)
        if backdropView.frame != backdropFrame { backdropView.frame = backdropFrame } // cisum: skip no-op writes

        // Ensure backdrop view is in superview (below us)
        if backdropView.superview !== superview {
            superview.insertSubview(backdropView, belowSubview: self)
        }
        
        // Capture using drawHierarchy (gets windowserver-composited content)
        backgroundTexture = zeroCopyBridge.render { context in
            // cisum: fit the (possibly animating) capture rect to the buffer, which was sized for the model frame.
            context.scaleBy(x: CGFloat(context.width) / captureSize.width, y: CGFloat(context.height) / captureSize.height)

            UIGraphicsPushContext(context)
            backdropView.drawHierarchy(in: backdropView.bounds, afterScreenUpdates: false)
            UIGraphicsPopContext()
        }

        blurTexture(in: commandBuffer)
    }

    func blurTexture(in pipelined: MTLCommandBuffer?) {
        guard liquidGlass.backgroundTextureBlurRadius > 0,
              let device,
              var backgroundTexture else { return }

        // Apply GPU-accelerated Gaussian blur via MPS
        // Scale blur radius to pixels
        let sigma = Float(liquidGlass.backgroundTextureBlurRadius * layer.contentsScale)
        if blurKernel == nil || blurSigma != sigma {
            let blur = MPSImageGaussianBlur(device: device, sigma: sigma)
            blur.edgeMode = .clamp
            blurKernel = blur
            blurSigma = sigma
        }

        if let pipelined {
            // cisum: encoded ahead of this frame's draw in the same command buffer; the GPU orders
            // them, so the main thread never waits for the blur.
            blurKernel?.encode(commandBuffer: pipelined, inPlaceTexture: &backgroundTexture, fallbackCopyAllocator: nil)
        } else if let commandBuffer = commandQueue.makeCommandBuffer() {
            blurKernel?.encode(commandBuffer: commandBuffer, inPlaceTexture: &backgroundTexture, fallbackCopyAllocator: nil)
            commandBuffer.commit()
            commandBuffer.waitUntilCompleted()
        }
    }

    // cisum: the geometry the uniforms were last built for (see `trackAnimatedGeometry`).
    private var uniformSize: CGSize = .zero
    private var uniformCorner: CGFloat = -1

    func updateUniforms(size: CGSize? = nil, cornerRadius: CGFloat? = nil) {
        var uniforms = liquidGlass.shaderUniforms
        let scaleFactor = layer.contentsScale
        let size = size ?? bounds.size
        let cornerRadius = cornerRadius ?? layer.cornerRadius
        uniformSize = size
        uniformCorner = cornerRadius
        let localBounds = CGRect(origin: .zero, size: size)

        uniforms.resolution = .init(x: Float(size.width * scaleFactor),
                                    y: Float(size.height * scaleFactor))
        uniforms.contentsScale = Float(scaleFactor)

        uniforms.shapeMergeSmoothness = 0.2

        // Assign rectangles from frames array, or use bounds if empty
        let effectiveFrames = frames.isEmpty ? [localBounds] : frames
        uniforms.rectangleCount = Int32(min(effectiveFrames.count, LiquidGlass.maxRectangles))

        // Convert CGRect frames to SIMD4<Float> (x, y, width, height)
        var rects: [SIMD4<Float>] = []
        for i in 0..<LiquidGlass.maxRectangles {
            if i < effectiveFrames.count {
                let frame = effectiveFrames[i]
                rects.append(SIMD4<Float>(
                    Float(frame.origin.x),
                    Float(frame.origin.y),
                    Float(frame.width),
                    Float(frame.height)
                ))
            } else {
                rects.append(.zero)
            }
        }
        uniforms.rectangles = (
            rects[0], rects[1], rects[2], rects[3],
            rects[4], rects[5], rects[6], rects[7],
            rects[8], rects[9], rects[10], rects[11],
            rects[12], rects[13], rects[14], rects[15]
        )

        if let touchPoint {
            uniforms.touchPoint = .init(x: Float(touchPoint.x), y: Float(touchPoint.y))
        }

//        uniforms.cornerRoundnessExponent = (layer.cornerCurve == .continuous) ? 4 : 2
        uniforms.cornerRadius = Float(cornerRadius)

        if let tintColor = liquidGlass.tintColor {
            // cisum: resolve for this view's appearance, not whichever trait collection is current.
            uniforms.materialTint = tintColor.resolvedColor(with: traitCollection).toSimdFloat4()
        }

        uniformsBuffer.contents().assumingMemoryBound(to: LiquidGlass.ShaderUniforms.self).pointee = uniforms

//        setNeedsDisplay()
//        draw(bounds)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.userInterfaceStyle != previousTraitCollection?.userInterfaceStyle { updateUniforms() }
    }

    /// cisum: while SwiftUI or UIKit animates this view's size or corner radius, the model values jump
    /// to the end state and only the presentation layer is in between. Upstream built its uniforms and
    /// drawable from the model values, so a morphing surface drew its final shape stretched into the
    /// in-between frame. Follow the presentation values instead.
    private func trackAnimatedGeometry() {
        guard let presented = layer.presentation() else { return }
        let size = presented.bounds.size
        let corner = presented.cornerRadius
        guard size != uniformSize || corner != uniformCorner, size.width > 0, size.height > 0 else { return }
        updateUniforms(size: size, cornerRadius: corner)
        let scale = layer.contentsScale
        drawableSize = CGSize(width: size.width * scale, height: size.height * scale)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        updateUniforms()

        let scale = layer.contentsScale * liquidGlass.backgroundTextureSizeCoefficient * liquidGlass.backgroundTextureScaleCoefficient
        let width = Int(bounds.width * scale)
        let height = Int(bounds.height * scale)
        zeroCopyBridge.setupBuffer(width: width, height: height)
        drawableSize = CGSize(width: bounds.width * layer.contentsScale, height: bounds.height * layer.contentsScale)

        shadowView?.frame = bounds
    }

    override func draw(_ rect: CGRect) {
        // cisum: meter; skip surfaces nobody can see, frames over the main-thread budget, and frames
        // whose snapshot buffers the GPU is still reading. A skipped draw leaves the last frame on screen.
        let started = CACurrentMediaTime()
        if LiquidGlassTuning.skipHidden, !isOnScreen {
            LiquidGlassStats.recordDraw(0, skipped: true)
            return
        }
        var slotHeld = false
        if autoCapture {
            if LiquidGlassTuning.budget, !LiquidGlassBudget.shared.admit(self) {
                LiquidGlassStats.recordDraw(0, skipped: true)
                return
            }
            if LiquidGlassTuning.pipeline {
                guard slotsFree.wait(timeout: .now()) == .success else {
                    LiquidGlassStats.recordDraw(0, skipped: true)
                    return
                }
                slotHeld = true
            }
        }
        defer { LiquidGlassStats.recordDraw(CACurrentMediaTime() - started, skipped: false) }
        trackAnimatedGeometry()

        guard let commandBuffer = commandQueue.makeCommandBuffer() else {
            if slotHeld { slotsFree.signal() }
            return
        }

        // Auto-capture background from superview if enabled
        if autoCapture {
            captureBackground(commandBuffer: slotHeld ? commandBuffer : nil)
        }

        guard let drawable = currentDrawable,
              let renderPassDesc = currentRenderPassDescriptor,
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDesc) else {
            if slotHeld { slotsFree.signal() }
            return
        }

        encoder.setRenderPipelineState(LiquidGlassRenderer.shared.pipelineState)
        encoder.setFragmentBuffer(uniformsBuffer, offset: 0, index: 0)
        
        if let texture = backgroundTexture {
            encoder.setFragmentTexture(texture, index: 0)
        }

        // Draw fullscreen quad (vertices generated in vertex shader)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()

        if slotHeld {
            let free = slotsFree
            commandBuffer.addCompletedHandler { _ in free.signal() }
        }
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

extension UIColor {
    func toSimdFloat4() -> SIMD4<Float> {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return .init(x: Float(r), y: Float(g), z: Float(b), w: Float(a))
    }
}

// Helpers: Lerp for damping, UIColor to Half4
//private func lerp(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ t: Float) -> SIMD2<Float> {
//    return a * (1 - t) + b * t
//}

extension UIView {
    /// Finds the root view in the view hierarchy.
    func findRootView() -> UIView? {
        var current: UIView? = superview
        while let parent = current?.superview {
            current = parent
        }
        return current
    }
}
