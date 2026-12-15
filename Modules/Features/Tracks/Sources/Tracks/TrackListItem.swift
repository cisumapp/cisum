import Aesthetics
import Models
import SwiftUI

#if os(macOS)
import AppKit
#endif

public struct TrackListItem: View {
    let trackName: String
    let artistName: String
    let duration: String
    let artworkURL: URL?
    let isExplicit: Bool
    /// Leaves a 44 pt slot where the "…" sits, for a `TrackRowMenu` laid over it. Without it the "…"
    /// is a glyph in the row's play button, so it plays the song instead of opening a menu.
    let reservesMenuSpace: Bool

    #if os(macOS)
    /// Artwork never grows past this on macOS.
    static let maxArtworkSide: CGFloat = 56
    /// Row height ceiling for macOS.
    static let maxRowHeight: CGFloat = 72
    /// Widest the row may get before its content centres instead of stretching.
    static let maxRowWidth: CGFloat = 900
    #endif

    public init(
        trackName: String,
        artistName: String,
        duration: String = "",
        artworkURL: URL? = nil,
        isExplicit: Bool = false,
        reservesMenuSpace: Bool = false
    ) {
        self.trackName = trackName
        self.artistName = artistName
        self.duration = duration
        self.artworkURL = artworkURL
        self.isExplicit = isExplicit
        self.reservesMenuSpace = reservesMenuSpace
    }

    public var body: some View {
        #if os(iOS)
        let screenWidth = UIScreen.main.bounds.width
        #elseif os(macOS)
        let screenWidth = NSScreen.main?.frame.width ?? 0
        #endif
        let scale = ResponsiveLayout.scaleFactor(forScreenWidth: screenWidth)

        VStack(alignment: .leading) {
            HStack {
                if let artworkURL {
                    ArtworkImage(url: artworkURL, size: artworkSide(scale))
                        .frame(width: artworkSide(scale), height: artworkSide(scale))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.cisumChromeStrong)
                        .frame(width: artworkSide(scale), height: artworkSide(scale))
                }

                VStack(alignment: .leading) {
                    Text(trackName)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                        .legibleForeground(.primary)

                    HStack(spacing: 4) {
                        if isExplicit {
                            Image(systemName: "e.square.fill")
                                .legibleForeground(.secondary)
                                .font(.system(size: 10 * scale))
                        }

                        Text(artistName)
                            .legibleForeground(.secondary)
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                    }
                }

                Spacer()

                HStack(spacing: 10 * scale) {
                    if !duration.isEmpty {
                        Text(duration)
                            .legibleForeground(.secondary)
                            .font(.caption)
                            .fontWeight(.semibold)
                    }

                    if reservesMenuSpace {
                        Color.clear.frame(width: 44, height: 44)
                    } else {
                        Image(systemName: "ellipsis")
                            .font(.title2)
                            .legibleForeground(.secondary)
                    }
                }
                .padding(.trailing, 10 * scale)
            }
        }
        .frame(height: rowHeight(scale))
        .padding(8 * scale)
        #if os(macOS)
        // Ceiling: the row must not grow with the window. `frame(maxWidth:)` centres the
        // content once the window is wider than this.
        .frame(maxWidth: Self.maxRowWidth)
        #endif
        .contentShape(Rectangle())
    }

    private func artworkSide(_ scale: CGFloat) -> CGFloat {
        #if os(macOS)
        min(60 * scale, Self.maxArtworkSide)
        #else
        60 * scale
        #endif
    }

    private func rowHeight(_ scale: CGFloat) -> CGFloat {
        #if os(macOS)
        min(70 * scale, Self.maxRowHeight)
        #else
        70 * scale
        #endif
    }
}

/// The "…" of a track row, as a real menu with a 44 pt target. Lay it over a `TrackListItem` made
/// with `reservesMenuSpace`, trailing, so the row's own button does not take the tap; or use
/// `.trackRowMenu(ref:)`, which does that and gives the row the same items on a long press.
/// With a `ref` it leads with Play Next and Add to Queue.
public struct TrackRowMenu<Items: View>: View {
    let ref: PlayableRef?
    @ViewBuilder let items: Items

    public init(ref: PlayableRef? = nil, @ViewBuilder items: () -> Items) {
        self.ref = ref
        self.items = items()
    }

    public var body: some View {
        Menu {
            TrackRowMenuItems(ref: ref) { items }
        } label: {
            Image(systemName: "ellipsis")
                .font(.title2)
                .legibleForeground(.secondary)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel("More")
    }
}

/// Play Next and Add to Queue for `ref`, then the row's own items.
struct TrackRowMenuItems<Items: View>: View {
    let ref: PlayableRef?
    @ViewBuilder let items: Items

    @Environment(\.playbackCommands) private var playbackCommands

    var body: some View {
        if let ref, let playbackCommands {
            Section {
                Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { playbackCommands.playNext(ref) }
                Button("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward") { playbackCommands.addToQueue(ref) }
            }
        }
        items
    }
}

public extension View {
    /// Lays a `TrackRowMenu` over the trailing edge of a row whose `TrackListItem` was made with
    /// `reservesMenuSpace`, and gives the row the same items as its long-press menu.
    func trackRowMenu<Items: View>(ref: PlayableRef?, @ViewBuilder items: () -> Items) -> some View {
        let items = items()
        return ZStack(alignment: .trailing) {
            contextMenu { TrackRowMenuItems(ref: ref) { items } }
            // The row's padding (8) plus the "…" slot's own (10).
            TrackRowMenu(ref: ref) { items }
                .padding(.trailing, 18)
        }
    }

    func trackRowMenu(ref: PlayableRef?) -> some View {
        trackRowMenu(ref: ref) { EmptyView() }
    }
}

#Preview {
    TrackListItem(trackName: "Track Name", artistName: "Artist Name", duration: "4:20")
        .preferredColorScheme(.dark)
}
