//
//  MacBackdrop+macOS.swift
//  Player
//
//  The window-wide layers behind the Mac's content, chosen by the Player Appearance theme: the
//  Vinyl theme keeps the record and the washed-out artwork; Animated Artwork replaces both with
//  the cover itself, full-bleed behind the transport.
//

#if os(macOS)
import Aesthetics
import SwiftUI

struct ThemedVinylBackdrop: View {
    @Environment(PlayerViewModel.self) private var player
    private let settings = PlayerThemeSettings.shared

    let leadingInset: CGFloat

    var body: some View {
        if settings.selected == .default {
            VinylBackdrop(
                isPlaying: player.isPlaying,
                accentColor: player.nowPlaying.accentColor,
                leadingInset: leadingInset
            )
        }
    }
}

struct ThemedArtworkBackdrop: View {
    @Environment(PlayerViewModel.self) private var player
    private let settings = PlayerThemeSettings.shared

    var body: some View {
        switch settings.selected {
        case .default:
            PlayerArtworkBackdrop()
        case .animatedArtwork:
            CoverHero(
                url: player.currentImageURL,
                showsCover: true,
                ascii: settings.asciiArtwork,
                asciiCell: settings.asciiCell,
                grain: settings.coverGrain,
                speed: settings.breatheSpeed,
                animates: player.isPlaying
            )
            .allowsHitTesting(false)
        }
    }
}
#endif
