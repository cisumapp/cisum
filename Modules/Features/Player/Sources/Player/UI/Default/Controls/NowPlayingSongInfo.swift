//
//  NowPlayingSongInfo.swift
//  Player
//
//  Split out of NowPlayingComponents.swift, which held 12 unrelated views in 500 lines.
//  View bodies are byte-identical to before the split.
//

#if os(iOS)
import Aesthetics
import Models
import SwiftData
import Utilities
import SwiftUI

struct NowPlayingSongInfo: View, Equatable {
    let title: String
    let artist: String
    let isExplicit: Bool
    let videoId: String?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.router) private var router
    @Environment(PlayerPresentationController.self) private var presentation

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title &&
            lhs.artist == rhs.artist &&
            lhs.isExplicit == rhs.isExplicit &&
            lhs.videoId == rhs.videoId
    }

    /// The player goes down and the artist's page opens in the current tab.
    private func openArtist() {
        let page = Artist.findOrInsert(named: artist, in: modelContext)
        presentation.collapse()
        router.navigate(to: .artist(id: page.artistID))
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)

                    if isExplicit {
                        Text("E")
                            .font(.caption2.bold())
                            .foregroundStyle(Color.white.opacity(0.8))
                            .padding(4)
                            .background(Color.onMedia.opacity(0.1), in: RoundedRectangle(cornerRadius: 4))
                    }
                }

                Button(action: openArtist) {
                    Text(artist)
                        .font(.headline)
                        .foregroundColor(Color.white.opacity(0.8))
                        .fontWeight(.semibold)
                }
                .buttonStyle(.cisumPlain)
                .disabled(artist.isEmpty)
                .accessibilityHint("Opens the artist's page")

                // The stream actually playing, as opposed to the track that was asked for.
                // Reads the environment directly, so a fallback updating mid-track does not need
                // this view's own `Equatable` inputs to change.
                ActiveStreamLabel()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 12) {
                SongActionButtons(title: title, artist: artist, isExplicit: isExplicit, videoId: videoId)
            }
            .foregroundStyle(Color.white)
            .font(.title2)
            .frame(alignment: .trailing)
        }
        .frame(height: 60)
        .padding(.top, 80)
    }
}
#endif
