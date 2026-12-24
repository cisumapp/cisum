//
//  NowPlayingQueueView.swift
//  Player
//
//  The queue, laid out after Apple Music's Playing Next: History above, what the user queued,
//  then what Autoplay added — with shuffle, repeat and autoplay as pill toggles.
//

#if os(iOS) || os(macOS)
import Aesthetics
import Kingfisher
import Models
import SwiftUI

extension EnvironmentValues {
    /// The Animated Artwork theme's compact list and lyric styling (after its Figma design); the
    /// Vinyl theme keeps Apple Music's larger one.
    @Entry var artworkTheme = false
}

struct NowPlayingQueueView: View {
    @Environment(PlayerViewModel.self) private var player
    @Environment(\.artworkTheme) private var artwork

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if !player.queueHistory.isEmpty {
                    Section {
                        QueueSectionHeader(title: String(localized: "History")).queueHeaderRow()
                        ForEach(player.queueHistory) { row in
                            QueueRowView(row: row, isPlayed: true)
                                .contentShape(.rect)
                                .onTapGesture { player.playQueueEntry(at: row.index) }
                        }
                        .onDelete { remove($0, from: player.queueHistory) }
                    }
                }

                Section {
                    playingNextHeader
                        .id(Self.playingNextID)
                        .queueHeaderRow()
                    ForEach(player.queuePlayingNext) { row in
                        QueueRowView(row: row)
                            .contentShape(.rect)
                            .onTapGesture { player.playQueueEntry(at: row.index) }
                    }
                    .onMove { move($0, $1, within: player.queuePlayingNext) }
                    .onDelete { remove($0, from: player.queuePlayingNext) }
                }

                if player.isAutoplayEnabled, !player.queueAutoplay.isEmpty {
                    Section {
                        QueueSectionHeader(title: String(localized: "Autoplay"), subtitle: String(localized: "Mixed from this station and your music"))
                            .queueHeaderRow()
                        ForEach(player.queueAutoplay) { row in
                            QueueRowView(row: row)
                                .contentShape(.rect)
                                .onTapGesture { player.playQueueEntry(at: row.index) }
                        }
                        .onMove { move($0, $1, within: player.queueAutoplay) }
                        .onDelete { remove($0, from: player.queueAutoplay) }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            // Room under the last row to scroll clear of the fade where the list meets the buttons.
            .contentMargins(.bottom, 32, for: .scrollContent)
            // History sits above, as in Apple Music: open on what is coming, scroll up for the past.
            .onAppear { proxy.scrollTo(Self.playingNextID, anchor: .top) }
        }
    }

    private static let playingNextID = "playing-next"

    private var playingNextHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(artwork ? "Playing Next:" : "Playing Next")
                    .font(artwork ? .system(size: 14, weight: .semibold) : .headline)
                    .foregroundStyle(artwork ? .white.opacity(0.5) : .white)
                if player.queuePlayingNext.isEmpty, player.isAutoplayEnabled {
                    Text("Autoplay continues below")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            Spacer(minLength: 0)
            QueueToggle(symbol: "shuffle", isOn: player.playbackMode == .shuffle, label: String(localized: "Shuffle")) {
                player.toggleShuffle()
            }
            QueueToggle(
                symbol: player.playbackMode == .repeatOne ? "repeat.1" : "repeat",
                isOn: player.playbackMode == .repeatAll || player.playbackMode == .repeatOne,
                label: String(localized: "Repeat")
            ) {
                player.cycleRepeat()
            }
            QueueToggle(symbol: "infinity", isOn: player.isAutoplayEnabled, label: String(localized: "Autoplay")) {
                player.setAutoplay(!player.isAutoplayEnabled)
            }
        }
        .padding(.vertical, 6)
    }

    // MARK: - Editing

    /// `List.onMove` reports offsets within the section; the queue wants whole-queue indices.
    private func move(_ source: IndexSet, _ destination: Int, within rows: [PlayerViewModel.QueueRow]) {
        guard let from = source.first.map({ rows[$0].index }), let last = rows.last else { return }
        let to = destination < rows.count ? rows[destination].index : last.index + 1
        player.moveQueueEntry(from: from, to: to)
    }

    private func remove(_ offsets: IndexSet, from rows: [PlayerViewModel.QueueRow]) {
        // Highest first, so each removal leaves the remaining indices valid.
        for index in offsets.map({ rows[$0].index }).sorted(by: >) {
            player.removeQueueEntry(at: index)
        }
    }
}

// MARK: - Pieces

private extension View {
    /// A section's heading as a row of its own, on the rows' inset. A list header takes the system's
    /// inset, which differs between iOS 18 and 26 and sat off the artwork either way.
    func queueHeaderRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 12, leading: 4, bottom: 4, trailing: 4))
    }
}

private struct QueueRowView: View {
    let row: PlayerViewModel.QueueRow
    var isPlayed = false
    @Environment(\.artworkTheme) private var artwork

    var body: some View {
        HStack(spacing: artwork ? 10 : 12) {
            KFImage(row.artworkURL)
                .placeholder { RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.12)) }
                .resizable()
                .scaledToFill()
                .frame(width: artwork ? 48 : 44, height: artwork ? 48 : 44)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: artwork ? 3 : 2) {
                Text(row.title)
                    .font(artwork ? .system(size: 16, weight: .medium) : .subheadline.weight(.medium))
                    .foregroundStyle(artwork ? .white.opacity(0.8) : .white)
                    .lineLimit(1)
                Text(row.subtitle)
                    .font(artwork ? .system(size: 14, weight: .medium) : .caption)
                    .foregroundStyle(.white.opacity(artwork ? 0.5 : 0.6))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)

            if let chip = row.analysisChip {
                Text(chip)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.white.opacity(0.12), in: Capsule())
                    .accessibilityLabel("Tempo and key \(chip)")
            }

            if !isPlayed {
                Image(systemName: "line.3.horizontal")
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.45))
                    .accessibilityHidden(true)
            }
        }
        .opacity(isPlayed ? 0.5 : 1)
        .contentShape(Rectangle())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: artwork ? 8 : 6, leading: 4, bottom: artwork ? 8 : 6, trailing: 4))
        .accessibilityElement(children: .combine)
        .accessibilityHint(isPlayed ? String(localized: "Plays again") : String(localized: "Plays this track"))
    }
}

private struct QueueSectionHeader: View {
    let title: String
    var subtitle: String?
    @Environment(\.artworkTheme) private var artwork

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(artwork ? "\(title):" : title)
                .font(artwork ? .system(size: 14, weight: .semibold) : .headline)
                .foregroundStyle(artwork ? .white.opacity(0.5) : .white)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
    }
}

/// A pill toggle, filled when on — the shuffle / repeat / autoplay buttons in Apple Music's queue.
private struct QueueToggle: View {
    let symbol: String
    let isOn: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 44, height: 30)
                .foregroundStyle(isOn ? Color.black : Color.white)
                .background {
                    if isOn {
                        Capsule().fill(Color.white)
                    } else {
                        #if os(macOS)
                        // The Mac window is a fixed dark surface where glass resolves to a light grey.
                        Capsule().fill(Color.white.opacity(0.12))
                        #else
                        CisumGlassSurface(in: Capsule(style: .continuous))
                        #endif
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.cisumPlain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isOn)
    }
}
#endif
