//
//  LyricCard.swift
//  Player
//
//  Lyric lines as a picture to share: the cover with its record sliding out, the lines, and cisum's
//  name, on a colour from the artwork. Drawn by SwiftUI and turned into a PNG by `ImageRenderer`.
//

#if os(iOS) || os(macOS)
import Foundation

struct LyricCardContent: Identifiable {
    let id = UUID()
    let lines: [String]
    let title: String
    let artist: String
    let artworkURL: URL?
    /// The song on cisum.studio, for whoever sees the card.
    let link: URL?
}
#endif

#if os(iOS)
import Aesthetics
import Kingfisher
import SwiftUI
import Utilities

struct LyricCard: View {
    let content: LyricCardContent
    let artwork: UIImage?
    let color: Color

    private static let cover: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                coverAndRecord
                VStack(alignment: .leading, spacing: 2) {
                    Text(content.title).font(.system(size: 17, weight: .bold)).legibleForeground()
                    Text(content.artist).font(.system(size: 14, weight: .medium)).legibleForeground(.secondary)
                }
                .lineLimit(2)
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(content.lines.indices, id: \.self) { Text(content.lines[$0]) }
            }
            .font(.system(size: lyricSize, weight: .heavy, design: .rounded))
            .legibleForeground()
            .fixedSize(horizontal: false, vertical: true)

            Text("cisum")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .legibleForeground(.secondary)
        }
        .padding(24)
        .frame(width: 312, alignment: .leading)
        .background(color, in: .rect(cornerRadius: 28, style: .continuous))
        .legibilityBackground(color)
    }

    /// Smaller as the lines get longer, so six long lines still fit a story.
    private var lyricSize: CGFloat {
        switch content.lines.map(\.count).reduce(0, +) {
        case ..<70: 28
        case ..<140: 24
        case ..<210: 20
        default: 17
        }
    }

    private var coverAndRecord: some View {
        ZStack(alignment: .leading) {
            ZStack {
                Circle().fill(.cardInk)
                Image.vinylCenter.resizable()
                Image.vinylGrooves.resizable()
                Image.vinylOverlay.resizable()
            }
            .frame(width: Self.cover - 4, height: Self.cover - 4)
            .offset(x: 24)
            Group {
                if let artwork { Image(uiImage: artwork).resizable().scaledToFill() } else { Color.cardInk }
            }
            .frame(width: Self.cover, height: Self.cover)
            .clipShape(.rect(cornerRadius: 8, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 4, x: 2)
        }
        .frame(width: Self.cover + 22, alignment: .leading)
    }
}

/// The card on a 9:16 page of its own artwork, blurred, for stories.
private struct LyricStory: View {
    let card: LyricCard

    var body: some View {
        card
            .frame(width: 360, height: 640)
            .background {
                ZStack {
                    card.color
                    if let artwork = card.artwork {
                        Image(uiImage: artwork).resizable().scaledToFill()
                            .frame(width: 360, height: 640)
                            .blur(radius: 40, opaque: true)
                    }
                    Color.black.opacity(0.35)
                }
            }
            .clipped()
    }
}

struct LyricCardSheet: View {
    let content: LyricCardContent

    private enum Format: CaseIterable {
        case story, card
        var label: String { self == .story ? String(localized: "Story") : String(localized: "Card") }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var format = Format.story
    @State private var artwork: UIImage?
    @State private var colors: [Color] = [.cardInk, .cardPaper]
    @State private var color = Color.cardInk
    @State private var file: URL?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Picker("Format", selection: $format) {
                    ForEach(Format.allCases, id: \.self) { Text($0.label) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)

                picture
                    .clipShape(.rect(cornerRadius: format == .story ? 24 : 0, style: .continuous))
                    .scaleEffect(format == .story ? 0.64 : 1)
                    .frame(width: 312, height: 412)
                    .animation(.easeOut(duration: 0.2), value: color)

                HStack(spacing: 14) {
                    ForEach(colors.indices, id: \.self) { index in
                        Button { color = colors[index] } label: {
                            Circle()
                                .fill(colors[index])
                                .overlay { Circle().strokeBorder(.separatorLine, lineWidth: 1) }
                                .frame(width: 34, height: 34)
                                .padding(4)
                                .overlay { Circle().strokeBorder(.textPrimary, lineWidth: 2).opacity(color == colors[index] ? 1 : 0) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Colour \(index + 1)")
                        .accessibilityAddTraits(color == colors[index] ? .isSelected : [])
                    }
                }

                if let file, InstagramStory.isAvailable {
                    VStack(spacing: 8) {
                        Button {
                            guard let picture = try? Data(contentsOf: file) else { return }
                            InstagramStory.share(picture, fillsStory: format == .story, color: color, link: content.link)
                        } label: {
                            Text("Instagram Story").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.cisumProminent)
                        if content.link != nil {
                            Text("The song's link is copied too: paste it in a Link sticker so people can open it in cisum.")
                                .font(.footnote)
                                .foregroundStyle(.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                }
                if let file {
                    ShareLink(item: file, preview: SharePreview("\(content.title) • \(content.artist)", image: Image(uiImage: artwork ?? UIImage()))) {
                        Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(InstagramStory.isAvailable ? CisumButtonStyle.cisumSecondary : .cisumProminent)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(.surfaceBackground)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task { await loadArtwork() }
        .task(id: [AnyHashable(format), AnyHashable(color), AnyHashable(artwork)]) { file = render() }
    }

    @ViewBuilder
    private var picture: some View {
        let card = LyricCard(content: content, artwork: artwork, color: color)
        switch format {
        case .story: LyricStory(card: card)
        case .card: card
        }
    }

    private func loadArtwork() async {
        guard let url = content.artworkURL,
              let image = try? await KingfisherManager.shared.retrieveImage(with: ArtworkURL.best(from: url) ?? url).image else { return }
        artwork = image
        guard let data = image.jpegData(compressionQuality: 0.8),
              let palette = await ImageColorExtractor.shared.extractPalette(from: data, cacheKey: url.absoluteString) else { return }
        colors = [palette.background, palette.dominant].reduce(into: []) { if !$0.contains($1) { $0.append($1) } } + [.cardInk, .cardPaper]
        color = colors[0]
    }

    /// 1080 px wide for a story, as Instagram wants it.
    private func render() -> URL? {
        let renderer = ImageRenderer(content: picture)
        renderer.scale = 3
        let url = FileManager.default.temporaryDirectory.appending(path: "cisum lyrics.png")
        guard let data = renderer.uiImage?.pngData(), (try? data.write(to: url)) != nil else { return nil }
        return url
    }
}
#endif
