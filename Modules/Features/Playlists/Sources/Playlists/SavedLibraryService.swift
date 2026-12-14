import Foundation
import Models

/// Concrete `SavedLibraryInterface` backing the app-wide save/add-to-playlist actions.
/// Thin @MainActor wrapper forwarding to the `PlaylistLibraryStore` actor.
@MainActor
public final class SavedLibraryService: SavedLibraryInterface {
    private let store: PlaylistLibraryStore

    public init(store: PlaylistLibraryStore) {
        self.store = store
    }

    public func isSaved(fingerprint: String) async -> Bool {
        await store.isSaved(fingerprint: fingerprint)
    }

    public func toggleSaved(_ track: SavableTrack) async -> Bool {
        await store.toggleSaved(track)
    }

    public func addToPlaylist(_ track: SavableTrack, playlistID: String) async {
        await store.appendItem(track.itemSnapshot(), to: playlistID)
    }

    public func localPlaylists() async -> [LocalPlaylistRef] {
        await store.localPlaylistRefs()
    }

    @discardableResult
    public func createLocalPlaylist(title: String) async -> String {
        await store.createLocalPlaylist(title: title)
    }
}
