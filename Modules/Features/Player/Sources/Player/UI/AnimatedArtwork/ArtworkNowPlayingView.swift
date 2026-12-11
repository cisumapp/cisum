//
//  ArtworkNowPlayingView.swift
//  Player
//
//  The Animated Artwork theme's now-playing layout.
//

#if os(iOS)
import Aesthetics
import Models
import PlaybackCore
import SwiftUI
import Utilities

/// The cover (or its video) owns the top of the screen; everything else sits low and centred.
///
/// From the top: the stage (empty over the cover, or lyrics, or the queue), the title and artist
/// centred, a row of the lyrics button, an action capsule and the queue button, the progress bar
/// with the stream between its times, and the transport. In lyrics and queue the title moves
/// into the capsule, which then takes you back to the cover.
struct ArtworkNowPlayingView: View {
    @Environment(PlayerViewModel.self) private var player
    @Environment(\.modelContext) private var modelContext
    @Environment(\.router) private var router
    @Environment(PlayerPresentationController.self) private var presentation

    let isPlayerExpanded: Bool
    let size: CGSize
    let namespace: Namespace.ID
    /// Keeps lyrics and the queue below the record's side discs and their labels (Vinyl theme).
    var stageTopInset: CGFloat = 0

    fileprivate static let rowFont = Font.system(size: 19, weight: .medium)

    /// Critically damped: a tap on lyrics then queue then cover reverses from where it is, no overshoot.
    private static let modeSpring = Animation.spring(response: 0.42, dampingFraction: 1)

    private var mode: NowPlayingMode { player.nowPlayingMode }

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(.white.opacity(0.4))
                .frame(width: 40, height: 5)
                .opacity(isPlayerExpanded ? 1 : 0)
                .padding(.top, 10)

            stage
                .padding(.top, stageTopInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if mode == .artwork {
                titleBlock
                    .padding(.bottom, 30)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            actionRow
                .padding(.bottom, 26)

            progress

            transport
                .padding(.top, 18)
        }
        .padding(.horizontal, 28)
        .padding(.top, AppConstants.safeAreaInsets.top)
        .padding(.bottom, AppConstants.safeAreaInsets.bottom + 8)
        .foregroundStyle(.white)
        .animation(Self.modeSpring, value: mode)
    }

    private func show(_ target: NowPlayingMode) {
        withAnimation(Self.modeSpring) {
            player.nowPlayingMode = player.nowPlayingMode == target ? .artwork : target
        }
    }

    private func openArtist() {
        let page = Artist.findOrInsert(named: player.currentArtist, in: modelContext)
        presentation.collapse()
        router.navigate(to: .artist(id: page.artistID))
    }
}

// MARK: - Parts

private extension ArtworkNowPlayingView {
    /// Lyrics live to the left of the cover and the queue to its right, matching their buttons: lyrics
    /// slide in from the left, the queue from the right, and going from one to the other pushes the first
    /// out the way it came, so the screen reads as one strip you move along.
    @ViewBuilder
    var stage: some View {
        ZStack {
            switch mode {
            case .artwork:
                // The cover is the background (`PlayerBackground`); the stage only keeps its place.
                Color.clear.accessibilityHidden(true)
            case .lyrics:
                LyricsView()
                    .padding(.horizontal, -12)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            case .queue:
                NowPlayingQueueView()
                    .padding(.horizontal, -12)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .environment(\.artworkTheme, true)
        // The list used to end in a hard line where it meets the buttons: it fades out instead. The
        // mask reaches past the sides so a view sliding in or out travels to the screen edge uncut.
        .mask {
            LinearGradient(
                stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                startPoint: .top,
                endPoint: .bottom
            )
            .padding(.horizontal, -60)
        }
    }

    var titleBlock: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(player.currentTitle)
                    .font(.title3.weight(.semibold))
                if player.isExplicit {
                    Image(systemName: "e.square.fill")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.7))
                        .accessibilityLabel("Explicit")
                }
            }
            Button(action: openArtist) {
                Text(player.currentArtist)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .buttonStyle(.cisumPlain)
            .disabled(player.currentArtist.isEmpty)
            .accessibilityHint("Opens the artist's page")
        }
        .lineLimit(1)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    var actionRow: some View {
        HStack(spacing: 16) {
            RoundGlassButton(symbol: "quote.bubble", isOn: mode == .lyrics) { show(.lyrics) }
                .accessibilityLabel(mode == .lyrics ? "Hide Lyrics" : "Lyrics")

            capsule
                .frame(maxWidth: .infinity)

            RoundGlassButton(symbol: "list.bullet", isOn: mode == .queue) { show(.queue) }
                .accessibilityLabel(mode == .queue ? "Hide Queue" : "Queue")
        }
    }

    /// The song's actions over the cover; its name everywhere else, tapping back to the cover.
    @ViewBuilder
    var capsule: some View {
        if mode == .artwork {
            // On iOS 17 and 18 each button lays out about 44 pt wide, so the airy pill (243 pt) is wider
            // than the slot between the two round buttons (214 pt) and pushed every row of the player
            // past the screen edge. The tighter one is the same pill with the gaps closed up.
            ViewThatFits(in: .horizontal) {
                actionPill(spacing: 30, padding: 26)
                actionPill(spacing: 8, padding: 14)
            }
        } else {
            Button { show(.artwork) } label: {
                GlassPill(height: 50, padding: 22, font: .body.weight(.medium), foreground: .white, clear: true) {
                    Text("\(player.currentTitle) • \(player.currentArtist)").lineLimit(1)
                }
            }
            .buttonStyle(MediaPressStyle())
            .accessibilityHint("Shows the artwork")
        }
    }

    private func actionPill(spacing: CGFloat, padding: CGFloat) -> some View {
        GlassPill(height: 50, spacing: spacing, padding: padding, font: Self.rowFont, foreground: .white, clear: true) {
            SongActionButtons(
                title: player.currentTitle,
                artist: player.currentArtist,
                isExplicit: player.isExplicit,
                videoId: player.currentVideoId,
                showsPlaylistButton: true
            )
        }
    }

    var progress: some View {
        // The stream actually playing sits between the two times, where the scrubber leaves room.
        NowPlayingProgressSection()
            .overlay(alignment: .bottom) {
                ActiveStreamLabel()
                    .frame(maxWidth: size.width * 0.45)
                    .offset(y: -2)
            }
    }

    var transport: some View {
        HStack {
            AirPlayButton()
                .frame(width: 40, height: 40)
            Spacer()
            PreviousButton()
            Spacer()
            TogglePlayPauseButton()
                .disabled(player.currentVideoId == nil)
            Spacer()
            ForwardButton()
            Spacer()
            Button {
                player.cyclePlaybackMode()
            } label: {
                Image(systemName: player.playbackMode == .off ? "repeat" : PlaybackModeStyle.icon(player.playbackMode))
                    .font(.title3.weight(.semibold))
                    .opacity(player.playbackMode == .off ? 0.55 : 1)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 40, height: 40)
                    .tapTarget()
            }
            .sensoryFeedback(.selection, trigger: player.playbackMode)
            .accessibilityLabel(PlaybackModeStyle.title(player.playbackMode))
        }
    }
}

/// A 50 pt glass circle, filled brighter while its mode is on.
private struct RoundGlassButton: View {
    let symbol: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            GlassPill(height: 50, width: 50, font: ArtworkNowPlayingView.rowFont, foreground: .white, isOn: isOn, clear: true) {
                Image(systemName: symbol)
            }
        }
        .buttonStyle(MediaPressStyle())
    }
}
#endif
