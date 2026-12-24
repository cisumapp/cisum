//
//  NowPlayingPanel+macOS.swift
//  Player
//
//  The Mac's side player. The Animated Artwork player's layout, in a panel down the trailing edge
//  of the window: the cover full-bleed at the top fading into its own colour, a pill that swaps
//  the cover for lyrics or the queue, then the title, the progress bar and the transport. While
//  it is open it replaces the floating transport bar.
//

#if os(macOS)
import Aesthetics
import Models
import PlaybackCore
import SwiftData
import SwiftUI
import Utilities

public struct NowPlayingPanel: View {
    @Environment(PlayerViewModel.self) private var player
    @Environment(\.savedLibrary) private var savedLibrary
    @Environment(\.router) private var router
    @Environment(\.modelContext) private var modelContext
    @State private var isSaved = false
    @State private var isAddingToPlaylist = false
    @Environment(ProgressState.self) private var progress

    /// True for the copy living in the floating window, which is always showing and has a fixed height.
    private let isFloating: Bool

    public init(floating: Bool = false) {
        isFloating = floating
    }

    public var body: some View {
        Group {
            if isFloating || player.showsSidePanel {
                panel
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        // Only the docked copy owns the window; the one inside it must not open another.
        .onChange(of: player.showsFloatingPlayer) { _, isOn in
            guard !isFloating else { return }
            if isOn {
                FloatingPlayerWindow.shared.show(floatingContent)
            } else {
                FloatingPlayerWindow.shared.hide()
            }
        }
    }

    /// The floating window is its own hosting root and inherits nothing, so what the panel reads
    /// from the environment is handed across by hand.
    private var floatingContent: AnyView {
        AnyView(
            NowPlayingPanel(floating: true)
                .environment(player)
                .environment(progress)
                .environment(\.savedLibrary, savedLibrary)
                .environment(\.router, router)
                .modelContext(modelContext)
                .padding(FloatingPlayerWindow.shadowInset)
        )
    }

    public static let width: CGFloat = 350
    static let floatingHeight: CGFloat = 590
    /// Docked, concentric with the window corner; popped out there is no window to match.
    private var cornerRadius: CGFloat {
        isFloating ? 22 : MacWindowMetrics.surfaceCornerRadius
    }
    private static let modeSpring = Animation.spring(response: 0.42, dampingFraction: 1)

    private var mode: NowPlayingMode { player.nowPlayingMode }

    private var panel: some View {
        VStack(spacing: 0) {
            // Above the stage: the lyrics scroll past the top of their frame and, while a song
            // plays, caught the presses meant for these buttons.
            topBar
                .zIndex(1)
            stage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            titleRow
                .padding(.bottom, 14)
            PanelProgress()
                .padding(.bottom, 10)
            transport
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 18)
        // Width before the background and clip, or the panel takes the width the content asks for.
        .frame(width: Self.width, height: isFloating ? Self.floatingHeight : nil)
        .foregroundStyle(.white)
        .background {
            PanelCover(url: player.currentImageURL, showsCover: mode == .artwork, fallback: player.currentAccentColor)
                .frame(width: Self.width)
                // Floating, there is no title bar: drag from the cover, the way a PiP window moves.
                .modifier(WindowDrag(isEnabled: isFloating))
        }
        .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
        .animation(Self.modeSpring, value: mode)
        .task(id: player.currentVideoId) {
            isSaved = await savedLibrary?.isSaved(fingerprint: player.savableTrack.fingerprint) ?? false
        }
        .sheet(isPresented: $isAddingToPlaylist) {
            AddToPlaylistSheet(track: player.savableTrack)
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack {
            HStack(spacing: 6) {
                AirPlayPicker()
                    .frame(width: 28, height: 28)
                    .help("AirPlay")
                Button {
                    withAnimation(.spring(duration: 0.35)) {
                        // Out of the window and onto the screen, or back into the window.
                        player.showsFloatingPlayer = !isFloating
                        player.showsSidePanel = isFloating
                    }
                } label: {
                    Image(systemName: isFloating ? "pip.exit" : "pip.enter")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 28, height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.cisumPlain)
                .help(isFloating ? String(localized: "Dock in the window") : String(localized: "Pop out as a floating player"))
                .accessibilityLabel(isFloating ? String(localized: "Dock player") : String(localized: "Pop out player"))
            }
            .frame(width: 62, alignment: .leading)
            Spacer(minLength: 0)
            modePill
            Spacer(minLength: 0)
            Button {
                withAnimation(.spring(duration: 0.35)) {
                    player.showsSidePanel = false
                    player.showsFloatingPlayer = false
                }
            } label: {
                Image(systemName: "rectangle.bottomhalf.inset.filled")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 28, height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.cisumPlain)
            .frame(width: 62, alignment: .trailing)
            .help(String(localized: "Show the transport bar instead"))
            .accessibilityLabel(String(localized: "Close player"))
        }
        .padding(.bottom, 10)
    }

    private var modePill: some View {
        HStack(spacing: 2) {
            modeButton("quote.bubble", mode: .lyrics, label: String(localized: "Lyrics"))
            modeButton("music.note", mode: .artwork, label: String(localized: "Artwork"))
            modeButton("list.bullet", mode: .queue, label: String(localized: "Queue"))
        }
        .padding(3)
        .background(.black.opacity(0.22), in: .capsule)
        .overlay { Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1) }
    }

    private func modeButton(_ symbol: String, mode target: NowPlayingMode, label: String) -> some View {
        let isOn = mode == target
        return Button {
            withAnimation(Self.modeSpring) { player.nowPlayingMode = target }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 36, height: 26)
                .background(isOn ? Color.white.opacity(0.28) : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.cisumPlain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Stage

    /// Over the cover the stage is empty (the cover is the panel's background); lyrics and the
    /// queue fill it, fading out where they meet the title.
    @ViewBuilder
    private var stage: some View {
        ZStack {
            switch mode {
            case .artwork:
                Color.clear.accessibilityHidden(true)
            case .lyrics:
                LyricsView()
                    .transition(.move(edge: .leading).combined(with: .opacity))
            case .queue:
                NowPlayingQueueView()
                    .environment(\.artworkTheme, true)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .mask {
            LinearGradient(
                stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    // MARK: - Title

    private var titleRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(player.currentTitle.isEmpty ? String(localized: "Not Playing") : player.currentTitle)
                    .font(.system(size: 15, weight: .semibold))
                Button(action: openArtist) {
                    Text(player.currentArtist)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .buttonStyle(.cisumPlain)
                .disabled(player.currentArtist.isEmpty)
                .help(String(localized: "Open the artist's page"))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            iconButton(isSaved ? "star.fill" : "star", help: isSaved ? "Remove from Saved" : "Save") {
                let track = player.savableTrack
                Task { isSaved = await savedLibrary?.toggleSaved(track) ?? isSaved }
            }
            Menu {
                Button { isAddingToPlaylist = true } label: {
                    Label("Add to Playlist", systemImage: "text.badge.plus")
                }
                Button { router.navigate(to: .equalizer) } label: {
                    Label("Equalizer", systemImage: "slider.vertical.3")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 24, height: 24)
                    .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.cisumPlain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
        }
        .disabled(player.currentTitle.isEmpty)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 24, height: 24)
                .contentShape(.rect)
        }
        .buttonStyle(.cisumPlain)
        .help(help)
    }

    private func openArtist() {
        guard !player.currentArtist.isEmpty else { return }
        let page = Artist.findOrInsert(named: player.currentArtist, in: modelContext)
        router.navigate(to: .artist(id: page.artistID))
    }

    // MARK: - Transport

    private var transport: some View {
        HStack {
            Image(systemName: "shuffle")
                .font(.system(size: 15, weight: .medium))
                .opacity(player.playbackMode == .shuffle ? 1 : 0.55)
                .frame(width: 32, height: 32)
                .contentShape(.rect)
                .onTapGesture { player.cyclePlaybackMode() }
                .help(String(localized: "Playback mode"))
            Spacer()
            control("backward.fill", size: 20, help: String(localized: "Previous")) { player.skipToPrevious() }
                .disabled(!player.canSkipBackward)
            Spacer()
            control(player.isPlaying ? "pause.fill" : "play.fill", size: 32, help: player.isPlaying ? String(localized: "Pause") : String(localized: "Play")) {
                player.togglePlayPause()
            }
            .contentTransition(.symbolEffect(.replace))
            Spacer()
            control("forward.fill", size: 20, help: String(localized: "Next")) { player.skipToNext() }
                .disabled(!player.canSkipForward)
            Spacer()
            control(
                player.playbackMode == .repeatOne ? "repeat.1" : "repeat",
                size: 15,
                help: String(localized: "Repeat")
            ) { player.cyclePlaybackMode() }
            .opacity(player.playbackMode == .repeatAll || player.playbackMode == .repeatOne ? 1 : 0.55)
        }
    }

    private func control(_ symbol: String, size: CGFloat, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .frame(minWidth: 32, minHeight: 32)
                .contentShape(.rect)
        }
        .buttonStyle(PressScaleButtonStyle())
        .help(help)
        .accessibilityLabel(help)
    }
}

/// `WindowDragGesture` needs macOS 15; on 14 the floating window just does not drag from the cover.
private struct WindowDrag: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.gesture(WindowDragGesture(), isEnabled: isEnabled)
        } else {
            content
        }
    }
}

/// The cover square across the top, fading into the colour its own edge already is, so the panel
/// reads as the cover continuing down into the controls. Lyrics and the queue let the cover
/// dissolve and leave only the colour.
private struct PanelCover: View {
    let url: URL?
    let showsCover: Bool
    let fallback: Color
    @State private var tint: Color?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                (tint ?? fallback).overlay(Color.black.opacity(0.18))
                if let url {
                    ArtworkImage(url: url, size: proxy.size.width * 2)
                        .frame(width: proxy.size.width, height: proxy.size.width)
                        .clipped()
                        .mask {
                            LinearGradient(
                                stops: [.init(color: .black, location: 0.6), .init(color: .clear, location: 1)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                        .blur(radius: showsCover ? 0 : 24)
                        .opacity(showsCover ? 1 : 0)
                }
            }
        }
        .animation(.smooth(duration: 0.45), value: showsCover)
        .animation(.easeInOut(duration: 0.5), value: tint)
        .task(id: url) {
            guard let url else { tint = nil; return }
            tint = await albumBackdrop(for: url)
        }
    }
}

/// The system AirPlay picker as a plain button.
private struct AirPlayPicker: View {
    var body: some View {
        RoutePicker()
    }
}

/// A full-width bar with the times under it. Reads `currentTime` itself, so only this re-renders
/// at its rate.
struct PanelProgress: View {
    @Environment(PlayerViewModel.self) private var player
    @Environment(ProgressState.self) private var progress
    @State private var dragFraction: Double?
    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                let fraction = dragFraction ?? (player.duration > 0 ? progress.currentTime / player.duration : 0)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.25))
                    Capsule().fill(Color.white.opacity(0.9))
                        .frame(width: geo.size.width * min(max(fraction, 0), 1))
                }
                .frame(height: isHovering || dragFraction != nil ? 6 : 4)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { dragFraction = min(max($0.location.x / geo.size.width, 0), 1) }
                        .onEnded { _ in
                            if let dragFraction { player.seek(to: dragFraction * player.duration) }
                            dragFraction = nil
                        }
                )
            }
            .frame(height: 14)
            .onHover { isHovering = $0 }
            .animation(.spring(response: 0.25, dampingFraction: 1), value: isHovering)

            HStack {
                Text(Self.time(dragFraction.map { $0 * player.duration } ?? progress.currentTime))
                Spacer()
                Text(Self.time(player.duration))
            }
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.7))
        }
    }

    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }
}
#endif
