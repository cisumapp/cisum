//
//  DiscPlayer+macOS.swift
//  Player
//
//  The Mac's full-window player: the queue as records on a slanted line. The one in the middle is
//  playing, the ones to its left are behind it and the ones to its right are coming. Dragging, the
//  arrow keys or a click rolls them along the line like wheels. Shape and spacing follow the "3D CD
//  Disc Carousel" (21st.dev, MIT), measured from its live demo; the discs are cisum's own vinyl.
//

#if os(macOS)
import Aesthetics
import Models
import SwiftUI

/// Where one record sits on the line, as a function of how far it is from the centre.
///
/// `offset` is in records: 0 is the one playing, -1 the one before it, +1 the one after. The line
/// climbs to the right and the records to the right are nearer the viewer, so they are bigger.
struct DiscPose {
    /// From the screen centre, already scaled for depth.
    let x: CGFloat
    let y: CGFloat
    let scale: CGFloat
    /// Degrees about the vertical axis. The centre record is turned 22°, each step along the line
    /// changes it by 10°, and it never turns back the other way.
    let tilt: Double
    /// Degrees the print has rolled. A record moving along the line turns by the distance it
    /// travels (1.02 sides over a circumference of π sides is about 110°), so it rolls, not slides.
    let roll: Double
    let opacity: Double

    private static let perspective = 3.2

    init(offset: Double, side: CGFloat) {
        let d = min(max(offset, -3.5), 3.5)
        // Positive is toward the viewer. Perspective divides by the distance left to the camera.
        let scale = Self.perspective / (Self.perspective - 0.42 * d)
        self.scale = scale
        x = side * 1.02 * d * scale
        y = -side * 0.24 * d * scale
        tilt = max(22 - 10 * d, 0)
        roll = 110 * d
        // Fully there out to two places either side of the centre, gone by three.
        opacity = min(max(3 - abs(offset), 0), 1)
    }
}

