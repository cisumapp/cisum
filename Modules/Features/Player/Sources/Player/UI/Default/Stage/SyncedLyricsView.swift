//
//  SyncedLyricsView.swift
//  Player
//
//  Split out of NowPlayingComponents.swift, which held 12 unrelated views in 500 lines.
//  View bodies are byte-identical to before the split.
//

#if os(iOS) || os(macOS)
import Aesthetics
import Models
import SwiftUI

struct SyncedLyricsView: View {
    static let edgePadding: CGFloat = 180
    static let lineSpacing: CGFloat = 28

    @Environment(PlayerViewModel.self) private var playerViewModel
    /// The listener scrolled away to read: every line stays sharp and the list stays where they put
    /// it, until they tap a line or ask to follow the song again.
    @State private var isReading = false

    var body: some View {
        ScrollViewReader { proxy in
            lines(proxy)
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.15),
                        .init(color: .black, location: 0.85),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .overlay(alignment: .bottomTrailing) {
                if isReading {
                    Button { follow(proxy) } label: {
                        GlassPill(height: 40, padding: 18, font: .subheadline.weight(.semibold), foreground: .white, clear: true) {
                            Text("Follow along")
                        }
                    }
                    .buttonStyle(MediaPressStyle())
                    .padding(.bottom, 56)
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: isReading)
        }
        .onChange(of: playerViewModel.syncedLyricsLines.first?.id) {
            isReading = false
        }
    }

    private func lines(_ proxy: ScrollViewProxy) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: Self.lineSpacing) {
                ForEach(playerViewModel.syncedLyricsLines.indices, id: \.self) { index in
                    let line = playerViewModel.syncedLyricsLines[index]
                    LyricLineView(
                        line: line,
                        gapToNext: playerViewModel.syncedLyricsLines.indices.contains(index + 1)
                            ? playerViewModel.syncedLyricsLines[index + 1].timestamp - line.timestamp : 0,
                        isActive: isLineActive(line),
                        // Capped where the styling stops changing, so a line change re-renders
                        // the few lines around it rather than every line of the song.
                        distance: min(distanceToActiveLine(index), 3),
                        isReading: isReading
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { seek(to: line, proxy) }
                    .accessibilityAction { seek(to: line, proxy) }
                    .id(line.id)
                }
            }
            .padding(.vertical, Self.edgePadding)
        }
        .modifier(OnUserScroll { isReading = true })
        .onChange(of: playerViewModel.currentSyncedLyricIndex) {
            if !isReading { scrollToCurrentLine(proxy) }
        }
    }

    private func seek(to line: TimedLyricLine, _ proxy: ScrollViewProxy) {
        playerViewModel.seek(to: line.timestamp)
        follow(proxy)
    }

    private func follow(_ proxy: ScrollViewProxy) {
        isReading = false
        scrollToCurrentLine(proxy)
    }

    private func scrollToCurrentLine(_ proxy: ScrollViewProxy) {
        guard let index = playerViewModel.currentSyncedLyricIndex, playerViewModel.syncedLyricsLines.indices.contains(index) else { return }
        withAnimation(.spring(response: 0.6, dampingFraction: 0.8, blendDuration: 0)) {
            proxy.scrollTo(playerViewModel.syncedLyricsLines[index].id, anchor: .center)
        }
    }

    private func isLineActive(_ line: TimedLyricLine) -> Bool {
        guard let index = playerViewModel.currentSyncedLyricIndex else { return false }
        return playerViewModel.syncedLyricsLines[index].id == line.id
    }

    private func distanceToActiveLine(_ index: Int) -> Int {
        guard let currentIndex = playerViewModel.currentSyncedLyricIndex else { return index }
        return abs(index - currentIndex)
    }
}

/// Runs when a finger (or trackpad) scrolls, not when the list scrolls itself.
private struct OnUserScroll: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            content.onScrollPhaseChange { _, phase in
                if phase == .interacting { action() }
            }
        } else {
            content.simultaneousGesture(DragGesture(minimumDistance: 10).onChanged { _ in action() })
        }
    }
}

