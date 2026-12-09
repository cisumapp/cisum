import Models

//
//  PlayerBackground.swift
//  cisum
//
//  Created by Aarav Gupta on 28/03/26.
//

#if os(iOS)
import Aesthetics
import Kingfisher
import SwiftUI
import Utilities

struct PlayerBackground: View {
    @Environment(PlayerViewModel.self) private var playerViewModel
    @Environment(\.motionArtwork) private var motionArtwork
    @Environment(PlayerThemeSettings.self) private var themeSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The current album's animated artwork, once it is on the device.
    @State private var motionVideo: URL?

    let isPlayerExpanded: Bool
    let isFullExpanded: Bool
    var canBeExpanded: Bool = true
    /// Collapsed pill height. Drives both the frame and the collapsed corner
    /// radius so the background matches whatever the caller collapses to —
    /// the measured platter height on iOS 26, the island height on iOS 17/18.
    var collapsedHeight: CGFloat = Utilities.AppConstants.dynamicPlayerIslandHeight
    /// The Animated Artwork theme: the looping video instead of the record.
    var showsMotionArtwork = false

    var body: some View {
        ZStack {
            if #unavailable(iOS 26.0), !isPlayerExpanded {
                // The collapsed mini player on iOS 17/18: the same glass as the tab bar.
                Color.clear.cisumGlass(in: Capsule(style: .continuous))
            } else {
                Rectangle()
                    .fill(.bar)
            }

            if canBeExpanded {
                Rectangle()
                    .fill(.ultraThickMaterial)
                    .overlay {
                        ZStack {
                            playerViewModel.currentAccentColor
                                .scaleEffect(1.1)
                                .blur(radius: 10)

                            // The Animated Artwork theme: the video, or the cover until there is
                            // one, under the same dimming as the record so the controls read
                            // the same. ASCII art is this theme's alone; the record stays a record.
                            if showsMotionArtwork {
                                if let motionVideo, isPlayerExpanded {
                                    // A shader cannot read the player layer, so under ASCII the video is
                                    // drawn by SwiftUI instead. The shader modifier stays off the player
                                    // layer entirely: even disabled, it turns a UIKit-backed view into
                                    // SwiftUI's red "prohibited" placeholder.
                                    Group {
                                        if themeSettings.asciiArtwork {
                                            VideoFrames(url: motionVideo)
                                                .asciiArt(cell: themeSettings.asciiCell)
                                        } else {
                                            LoopingVideo(url: motionVideo)
                                        }
                                    }
                                    // Behind the lyrics and the queue the video keeps playing, blurred.
                                    // Scaled up so the blur's soft edge falls outside the screen. A
                                    // critically damped spring, so a quick tap back reverses from where
                                    // the blur is instead of restarting.
                                    .blur(radius: blursVideo ? 40 : 0)
                                    .scaleEffect(blursVideo && !reduceMotion ? 1.2 : 1)
                                    .animation(.smooth(duration: 0.5), value: blursVideo)
                                    .transition(.opacity)
                                } else {
                                    CoverHero(
                                        url: playerViewModel.currentImageURL,
                                        showsCover: playerViewModel.nowPlayingMode == .artwork,
                                        ascii: themeSettings.asciiArtwork,
                                        asciiCell: themeSettings.asciiCell,
                                        grain: themeSettings.coverGrain,
                                        speed: themeSettings.breatheSpeed,
                                        // An album with no video breathes while it plays.
                                        animates: isPlayerExpanded && playerViewModel.isPlaying
                                    )
                                    .transition(.opacity)
                                }
                            } else {
                            Aesthetics.Vinyl(
                                isPlaying: playerViewModel.isPlaying,
                                accentColor: playerViewModel.currentAccentColor,
                                content: {
                                    ArtworkImage(url: playerViewModel.currentImageURL, size: 400)
                                },
                                previous: {
                                    if let pvm = playerViewModel as? PlayerViewModel, let previous = pvm.previousQueuePreviewItem {
                                        KFImage(previous.artworkURL)
                                            .blur(radius: 100)
                                            .downsampling(size: CGSize(width: 256, height: 256))
                                            .resizable()
                                            .scaledToFill()
                                    } else {
                                        Color.clear
                                    }
                                },
                                upnext: {
                                    if let pvm = playerViewModel as? PlayerViewModel, let next = pvm.nextQueuePreviewItem {
                                        KFImage(next.artworkURL)
                                            .blur(radius: 100)
                                            .downsampling(size: CGSize(width: 256, height: 256))
                                            .resizable()
                                            .scaledToFill()
                                    } else {
                                        Color.clear
                                    }
                                },
                                previousTitle: (playerViewModel as? PlayerViewModel)?.previousQueuePreviewItem?.title,
                                previousSubtitle: (playerViewModel as? PlayerViewModel)?.previousQueuePreviewItem?.subtitle,
                                upnextTitle: (playerViewModel as? PlayerViewModel)?.nextQueuePreviewItem?.title,
                                upnextSubtitle: (playerViewModel as? PlayerViewModel)?.nextQueuePreviewItem?.subtitle
                            )
                            }

                            // Over a busy video the controls can sink into it: a colour-matched haze
                            // and a progressive blur rise from the bottom, never fully opaque.
                            if showsMotionArtwork, !showsCoverHero, !blursVideo {
                                ControlsHaze(url: playerViewModel.currentImageURL, fallback: playerViewModel.currentAccentColor)
                                    .transition(.opacity)
                            }

                            // The cover hero brings its own contrast: its colour is darkened for
                            // white text, and dimming it as well would grey the cover out.
                            if dimsBackdrop {
                                ZStack {
                                    Color.black.opacity(0.1)
                                        .scaleEffect(1.8)
                                        .blur(radius: 100)

                                    Color.black.opacity(0.35)
                                }
                                .compositingGroup()
                            }
                        }
                        .compositingGroup()
                    }
                    .opacity(isPlayerExpanded ? 1 : 0)
            }
        }
        .clipShape(.rect(cornerRadius: dynamicCornerRadius))
        .frame(height: isPlayerExpanded ? nil : collapsedHeight)
        // Every played track's album is fetched once and kept, and the next track's is fetched
        // ahead, so the video is usually waiting when the song starts.
        .task(id: showsMotionArtwork ? motionRequest : nil) {
            guard showsMotionArtwork, let motionArtwork, let motionRequest else {
                motionVideo = nil
                return
            }
            motionVideo = motionArtwork.cachedVideo(motionRequest)
            if motionVideo == nil, let fetched = await motionArtwork.fetch(motionRequest), !Task.isCancelled {
                withAnimation(.easeOut(duration: 0.5)) { motionVideo = fetched }
            }
            if let next = playerViewModel.nextQueuePreviewItem {
                _ = await motionArtwork.fetch(MotionArtworkRequest(title: next.title, artist: next.subtitle))
            }
        }
    }

    private var blursVideo: Bool { playerViewModel.nowPlayingMode != .artwork }

    /// The Animated Artwork theme with no video playing: the cover fading into its own colour.
    private var showsCoverHero: Bool {
        showsMotionArtwork && !(motionVideo != nil && isPlayerExpanded)
    }

    /// The black scrim under the controls. Skipped for the cover hero, and for the sharp ASCII
    /// video: its glyphs already sit on black, so dimming them again only greys them out. Behind
    /// lyrics and the queue the blurred ASCII is a colour wash again and gets the scrim back.
    private var dimsBackdrop: Bool {
        if showsCoverHero { return false }
        return !(showsMotionArtwork && themeSettings.asciiArtwork && !blursVideo)
    }

    private var motionRequest: MotionArtworkRequest? {
        guard let ref = playerViewModel.nowPlaying.ref, !ref.title.isEmpty else { return nil }
        return MotionArtworkRequest(
            title: ref.title,
            artist: ref.artist,
            album: ref.album,
            spotifyTrackID: ref.sourceID == "spotify" ? ref.sourceTrackID : nil
        )
    }
}

