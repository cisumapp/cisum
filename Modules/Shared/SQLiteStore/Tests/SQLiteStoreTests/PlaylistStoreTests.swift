import Foundation
import Models
import Testing
@testable import SQLiteStore

struct PlaylistStoreTests {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).sqlite").path

    @Test func savingTogglesAndFeedsTheLibrary() async throws {
        let store = try SQLitePlaylistStore(path: path)
        let song = SavableTrack(title: "Levitating", artist: "Dua Lipa, DaBaby", album: "Future Nostalgia", youtubeID: "abc")
        #expect(await store.toggleSaved(song))
        #expect(await store.isSaved(fingerprint: song.fingerprint))
        await store.appendItem(song.itemSnapshot(), to: PlaylistRules.savedPlaylistID) // duplicate: skipped
        #expect(await store.itemSnapshots(for: PlaylistRules.savedPlaylistID).count == 1)

        let index = LibraryIndex(items: await store.allItemSnapshots())
        #expect(index.artists.map(\.name) == ["Dua Lipa"])
        #expect(index.albums.map(\.title) == ["Future Nostalgia"])
        #expect(index.songs.first?.item.playableRef()?.sourceTrackID == "abc")

        #expect(await store.toggleSaved(song) == false)
        #expect(await store.allItemSnapshots().isEmpty)
    }

    @Test func removingClosesTheGapAndPlaylistsPersist() async throws {
        let store = try SQLitePlaylistStore(path: path)
        let id = await store.createLocalPlaylist(title: "Mix", source: .local)
        for t in ["A", "B", "C"] { await store.appendItem(SavableTrack(title: t, artist: "X").itemSnapshot(), to: id) }
        await store.removeItem(fingerprint: SavableTrack(title: "B", artist: "X").fingerprint, from: id)
        await store.renamePlaylist(playlistID: id, title: "Mix 2")

        let reopened = try SQLitePlaylistStore(path: path)
        #expect(await reopened.itemSnapshots(for: id).map(\.title) == ["A", "C"])
        #expect(await reopened.itemSnapshots(for: id).map(\.sortIndex) == [0, 1])
        #expect(await reopened.localPlaylistRefs() == [LocalPlaylistRef(id: id, title: "Mix 2")])
        #expect(await reopened.playlistSnapshots().first?.itemCount == 2)
    }
}

/// The Android bridge's stores all open one file at launch.
@Test func storesOpenOneFileTogether() async throws {
    for _ in 0..<20 {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).sqlite").path
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<4 {
                group.addTask { _ = try SQLitePlaylistStore(path: path) }
                group.addTask { _ = try SQLiteSongBindingStore(path: path) }
            }
            try await group.waitForAll()
        }
    }
}