/// The overlay itself. Handed out by `PlayerModule.discPlayer()` and drawn above the whole window.
public struct DiscPlayer: View {
    @Environment(PlayerViewModel.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool
    /// The drag so far, in records. Positive pulls the earlier ones toward the centre.
    @State private var drag = 0.0

    public init() {}

    public var body: some View {
        if player.showsDiscPlayer {
            content
                .transition(.opacity)
        }
    }

    private var roll: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.6, dampingFraction: 0.82)
    }

    private var content: some View {
        GeometryReader { proxy in
            ZStack {
                backdrop
                stage(in: proxy.size)
                chrome
            }
        }
        .foregroundStyle(.white)
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onAppear { isFocused = true }
        .onExitCommand(perform: close)
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .onKeyPress(.space) { player.togglePlayPause(); return .handled }
    }

    // MARK: - Backdrop

    /// The cover, heavily blurred, under a dark wash, so the colour of the room follows the record.
    private var backdrop: some View {
        ZStack {
            Color.black
            ArtworkImage(url: player.currentImageURL, size: 200)
                .scaleEffect(1.4)
                .blur(radius: 70)
                .opacity(0.5)
                .id(player.currentImageURL)
                .transition(.opacity)
            RadialGradient(
                colors: [.clear, .black.opacity(0.65)],
                center: .center,
                startRadius: 80,
                endRadius: 900
            )
        }
        .animation(.easeInOut(duration: 0.6), value: player.currentImageURL)
        .ignoresSafeArea()
    }

    // MARK: - Stage

    private var count: Int { player.queue.count }
    private var index: Int { player.queue.position ?? 0 }

    @ViewBuilder
    private func stage(in size: CGSize) -> some View {
        if player.queue.isEmpty {
            Text(String(localized: "Nothing in the queue"))
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
        } else {
            // Bigger on a bigger window, but never so big the line runs out of room.
            let side = min(max(min(size.width, size.height) * 0.5, 170), min(size.width * 0.38, 420))
            // Dragging one record's spacing moves the line by one record.
            let unit = side * 1.02
            let pos = min(max(Double(index) - drag, -0.4), Double(count) - 0.6)
            let first = max(0, Int(pos.rounded(.down)) - 3)
            let last = min(count - 1, Int(pos.rounded(.up)) + 3)

            ZStack {
                ForEach(first ... last, id: \.self) { i in
                    disc(i, pos: pos, side: side)
                }
            }
            .frame(width: size.width, height: size.height)
            .offset(y: size.height * 0.03)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { drag = $0.translation.width / unit }
                    .onEnded { value in
                        // A flick carries: land where the drag was heading, not where it stopped.
                        let heading = Double(index) - value.predictedEndTranslation.width / unit
                        let target = min(max(Int(heading.rounded()), 0), count - 1)
                        withAnimation(roll) {
                            drag = 0
                            if target != index { player.playQueueEntry(at: target) }
                        }
                    }
            )
            // Tracks that change on their own (the song ends) roll the line too.
            .animation(roll, value: index)
        }
    }

    private func disc(_ i: Int, pos: Double, side: CGFloat) -> some View {
        let d = Double(i) - pos
        let pose = DiscPose(offset: d, side: side)
        let ref = player.queue.entries[i]

        return VinylDisk(size: side, rotation: pose.roll, grooveOpacity: 0.9) {
            ArtworkImage(url: ref.artworkURL, size: side)
        }
        .shadow(color: .black.opacity(0.55), radius: side * 0.07, y: side * 0.04)
        .contentShape(.circle)
        .onTapGesture { tap(i) }
        // Applied inside out: tip back, turn about the vertical axis, lean, then place on the line.
        .rotation3DEffect(.degrees(8), axis: (1, 0, 0), perspective: 0.3)
        .rotation3DEffect(.degrees(pose.tilt), axis: (0, 1, 0), perspective: 0.3)
        .rotationEffect(.degrees(-6))
        .scaleEffect(pose.scale)
        .offset(x: pose.x, y: pose.y)
        .opacity(pose.opacity)
        .zIndex(100 - abs(d))
        .accessibilityLabel("\(ref.title), \(ref.artist)")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Chrome

    private var chrome: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                credits
                Spacer(minLength: 24)
                closeButton
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom) {
                Text("Drag · ← →")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, alignment: .leading)
                transport
                Text(player.queue.isEmpty ? "" : "\(String(format: "%02d", index + 1)) / \(String(format: "%02d", count))")
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 52)
        .padding(.bottom, 30)
        .overlay(alignment: .topLeading) {
            // The window's own controls sit under this overlay, so it carries its own.
            WindowControls()
                .padding(.leading, 14)
                .padding(.top, 14)
        }
    }

    private var credits: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(player.currentTitle.isEmpty ? String(localized: "Not Playing") : player.currentTitle)
                .font(.system(size: 32, weight: .regular, design: .serif))
                .lineLimit(2)
                .padding(.bottom, 10)
            creditRow("Artist", player.currentArtist)
            creditRow(String(localized: "Length"), PanelProgress.time(player.duration))
            creditRow(String(localized: "Up next"), upNext)
        }
        .frame(width: 280, alignment: .leading)
        .animation(.easeOut(duration: 0.25), value: player.currentTitle)
    }

    private var upNext: String {
        guard let next = player.queue.position.map({ $0 + 1 }), player.queue.entries.indices.contains(next) else { return "—" }
        return player.queue.entries[next].title
    }

    private func creditRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .foregroundStyle(.white.opacity(0.5))
            Spacer(minLength: 8)
            Text(value.isEmpty ? "—" : value)
                .lineLimit(1)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.vertical, 7)
        .overlay(alignment: .top) {
            Rectangle().fill(.white.opacity(0.2)).frame(height: 1)
        }
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(.white.opacity(0.12), in: .circle)
                .overlay { Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1) }
                .contentShape(.circle)
        }
        .buttonStyle(PressScaleButtonStyle())
        .help("Close (Esc)")
        .accessibilityLabel(String(localized: "Close player"))
    }

    private var transport: some View {
        VStack(spacing: 12) {
            PanelProgress()
                .frame(width: 360)
            HStack(spacing: 26) {
                control("shuffle", size: 14, help: String(localized: "Shuffle"), isOn: player.playbackMode == .shuffle) {
                    player.cyclePlaybackMode()
                }
                control("backward.fill", size: 19, help: String(localized: "Previous")) { step(-1) }
                    .disabled(!player.canSkipBackward)
                control(player.isPlaying ? "pause.fill" : "play.fill", size: 28, help: player.isPlaying ? String(localized: "Pause") : String(localized: "Play")) {
                    player.togglePlayPause()
                }
                .contentTransition(.symbolEffect(.replace))
                control("forward.fill", size: 19, help: String(localized: "Next")) { step(1) }
                    .disabled(!player.canSkipForward)
                control(
                    player.playbackMode == .repeatOne ? "repeat.1" : "repeat",
                    size: 14,
                    help: String(localized: "Repeat"),
                    isOn: player.playbackMode == .repeatAll || player.playbackMode == .repeatOne
                ) { player.cyclePlaybackMode() }
            }
        }
    }

    private func control(
        _ symbol: String,
        size: CGFloat,
        help: String,
        isOn: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .frame(minWidth: 32, minHeight: 32)
                .opacity(isOn ? 1 : 0.55)
                .contentShape(.rect)
        }
        .buttonStyle(PressScaleButtonStyle())
        .help(help)
        .accessibilityLabel(help)
    }

    // MARK: - Actions

    /// A click on a record: the one in the middle plays or pauses, any other one is played.
    private func tap(_ i: Int) {
        if i == index {
            player.togglePlayPause()
        } else {
            withAnimation(roll) { player.playQueueEntry(at: i) }
        }
    }

    private func step(_ delta: Int) {
        withAnimation(roll) {
            if delta > 0 { player.skipToNext() } else { player.skipToPrevious() }
        }
    }

    private func close() {
        withAnimation(.easeOut(duration: 0.25)) { player.showsDiscPlayer = false }
    }
}
#endif
