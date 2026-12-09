//
//  ZeroCopyBridge.swift
//  LiquidGlass
//
//  Created by Alexey Demin on 2025-12-22.
//
//  cisum: keeps upstream's CPU-draws-into-an-IOSurface technique, but as a ring of `depth` buffers
//  so the CPU can draw the next snapshot while the GPU is still reading the previous one.

import CoreVideo

class ZeroCopyBridge {
    static let depth = 3
    private static let colorSpace = CGColorSpaceCreateDeviceRGB()

    let device: MTLDevice
    var textureCache: CVMetalTextureCache?

    private struct Slot {
        let buffer: CVPixelBuffer
        let texture: CVMetalTexture
    }
    private var slots: [Slot] = []
    private var next = 0

    var pixelBuffer: CVPixelBuffer? { slots.isEmpty ? nil : slots[next].buffer }

    init(device: MTLDevice) {
        self.device = device
        let status = CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)
        if status != kCVReturnSuccess {
            print("Failed to create texture cache: \(status)")
        }
    }

    func setupBuffer(width: Int, height: Int) {
        guard let cache = textureCache else { return }
        let attrs = [
            kCVPixelBufferMetalCompatibilityKey: true,
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] // Enables zero-copy via IOSurface
        ] as CFDictionary

        slots = (0..<Self.depth).compactMap { _ in
            var buffer: CVPixelBuffer?
            guard CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attrs, &buffer) == kCVReturnSuccess,
                  let buffer else { return nil }
            var texture: CVMetalTexture?
            CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, buffer, nil, .bgra8Unorm, width, height, 0, &texture)
            return texture.map { Slot(buffer: buffer, texture: $0) }
        }
        next = 0
    }

    func render(actions: (CGContext) -> Void) -> MTLTexture? {
        guard !slots.isEmpty, let cache = textureCache else { return nil }
        let slot = slots[next]
        next = (next + 1) % slots.count
        let buffer = slot.buffer

        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)

        // Lock for CPU writing
        CVPixelBufferLockBaseAddress(buffer, CVPixelBufferLockFlags(rawValue: 0))
        defer {
            // Unlock and flush to propagate changes to GPU
            CVPixelBufferUnlockBaseAddress(buffer, CVPixelBufferLockFlags(rawValue: 0))
            CVMetalTextureCacheFlush(cache, 0)
        }

        let data = CVPixelBufferGetBaseAddress(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)

        // Create CGContext from shared memory
        guard let context = CGContext(
            data: data,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: Self.colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return nil
        }

        actions(context)

        return CVMetalTextureGetTexture(slot.texture)
    }
}