/// The album's palette colour for a cover: the one the cover hero fades into.
private func albumBackdrop(for url: URL) async -> Color? {
    guard let value = try? await KingfisherManager.shared.retrieveImage(with: ImageColorExtractor.paletteURL(from: url)),
          let data = value.image.pngData(),
          let palette = await ImageColorExtractor.shared.extractPalette(from: data, cacheKey: url.absoluteString)
    else { return nil }
    return palette.background
}

/// The lower half of the Animated Artwork player: two blur layers that each fade in over a different
/// stretch (so the blur grows towards the bottom) under the song's colour, which stays translucent so
/// the video still reads through. Ignores touches.
private struct ControlsHaze: View {
    let url: URL?
    let fallback: Color

    @State private var palette: Color?

    private func fade(from start: CGFloat) -> LinearGradient {
        LinearGradient(
            stops: [.init(color: .clear, location: start), .init(color: .black, location: min(start + 0.35, 1))],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Rectangle().fill(.ultraThinMaterial).mask(fade(from: 0))
                Rectangle().fill(.ultraThinMaterial).mask(fade(from: 0.5))
                // The black keeps white controls readable over a bright video, whose blur would
                // otherwise turn to flat grey; the album's colour goes over it so the palette stays.
                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.2), Color.black.opacity(0.4)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                LinearGradient(
                    colors: [.clear, (palette ?? fallback).opacity(0.4), (palette ?? fallback).opacity(0.7)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(height: proxy.size.height * 0.5)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .animation(.easeInOut(duration: 0.5), value: palette)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: url) {
            guard let url else { palette = nil; return }
            palette = await albumBackdrop(for: url)
        }
    }
}

/// The Animated Artwork theme when the album has no video, or before it arrives: the cover
/// full-bleed across the top, fading into its own edge colour (`ImageColorExtractor`). In lyrics
/// and queue the cover fades away and the colour fills the player.
///
/// Replaces a drifting, blurred cover that read as a generic Apple Music copy.
struct CoverHero: View {
    let url: URL?
    let showsCover: Bool
    let ascii: Bool
    var asciiCell = CGSize(width: 6, height: 9)
    var grain = 0.04
    var speed = 1.0
    let animates: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var backdrop: Color?
    @State private var isLightBackdrop = false

