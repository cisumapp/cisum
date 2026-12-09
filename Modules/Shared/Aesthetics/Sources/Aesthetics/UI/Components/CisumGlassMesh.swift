#if os(iOS) && CISUM_PRIVATE_GLASS

import UIKit

// The edge bend for the private glass tier. The render server can warp a layer through a mesh
// (a private CAMeshTransform): each vertex says which part of the layer's content ("from", unit
// coordinates) is drawn at which place ("to", points). Handing it a grid whose vertices near the
// rim are pushed outward makes the live backdrop bulge toward the edge, clipped by the glass
// mask, which reads as the light bending at the rim. It all happens in the render server every
// frame, including while the page scrolls, so nothing is captured or re-rendered by the app.
//
// The class and selector are assembled at runtime and checked first, so a system without them
// just gets an unwarped backdrop.

enum CisumGlassMesh {
    private struct Vertex {
        var fromX: CGFloat, fromY: CGFloat      // unit coordinates of the content
        var toX: CGFloat, toY: CGFloat, toZ: CGFloat   // where it is drawn, in points
    }

    private struct Face {
        var i0: UInt32, i1: UInt32, i2: UInt32, i3: UInt32
        var w0: Float = 0, w1: Float = 0, w2: Float = 0, w3: Float = 0
    }

    private typealias MakeMesh = @convention(c) (AnyObject, Selector, UInt, UnsafeRawPointer, UInt, UnsafeRawPointer, NSString) -> AnyObject?

    /// `push`: how far the rim vertices move outward, in points. `band`: how deep the bend reaches.
    static func transform(size: CGSize, cornerRadius: CGFloat, push: CGFloat, band: CGFloat) -> AnyObject? {
        guard size.width > 2, size.height > 2, push > 0 else { return nil }
        let className = ["CA", "Mesh", "Transform"].joined()
        let selector = NSSelectorFromString("meshTransformWithVertexCount:vertices:faceCount:faces:depthNormalization:")
        guard let cls = NSClassFromString(className) as? NSObject.Type, cls.responds(to: selector) else { return nil }
        let imp = cls.method(for: selector)
        guard let imp else { return nil }
        let make = unsafeBitCast(imp, to: MakeMesh.self)

        let xs = axis(size.width), ys = axis(size.height)
        let r = min(cornerRadius, min(size.width, size.height) / 2)
        var vertices: [Vertex] = []
        vertices.reserveCapacity(xs.count * ys.count)
        for y in ys {
            for x in xs {
                let p = CGPoint(x: x, y: y)
                let d = signedDistance(p, size: size, radius: r)
                var to = p
                if d > -band {
                    // 0 at `band` points inside, 1 at the rim and beyond; eased so the bend is
                    // concentrated at the edge.
                    let t = min(max((d + band) / band, 0), 1)
                    let eased = t * t * (3 - 2 * t)
                    let n = normal(p, size: size, radius: r)
                    to = CGPoint(x: p.x + n.x * push * eased, y: p.y + n.y * push * eased)
                }
                vertices.append(Vertex(fromX: x, fromY: y, toX: to.x, toY: to.y, toZ: 0))
            }
        }
        var faces: [Face] = []
        let cols = xs.count
        for j in 0..<(ys.count - 1) {
            for i in 0..<(cols - 1) {
                let a = UInt32(j * cols + i), b = a + 1, c = UInt32((j + 1) * cols + i + 1), d = c - 1
                faces.append(Face(i0: a, i1: b, i2: c, i3: d))
            }
        }
        return vertices.withUnsafeBytes { vp in
            faces.withUnsafeBytes { fp in
                make(cls, selector, UInt(vertices.count), vp.baseAddress!, UInt(faces.count), fp.baseAddress!, "none" as NSString)
            }
        }
    }

    /// Grid lines: close together near both ends, where the bend lives, sparse in the middle.
    private static func axis(_ length: CGFloat) -> [CGFloat] {
        let edge: [CGFloat] = [0, 1.5, 3.5, 6, 9, 13, 18, 24]
        guard length > 2 * 24 + 8 else {
            let n = 8
            return (0...n).map { length * CGFloat($0) / CGFloat(n) }
        }
        var out = edge
        let mid = ceil((length - 48) / 36)
        if mid > 1 { for k in 1..<Int(mid) { out.append(24 + (length - 48) * CGFloat(k) / mid) } }
        out += edge.reversed().map { length - $0 }
        return out
    }

    private static func signedDistance(_ p: CGPoint, size: CGSize, radius r: CGFloat) -> CGFloat {
        let hx = size.width / 2, hy = size.height / 2
        let qx = abs(p.x - hx) - hx + r, qy = abs(p.y - hy) - hy + r
        return hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - r
    }

    private static func normal(_ p: CGPoint, size: CGSize, radius r: CGFloat) -> CGPoint {
        let e: CGFloat = 0.75
        let nx = signedDistance(CGPoint(x: p.x + e, y: p.y), size: size, radius: r) - signedDistance(CGPoint(x: p.x - e, y: p.y), size: size, radius: r)
        let ny = signedDistance(CGPoint(x: p.x, y: p.y + e), size: size, radius: r) - signedDistance(CGPoint(x: p.x, y: p.y - e), size: size, radius: r)
        let len = max(hypot(nx, ny), 1e-4)
        return CGPoint(x: nx / len, y: ny / len)
    }
}

#endif
