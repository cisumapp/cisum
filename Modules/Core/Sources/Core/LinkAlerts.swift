import Models
import SwiftUI

/// Asks before adding a linked playlist, and says when a link could not be opened.
struct LinkAlerts: ViewModifier {
    let cisum: cisumModule

    func body(content: Content) -> some View {
        @Bindable var deepLink = cisum.deepLinkCoordinator
        content
            .alert(
                deepLink.pendingPlaylist.map { "Add “\($0.playlist.displayName)” to your library?" } ?? "",
                isPresented: Binding(
                    get: { deepLink.pendingPlaylist != nil },
                    set: {
                        if !$0 {
                            deepLink.pendingPlaylist = nil
                        }
                    }
                ),
                presenting: deepLink.pendingPlaylist
            ) { pending in
                Button("nvm", role: .cancel) {}
                Button("okayy") {
                    Task {
                        if await cisum.importSharedPlaylist(pending.playlist) != nil {
                            // Land in the Library (under "Shared"), not a pushed detail.
                            cisum.router.navigate(to: .library)
                        } else {
                            deepLink.showsFailure = true
                        }
                    }
                }
            } message: { pending in
                Text(sharedPlaylistMessage(pending.playlist))
            }
            .alert("Couldn't open that link", isPresented: $deepLink.showsFailure) {} message: {
                Text("cisum opens songs, albums and playlists from Spotify, YouTube and Apple Music.")
            }
    }

    private func sharedPlaylistMessage(_ playlist: SharedPlaylist) -> String {
        switch playlist {
        case let .embedded(_, author, sharedBy, tracks):
            var parts = [tracks.count == 1 ? String(localized: "1 song") : String(localized: "\(tracks.count) songs")]
            if let sharedBy, !sharedBy.isEmpty {
                parts.append(String(localized: "shared by \(sharedBy)"))
            } else if let author, !author.isEmpty {
                parts.append(String(localized: "by \(author)"))
            }
            return parts.joined(separator: " · ")
        case .imported:
            return String(localized: "Imported playlist")
        case .shortened:
            return String(localized: "Shared playlist")
        }
    }
}