    /// How far down the screen the cover reaches; its last quarter is the fade.
    static let coverHeight = 0.62

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                (backdrop ?? Color.black).overlay(Color.black.opacity(isLightBackdrop ? 0.45 : 0))

                ArtworkImage(url: url, size: proxy.size.width)
                    .frame(width: proxy.size.width, height: proxy.size.height * Self.coverHeight)
                    .coverMotion(!reduceMotion, isPaused: !animates || !showsCover, grain: Float(grain), speed: speed)
                    .asciiArt(ascii, cell: asciiCell)
                    .mask {
                        LinearGradient(
                            stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    // Leaves the way the video does: softening as it fades into its colour.
                    .blur(radius: showsCover ? 0 : 24)
                    .opacity(showsCover ? 1 : 0)
            }
        }
        .ignoresSafeArea()
        .animation(.smooth(duration: 0.45), value: showsCover)
        .animation(.easeInOut(duration: 0.5), value: backdrop)
        .task(id: url) {
            // The palette's edge colour: what the cover's last rows already are, so the fade has no seam.
            guard let url else { backdrop = nil; return }
            guard let color = await albumBackdrop(for: url) else { return }
            backdrop = color
            // A light edge (a white cover) would sink the player's white text: dim it to stay readable.
            isLightBackdrop = PlatformColor(color).perceivedBrightness > 125
        }
    }
}

fileprivate extension PlayerBackground {
    var dynamicCornerRadius: CGFloat {
        isPlayerExpanded ? expandPlayerCornerRadius : collapsedPlayerCornerRadius
    }

    var expandPlayerCornerRadius: CGFloat {
        isFullExpanded ? 0 : UIScreen.deviceCornerRadius
    }

    var collapsedPlayerCornerRadius: CGFloat {
        collapsedHeight / 2
    }
}
#endif
