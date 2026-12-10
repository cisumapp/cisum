//
//  LyricsView.swift
//  Player
//
//  Split out of NowPlayingComponents.swift, which held 12 unrelated views in 500 lines.
//  View bodies are byte-identical to before the split.
//

#if os(iOS) || os(macOS)
import Aesthetics
import SwiftUI

struct LyricsView: View {
    @Environment(PlayerViewModel.self) private var playerViewModel

    var body: some View {
        ZStack {
            switch playerViewModel.lyricsState {
            case .idle:
                Color.clear
            case .loading:
                LyricsSkeleton()
            case .synced:
                SyncedLyricsView()
            case .plain:
                PlainLyricsView()
            case let .unavailable(message):
                VStack(spacing: 16) {
                    Image(systemName: "quote.bubble.rtl.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.primary.opacity(0.15))

                    Text(message)
                        .font(.system(.body, design: .rounded))
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(30)
            }
        }
    }
}

/// Stands in for the lyrics while they load: the same left-aligned, widely spaced lines, shimmering,
/// fading out towards the edges like the real lyrics do.
/// A fraction of the available width. `containerRelativeFrame` resolves against the window on
/// macOS, where the lyrics sit in a narrow panel, so the Mac measures its own container.
private struct SkeletonLineWidth: ViewModifier {
    let fraction: CGFloat

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .mask(alignment: .leading) {
                GeometryReader { proxy in
                    Rectangle().frame(width: proxy.size.width * fraction)
                }
            }
        #else
        content.containerRelativeFrame(.horizontal) { width, _ in width * fraction }
        #endif
    }
}

private struct LyricsSkeleton: View {
    private static let widths: [CGFloat] = [0.92, 0.7, 0.84, 0.5, 0.88, 0.64, 0.78, 0.56]

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            ForEach(Self.widths.indices, id: \.self) { index in
                SkeletonBox(cornerRadius: 10)
                    .modifier(SkeletonLineWidth(fraction: Self.widths[index]))
                    .frame(height: 30)
                    .opacity(index == 0 ? 1 : 1 - Double(index) * 0.08)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .shimmering()
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.12),
                    .init(color: .black, location: 0.7),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Loading lyrics")
    }
}
#endif
