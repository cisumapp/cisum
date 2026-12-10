//
//  NowPlayingPanel+macOS.swift
//  Player
//
//  The Mac's lyrics and queue. On iOS they are stages of the full-screen player; the Mac has no
//  full-screen player (the transport is the floating bar), so they live in a panel that floats
//  over the trailing edge of the content, opened from the bar's lyrics and queue buttons.
//

#if os(macOS)
import Aesthetics
import SwiftUI

public struct NowPlayingPanel: View {
    @Environment(PlayerViewModel.self) private var player

    public init() {}

    public var body: some View {
        if player.nowPlayingMode != .artwork {
            panel
                .transition(.move(edge: .trailing).combined(with: .opacity))
        }
    }

    private static let width: CGFloat = 360
    private static let cornerRadius: CGFloat = 22

    private var panel: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch player.nowPlayingMode {
                case .lyrics:
                    LyricsView()
                case .queue:
                    NowPlayingQueueView()
                        .environment(\.artworkTheme, true)
                case .artwork:
                    EmptyView()
                }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: Self.width)
        .foregroundStyle(.white)
        .background { surface }
        .clipShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
    }

    private var header: some View {
        HStack(spacing: 10) {
            modeButton("Lyrics", symbol: "quote.bubble", mode: .lyrics)
            modeButton("Queue", symbol: "list.bullet", mode: .queue)
            Spacer(minLength: 0)
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 1)) {
                    player.nowPlayingMode = .artwork
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.1), in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .help("Close")
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private func modeButton(_ title: String, symbol: String, mode: NowPlayingMode) -> some View {
        let isOn = player.nowPlayingMode == mode
        return Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 1)) {
                player.nowPlayingMode = mode
            }
        } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(height: 28)
                .foregroundStyle(isOn ? Color.black : Color.white.opacity(0.8))
                .background(isOn ? Color.white : Color.white.opacity(0.1), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// Same dark material and hairline as the transport bar and the sidebar, so all the floating
    /// surfaces sit at one key.
    private var surface: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        return shape.fill(.ultraThinMaterial)
            .environment(\.colorScheme, .dark)
            .overlay { shape.fill(Color.black.opacity(0.35)) }
            .overlay { shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 1) }
    }
}
#endif
