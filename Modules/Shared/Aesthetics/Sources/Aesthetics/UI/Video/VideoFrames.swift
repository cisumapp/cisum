//
//  VideoFrames.swift
//  Aesthetics
//
//  A silent looping video drawn by SwiftUI itself, frame by frame, so a shader can read it.
//

import AVFoundation
import CoreImage
import QuartzCore
import SwiftUI

/// Plays a local video muted and on a loop, cropped to fill its frame, as SwiftUI images.
///
/// `LoopingVideo` hands the video to a player layer, which is cheaper but invisible to shaders:
/// under `.layerEffect` it renders as a placeholder. Use this one only under an effect.
public struct VideoFrames: View {
    let url: URL

    @State private var source: FrameSource?

    public init(url: URL) {
        self.url = url
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
            if let frame = source?.latestFrame() {
                Image(decorative: frame, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.clear
            }
        }
        // A new URL gets a new player; the old one stops when it is released.
        .task(id: url) { source = FrameSource(url: url) }
        .onDisappear { source = nil }
        .accessibilityHidden(true)
    }
}

/// The player for one URL and the newest frame it has produced.
@MainActor
private final class FrameSource {
    private let player: AVPlayer
    private let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    ])
    private var frame: CGImage?

    /// The shader reads one point per character cell, a few points apart, so a frame this many
    /// pixels wide still gives every cell its own colour, and converting it costs next to nothing.
    private static let width: CGFloat = 240
    private static let context = CIContext(options: [.cacheIntermediates: false])

    init(url: URL) {
        // One item, one output. Not `AVPlayerLooper`: its copies of the item never carried an
        // output added to them, so no frame ever arrived.
        let item = AVPlayerItem(url: url)
        item.add(output)
        player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.actionAtItemEnd = .none
        player.preventsDisplaySleepDuringVideoPlayback = false
        // Never interrupts the music: animated artwork has no sound worth an audio session.
        player.audiovisualBackgroundPlaybackPolicy = .pauses
        player.play()
    }

    /// The frame due now, or the last one when no newer frame has arrived.
    func latestFrame() -> CGImage? {
        // ponytail: the loop is checked here, once per drawn frame, rather than by an end-of-item
        // observer; it only has to loop while something is drawing it.
        if let duration = player.currentItem?.duration, duration.isNumeric, player.currentTime() >= duration {
            player.seek(to: .zero)
        }
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: time),
              let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
        else { return frame }

        var image = CIImage(cvPixelBuffer: buffer)
        let scale = Self.width / image.extent.width
        if scale < 1 {
            image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        frame = Self.context.createCGImage(image, from: image.extent) ?? frame
        return frame
    }
}