struct LyricLineView: View {
    let line: TimedLyricLine
    /// Seconds to the next line, 0 for the last; bounds the sweep of a line with no word timing.
    var gapToNext: TimeInterval = 0
    let isActive: Bool
    let distance: Int
    /// Sharp, still and full size, for reading along by hand.
    var isReading = false
    @Environment(PlayerViewModel.self) private var playerViewModel
    @Environment(\.artworkTheme) private var artwork

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            sung(line.syllables ?? Self.estimatedSyllables(line.text, start: line.timestamp, gap: gapToNext), fallback: line.text, dimmed: 1, swells: line.syllables != nil)
                .font(mainFont)
            // Backing vocals sit under the line, smaller and quieter, as in Apple Music.
            if let background = line.backgroundSyllables, !background.isEmpty {
                sung(background, fallback: Self.joined(background), dimmed: 0.7)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
            }
            ForEach([line.romanization, line.translation].compactMap(\.self), id: \.self) { extra in
                Text(extra)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary.opacity(0.6 * (isActive ? 1.0 : opacityForDistance)))
            }
        }
        .blur(radius: blurForDistance)
        .scaleEffect(scaleForDistance, anchor: .leading)
        .shadow(color: isActive ? .primary.opacity(0.15) : .clear, radius: 10, x: 0, y: 0)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .animation(.easeOut(duration: 0.2), value: isReading)
        .animation(.spring(response: 0.6, dampingFraction: 0.75), value: isActive)
        .animation(.spring(response: 0.6, dampingFraction: 0.75), value: distance)
    }

    /// The Mac panel is a ~360 pt column beside the content, so lines run smaller than the full-screen iOS player.
    private var mainFont: Font {
        #if os(macOS)
        .system(size: 26, weight: .bold, design: .rounded)
        #else
        artwork ? .system(size: 32, weight: .bold) : .system(size: 34, weight: .heavy, design: .rounded)
        #endif
    }

    /// Syllables filling as they are sung on the active line; plain text everywhere else.
    /// On iOS 18 the same view draws both states, so a line change does not swap views.
    @ViewBuilder
    private func sung(_ syllables: [LyricSyllable]?, fallback: String, dimmed: Double, swells: Bool = true) -> some View {
        // Only the active line runs a per-frame clock, so the sweep never redraws the whole ForEach.
        if #available(iOS 18.0, macOS 15.0, *), let syllables, !syllables.isEmpty {
            TimelineView(.animation(paused: !isActive || !playerViewModel.isPlaying)) { _ in
                KaraokeText(syllables: syllables, time: isActive ? playerViewModel.playbackTime : nil, swells: swells)
                    .opacity(dimmed * (isActive ? 1.0 : opacityForDistance))
            }
        } else if isActive, let syllables, !syllables.isEmpty {
            TimelineView(.animation(paused: !playerViewModel.isPlaying)) { _ in
                syllablesText(syllables, currentTime: playerViewModel.playbackTime)
                    .opacity(dimmed)
            }
        } else {
            Text(fallback)
                .foregroundStyle(.primary.opacity(dimmed * (isActive ? 1.0 : opacityForDistance)))
        }
    }

    private static func joined(_ syllables: [LyricSyllable]) -> String {
        syllables.map { $0.isPartOfWord ? $0.text : $0.text + " " }.joined().trimmingCharacters(in: .whitespaces)
    }

    private func syllablesText(_ syllables: [LyricSyllable], currentTime: TimeInterval) -> Text {
        var combinedText = Text("")
        for (index, syllable) in syllables.enumerated() {
            // Each syllable fills over the time it is sung, rather than snapping on at its start.
            let length = max(syllable.endTime - syllable.timestamp, 0.05)
            let sung = min(max((currentTime - syllable.timestamp) / length, 0), 1)
            let color = Color.primary.opacity(0.3 + 0.7 * sung)

            var sylText = Text(syllable.text).foregroundStyle(color)
            if !syllable.isPartOfWord, index < syllables.count - 1 {
                sylText = sylText + Text(" ")
            }
            combinedText = combinedText + sylText
        }
        return combinedText
    }

    /// Word timing for a line that only has a start time, after vitrine's karaoke estimate: a line takes
    /// about 350 ms plus 75 ms a letter, at least 60 % of the gap to the next line (but never more than
    /// 1.8x the estimate, so a long instrumental after it does not stretch the last word), and never
    /// longer than the gap. Each word gets its share by letters, plus 2 for the breath between words.
    static func estimatedSyllables(_ text: String, start: TimeInterval, gap: TimeInterval) -> [LyricSyllable]? {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return nil }
        let letters = words.map { $0.filter { $0.isLetter || $0.isNumber }.count }
        let weight = Double(letters.reduce(0, +) + 2 * words.count)
        let estimate = 0.35 + 0.075 * Double(letters.reduce(0, +))
        var sung = estimate
        if gap > 0 { sung = min(max(gap * 0.6, estimate), estimate * 1.8, gap) }
        var at = start
        return words.enumerated().map { index, word in
            let end = at + sung * Double(letters[index] + 2) / weight
            defer { at = end }
            return LyricSyllable(text: word, timestamp: at, endTime: end, isPartOfWord: false)
        }
    }

    private var opacityForDistance: Double {
        if isReading { return 0.75 }
        if artwork { return 0.3 }
        return switch distance {
        case 0: 1.0
        case 1: 0.5
        case 2: 0.25
        default: 0.15
        }
    }

    private var blurForDistance: CGFloat {
        if isReading { return 0 }
        // Figma: the lines around the active one are soft, not just dim.
        if artwork { return min(CGFloat(distance) * 2.5, 7.5) }
        return switch distance {
        case 0: 0
        case 1: 1.5
        case 2: 3.0
        default: 4.5
        }
    }

    private var scaleForDistance: CGFloat {
        if isReading { return 1 }
        return switch distance {
        case 0: 1.0
        case 1: 0.95
        case 2: 0.9
        default: 0.85
        }
    }
}
#endif
