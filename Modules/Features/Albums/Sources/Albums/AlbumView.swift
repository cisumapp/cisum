#if os(iOS) || os(macOS)
import Aesthetics
import Kingfisher
import Models
import Player
import SwiftData
import SwiftUI
import YouTubeSDK

public struct AlbumView: View {
    let album: Album
    @State private var viewModel = AlbumViewModel()
    @Environment(\.playbackCommands) private var playbackCommands
    @Environment(\.preferredSourceIDs) private var preferredSourceIDs
    @Environment(PlayerPresentationController.self) private var playerPresentationController

    @Query private var tracks: [Song]

    public init(album: Album) {
        self.album = album
        let albumID = album.albumID
        _tracks = Query(filter: #Predicate<Song> { $0.albumID == albumID })
    }

    public var body: some View {
        GeometryReader { geo in
            PaletteScrollView(palette: viewModel.palette, heroHeight: heroHeight(for: geo.size.width)) {
                AlbumCover(isCardExpanded: true, viewModel: viewModel, album: album)
            } content: {
                HStack(spacing: 12) {
                    DetailActionButton("play.fill", label: "Play", expands: true) {
                        playTracks(startingAt: 0)
                    }
                    DetailActionButton("shuffle", label: "Shuffle", expands: true) {
                        playTracks(startingAt: tracks.isEmpty ? 0 : Int.random(in: 0 ..< tracks.count), shuffled: true)
                    }
                }
                .padding(.horizontal, ResponsiveLayout.pageMargin(24))
                .padding(.vertical, 24)

                LazyVStack(spacing: 0) {
                    ForEach(Array(tracks.enumerated()), id: \.element.songID) { index, track in
                        AlbumTrackRow(index: index, track: track) {
                            playTracks(startingAt: index)
                        }
                        Divider()
                            .padding(.horizontal, ResponsiveLayout.pageMargin())
                    }
                }
            }
        }
    }

    /// The cover fills the width on a phone; in a Mac window that is far taller than the screen is,
    /// so it stops at the height the artist page's hero uses.
    private func heroHeight(for width: CGFloat) -> CGFloat {
        #if os(macOS)
        min(width, 460)
        #else
        width
        #endif
    }

    private func playTracks(startingAt index: Int, shuffled: Bool = false) {
        guard !tracks.isEmpty else { return }

        // Each song already knows which services it exists on, so this is a mapping rather
        // than a reconstruction. It replaced a ~65-line block that rebuilt a
        // SpotifySearchTrack, a FederatedSearchItem, a payload enum, and a stream-resolving
        // closure per track, on every tap.
        let refs = tracks.compactMap { $0.playableRef(preferring: preferredSourceIDs) }
        guard !refs.isEmpty else { return }

        playbackCommands?.setQueue(refs, startIndex: index, shuffled: shuffled)
        playerPresentationController.expand()
    }
}

// MARK: - Subviews

private struct AlbumTrackRow: View {
    let index: Int
    let track: Song
    let onPlay: () -> Void

    var body: some View {
        Button {
            onPlay()
        } label: {
            VStack {
                HStack {
                    Text("\(index + 1)")
                        .font(.caption.monospacedDigit())
                        .frame(width: 24, alignment: .leading)
                        .legibleForeground(.secondary)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .lineLimit(1)
                            .legibleForeground(.primary)

                        Text(track.primaryArtistName ?? "")
                            .font(.caption)
                            .legibleForeground(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Group {
                        if track.isExplicit {
                            Image(systemName: "e.square.fill")
                                .legibleForeground(.secondary)
                        }

                        Menu {
                            Button {} label: {
                                Text("Download")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .legibleForeground(.secondary)
                                #if os(iOS)
                                .frame(width: 44, height: 44)
                                .contentShape(.rect)
                                #endif
                        }
                        .menuStyle(.button)
                        .buttonStyle(.cisumPlain)
                    }
                    .font(.system(size: 20))
                }
                .fontWeight(.semibold)
            }
            .padding()
        }
        .buttonStyle(.cisumPlain)
    }
}
#endif
