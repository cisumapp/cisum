//
//  BlendStoriesView.swift
//  Playlists
//
//  The cards Spotify makes for a Blend (shared taste, top artists...), paged like its stories.
//

import Kingfisher
import Models
import SwiftUI

struct BlendStoriesView: View {
    let stories: [BlendStory]
    @State private var index = 0
    @Environment(\.dismiss) private var dismiss

    private var story: BlendStory { stories[min(index, stories.count - 1)] }

    var body: some View {
        ZStack {
            background.ignoresSafeArea()

            VStack(spacing: 20) {
                progress

                Spacer(minLength: 0)

                if let url = story.imageURL {
                    KFImage(url)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 320)
                        .clipShape(.rect(cornerRadius: 12))
                }

                VStack(spacing: 10) {
                    if let title = story.title { Text(title).font(.title.weight(.bold)) }
                    if let subtitle = story.subtitle { Text(subtitle).font(.title3.weight(.semibold)) }
                    if let body = story.body { Text(body).font(.body).opacity(0.85) }
                }
                .multilineTextAlignment(.center)

                Spacer(minLength: 0)

                HStack {
                    Button { index = max(0, index - 1) } label: { Image(systemName: "chevron.left") }
                        .disabled(index == 0)
                    Spacer()
                    Button("Close") { dismiss() }
                    Spacer()
                    Button { index = min(stories.count - 1, index + 1) } label: { Image(systemName: "chevron.right") }
                        .disabled(index == stories.count - 1)
                }
                .buttonStyle(.plain)
                .font(.title3.weight(.semibold))
            }
            .padding(24)
            .foregroundStyle(.white)
        }
        .frame(minWidth: 380, minHeight: 560)
        .animation(.easeOut(duration: 0.2), value: index)
    }

    private var progress: some View {
        HStack(spacing: 4) {
            ForEach(stories.indices, id: \.self) { i in
                Capsule().fill(.white.opacity(i <= index ? 0.95 : 0.3)).frame(height: 3)
            }
        }
    }

    private var background: Color {
        story.backgroundColor.flatMap(Self.color(hex:)) ?? Color.black
    }

    /// `#RRGGBB` as Spotify sends it; nil when it is not that shape.
    private static func color(hex: String) -> Color? {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard clean.count == 6, let v = UInt64(clean, radix: 16) else { return nil }
        return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
