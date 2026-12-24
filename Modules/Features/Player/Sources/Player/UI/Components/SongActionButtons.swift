//
//  SongActionButtons.swift
//  Player
//
//  Save, add to playlist and the more menu for the playing song, shared by every player theme.
//

#if os(iOS)
import Aesthetics
import Models
import SwiftUI

/// The playing song's actions: a star that saves it, optionally a note that adds it to a playlist,
/// and a menu with the playback mode, share, add to playlist and the equalizer.
///
/// Was the trailing half of `NowPlayingSongInfo`; split out so the Animated Artwork theme can put
/// the same buttons in its capsule without a second copy of the save and sheet logic.
struct SongActionButtons: View {
    let title: String
    let artist: String
    let isExplicit: Bool
    let videoId: String?
    /// The Animated Artwork theme shows add-to-playlist as its own button (♪) as well as in the menu.
    var showsPlaylistButton = false

    @Environment(PlayerViewModel.self) private var playerViewModel
    @Environment(\.savedLibrary) private var savedLibrary
    @State private var isSaved = false
    @State private var isAddToPlaylistPresented = false
    @State private var isEqualizerPresented = false

    private var savableTrack: SavableTrack {
        SavableTrack(
            title: title,
            artist: artist,
            artworkURL: playerViewModel.currentImageURL,
            isExplicit: isExplicit,
            sourceTrackID: videoId,
            youtubeMusicID: videoId
        )
    }

    var body: some View {
        Group {
            Button {
                Task {
                    guard let savedLibrary, videoId != nil else { return }
                    isSaved = await savedLibrary.toggleSaved(savableTrack)
                }
            } label: {
                Image(systemName: isSaved ? "star.fill" : "star")
                    .contentTransition(.symbolEffect(.replace))
                    .tapTarget()
            }
            .sensoryFeedback(.impact, trigger: isSaved)
            .disabled(videoId == nil)
            .accessibilityLabel(isSaved ? "Remove from Library" : "Save to Library")

            if showsPlaylistButton {
                Button {
                    isAddToPlaylistPresented = true
                } label: {
                    Image(systemName: "music.note")
                        .tapTarget()
                }
                .disabled(videoId == nil)
                .accessibilityLabel("Add to Playlist")
            }

            Menu {
                // Cycles off → shuffle → repeat queue → repeat one. Stays open so it can be tapped
                // repeatedly (Apple Music style) via menuActionDismissBehavior.
                Button {
                    playerViewModel.cyclePlaybackMode()
                } label: {
                    Label(PlaybackModeStyle.title(playerViewModel.playbackMode), systemImage: PlaybackModeStyle.icon(playerViewModel.playbackMode))
                }
                .menuActionDismissBehavior(.disabled)

                if let shareURL = playerViewModel.currentSongLink {
                    ShareLink(item: shareURL) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                }

                Button {
                    isAddToPlaylistPresented = true
                } label: {
                    Label("Add to Playlist", systemImage: "text.badge.plus")
                }
                .disabled(videoId == nil)

                Button {
                    isEqualizerPresented = true
                } label: {
                    Label("Equalizer", systemImage: "slider.vertical.3")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .tapTarget()
            }
            .accessibilityLabel("More")
        }
        .sheet(isPresented: $isAddToPlaylistPresented) {
            AddToPlaylistSheet(track: savableTrack)
        }
        .sheet(isPresented: $isEqualizerPresented) {
            NavigationStack { EqualizerView() }
                // The player's white styling would otherwise carry into the sheet.
                .foregroundStyle(Color.primary)
                .font(.body)
                // Sized to the controls: the half-height detent cut the sliders off.
                .presentationDetents([.height(500)])
                .presentationDragIndicator(.visible)
        }
        .task(id: videoId) {
            guard let savedLibrary, videoId != nil else {
                isSaved = false
                return
            }
            isSaved = await savedLibrary.isSaved(fingerprint: savableTrack.fingerprint)
        }
    }
}

/// Names and symbols for the four playback modes, shared by the menu and the transport button.
enum PlaybackModeStyle {
    static func title(_ mode: PlaybackMode) -> String {
        switch mode {
        case .off: String(localized: "Shuffle Off")
        case .shuffle: String(localized: "Shuffle On")
        case .repeatAll: String(localized: "Repeat Queue")
        case .repeatOne: String(localized: "Repeat Song")
        }
    }

    static func icon(_ mode: PlaybackMode) -> String {
        switch mode {
        case .off: "arrow.right"
        case .shuffle: "shuffle"
        case .repeatAll: "repeat"
        case .repeatOne: "repeat.1"
        }
    }
}
#endif
