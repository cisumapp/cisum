import Foundation
import Models
import SQLiteStore
import Testing

@Test func aMatchIsKeptPerSongAndService() async throws {
    let path = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite").path
    let store = try SQLiteSongBindingStore(path: path)
    let song = PlayableRef(songID: nil, sourceID: "apple_music", sourceTrackID: "1440818839", title: "Anti-Hero", artist: "Taylor Swift", artworkURL: nil, album: nil)

    #expect(await store.binding(for: song, on: "youtube_music") == nil)
    await store.bind(song, on: "youtube_music", to: "3YgtjHZyCIQ")
    #expect(await store.binding(for: song, on: "youtube_music") == "3YgtjHZyCIQ")
    #expect(await store.binding(for: song, on: "spotify") == nil)

    // A second store on the same file reads it: the match outlives the process.
    #expect(await (try SQLiteSongBindingStore(path: path)).binding(for: song, on: "youtube_music") == "3YgtjHZyCIQ")

    await store.unbind(song, on: "youtube_music")
    #expect(await store.binding(for: song, on: "youtube_music") == nil)
}
