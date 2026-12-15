//
//  LockScreenArtwork.swift
//  Player
//
//  Videos in the shape the iOS 26 lock screen accepts. On iPhone it takes animated artwork under
//  one key only, the 3:4 one (`MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys` is just
//  `3x4`), and refuses a video whose shape is far from 3:4. Apple Music's motion artwork is square
//  and Spotify's Canvas is 9:16, so neither was shown. This reframes them, and for a track with no
//  video at all makes one from the cover: the same slow breath, warm and cool light, and grain as
//  `CoverMotion` in the player, rendered once into a loop and kept on the device.
//

#if os(iOS)
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import UIKit

@available(iOS 26.0, *)
enum LockScreenArtwork {
    /// 3:4, as the lock screen's tall artwork.
    static let size = CGSize(width: 720, height: 960)
    private static let ratio = size.width / size.height

    // MARK: Cache

    private static let directory: URL = {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LockScreenArtwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    // ponytail: "-v1" in the names, so a change to the look can retire what is kept by bumping it.
    private static func file(_ name: String) -> URL {
        directory.appendingPathComponent("\(name)-v1.mp4")
    }

    // MARK: Reframing a video

    /// `video` as a 3:4 video. One already that shape is returned as it is.
    static func portrait(from video: URL) async -> URL? {
        let asset = AVURLAsset(url: video)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (natural, transform, rate) = try? await track.load(.naturalSize, .preferredTransform, .nominalFrameRate),
              let duration = try? await asset.load(.duration)
        else { return nil }
        let shown = natural.applying(transform)
        let width = abs(shown.width), height = abs(shown.height)
        guard width > 0, height > 0 else { return nil }
        if abs(width / height - ratio) < 0.03 { return video }

        let output = file("p-" + video.deletingPathExtension().lastPathComponent)
        if FileManager.default.fileExists(atPath: output.path) { return output }

        let composition = AVMutableVideoComposition(asset: asset) { request in
            request.finish(with: reframe(request.sourceImage), context: nil)
        }
        composition.renderSize = size
        composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(rate > 1 ? rate.rounded() : 30))

        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { return nil }
        session.videoComposition = composition
        session.timeRange = CMTimeRange(start: .zero, duration: duration)
        let temporary = directory.appendingPathComponent(UUID().uuidString + ".mp4")
        do {
            try await session.export(to: temporary, as: .mp4)
            try FileManager.default.moveItem(at: temporary, to: output)
            return output
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            return nil
        }
    }

    /// A tall picture fills the frame. A square one sits across its middle, over a blurred, dimmed
    /// copy of itself.
    private static func reframe(_ image: CIImage) -> CIImage {
        let extent = image.extent
        let frame = CGRect(origin: .zero, size: size)
        if extent.width / extent.height < 0.9 {
            return fill(image, in: frame)
        }
        let background = blurred(fill(image, in: frame)).applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.25])
        let scale = size.width / extent.width
        let front = image
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let lift = (size.height - extent.height * scale) / 2
        return front.transformed(by: CGAffineTransform(translationX: 0, y: lift)).composited(over: background).cropped(to: frame)
    }

    // MARK: Making a video from a cover

    /// A file name for the cover at `url`. FNV-1a: stable across launches, unlike `hashValue`.
    static func name(for url: URL) -> String {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in url.absoluteString.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01B3
        }
        return String(hash, radix: 16)
    }

    /// A breathing loop of `cover`, kept under `name`.
    static func generated(from cover: UIImage, name: String) async -> URL? {
        let output = file("g-" + name)
        if FileManager.default.fileExists(atPath: output.path) { return output }
        guard let image = CIImage(image: cover) else { return nil }
        return await Task.detached(priority: .utility) { render(image, to: output) }.value
    }

    /// 10 seconds at 24 frames a second: two breaths, one pass of warm and cool light, and the
    /// grain cycling every second, so the end meets the start.
    private static let seconds = 10.0
    private static let fps = 24

    private static func render(_ cover: CIImage, to output: URL) -> URL? {
        let frame = CGRect(origin: .zero, size: size)
        let context = CIContext(options: [.cacheIntermediates: false])
        let temporary = directory.appendingPathComponent(UUID().uuidString + ".mp4")
        guard let writer = try? AVAssetWriter(outputURL: temporary, fileType: .mp4) else { return nil }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 2_500_000],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
        ])
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)

        // What does not change from frame to frame.
        let extent = cover.extent
        let origin = cover.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        let background = blurred(fill(cover, in: frame)).applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.3])
        let fit = size.width / extent.width
        let top = (size.height - extent.height * fit) / 2
        // Grey noise, a few percent bright; the brightness taken off again after it is added.
        let noise = CIFilter.randomGenerator().outputImage!
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.05, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0.05, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: 0.05, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ])

        let total = Int(seconds) * fps
        for index in 0..<total {
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
            let time = Double(index) / Double(fps)
            // 0 = breathed out, 1 = breathed in.
            let breath = 0.5 - 0.5 * cos(2 * .pi * 2 * time / seconds)
            let pulse = 0.05 * sin(2 * .pi * time / seconds)

            let scale = fit * (1 + 0.035 * breath)
            // The picture swells away from a point low in its middle.
            let pivot = CGPoint(x: size.width / 2, y: size.height * 0.4)
            let placed = origin
                .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                .transformed(by: CGAffineTransform(translationX: (size.width - extent.width * scale) / 2,
                                                   y: top + (pivot.y - top) * (1 - scale / fit) - 4 * breath))
            var lit = placed.composited(over: background)
            // Warm and cool light taking turns.
            lit = lit.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1 + pulse, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 1, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 1 - pulse, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ])
            // Grain, a new pattern each twelfth of a second, 12 of them to the loop.
            let step = CGFloat((index / 2) % 12)
            lit = noise
                .transformed(by: CGAffineTransform(translationX: step * 97, y: step * 61))
                .cropped(to: frame)
                .applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: lit.cropped(to: frame)])
                .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.025])

            guard let pool = adaptor.pixelBufferPool else { return nil }
            var buffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else { return nil }
            context.render(lit, to: buffer)
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps))) else { return nil }
        }
        input.markAsFinished()

        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: temporary)
            return nil
        }
        do {
            try? FileManager.default.removeItem(at: output)
            try FileManager.default.moveItem(at: temporary, to: output)
            return output
        } catch {
            return nil
        }
    }

    // MARK: Helpers

    /// Scaled to cover `frame`, cropped to it, at its origin.
    private static func fill(_ image: CIImage, in frame: CGRect) -> CIImage {
        let extent = image.extent
        let scale = max(frame.width / extent.width, frame.height / extent.height)
        let scaled = image
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let dx = (frame.width - extent.width * scale) / 2
        let dy = (frame.height - extent.height * scale) / 2
        return scaled.transformed(by: CGAffineTransform(translationX: dx, y: dy)).cropped(to: frame)
    }

    private static func blurred(_ image: CIImage) -> CIImage {
        image.clampedToExtent().applyingGaussianBlur(sigma: 36).cropped(to: image.extent)
    }
}
#endif
