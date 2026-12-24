import SwiftUI

/// Flashbacks as a row of record sleeves you swipe through.
struct FlashbackPager: View {
    let flashbacks: [Flashback]

    var body: some View {
        if !flashbacks.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Flashbacks").font(.headline).foregroundStyle(RechordsPalette.gold)
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 12) {
                        ForEach(flashbacks) { FlashbackCard(flashback: $0).containerRelativeFrame(.horizontal) }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
            }
        }
    }
}

private struct FlashbackCard: View {
    let flashback: Flashback

    private var line: String {
        // ponytail: three fixed lines by dominance; vary more once there is a feel for real data.
        switch flashback.share {
        case 0.6...: String(localized: "You couldn't stop playing")
        case 0.4...: String(localized: "You were obsessed with")
        default: String(localized: "On repeat back then")
        }
    }

    private var range: String {
        let f = Date.FormatStyle().month(.abbreviated).day()
        return "\(flashback.startDay.formatted(f)) – \(flashback.endDay.formatted(f.year()))"
    }

    var body: some View {
        VStack(spacing: 8) {
            Text(flashback.ago().uppercased()).font(.caption2.weight(.semibold)).tracking(1.5).foregroundStyle(RechordsPalette.textSecondary)
            Record(artworkURL: flashback.artworkURL).frame(width: 120, height: 120)
            Text(line).font(.caption).foregroundStyle(RechordsPalette.textSecondary)
            Text(flashback.artist).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(range).font(.caption2).foregroundStyle(RechordsPalette.textSecondary)
            Text("\(flashback.plays) PLAYS").font(.caption.weight(.bold)).foregroundStyle(RechordsPalette.gold)
            if !flashback.topTracks.isEmpty {
                Text(flashback.topTracks.joined(separator: " · ")).font(.caption2).foregroundStyle(RechordsPalette.textSecondary).lineLimit(1)
            }
        }
        .foregroundStyle(RechordsPalette.text)
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(RechordsPalette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Artwork as the label of a record: grooves around it, a spindle hole in the middle.
private struct Record: View {
    let artworkURL: URL?

    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.85))
            Circle().strokeBorder(Color.white.opacity(0.08), lineWidth: 6).padding(10)
            AsyncImage(url: artworkURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                RechordsPalette.gold.opacity(0.4)
            }
            .clipShape(Circle())
            .padding(34)
            Circle().fill(Color.black).frame(width: 10, height: 10)
        }
    }
}
