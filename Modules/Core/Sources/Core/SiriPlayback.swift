//
//  SiriPlayback.swift
//  Core
//
//  What Siri, Shortcuts and Spotlight call. Everything here runs in the app's own process (App
//  Intents with `AudioPlaybackIntent` are performed in the app, in the background, with no UI), so
//  it talks to the live player directly instead of going through a UI route.
//

import Foundation
import Models
import SearchCore
import Utilities
import YouTubeSDK

@MainActor
public extension cisumModule {
    /// Songs matching what the user said, best first.
    ///
    /// One YouTube Music request, not the full federated search: Siri waits on this, and the song
    /// search is the one request that needs no sign-in and has the fastest anonymous path. It is the
    /// Songs shelf only: the mixed search puts fan uploads ("slowed + reverb") first. The player
    /// resolves the actual stream (cache, then provider ladder) once it is handed the ref.
    func siriSearch(_ query: String, artist: String? = nil, limit: Int = 8) async -> [PlayableRef] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        guard let songs = try? await container.providerServices.youtube.music.searchSongs(query) else { return [] }
        return SpokenSearch.ranked(songs, query: query, artist: artist).prefix(limit).map { song in
            PlayableRef(
                songID: nil,
                sourceID: "youtube_music",
                sourceTrackID: song.videoId,
                title: song.title,
                artist: song.artistsDisplay,
                artworkURL: song.thumbnailURL,
                durationSeconds: song.duration
            )
        }
    }

    /// Plays one track now, and keeps the rest of the matches queued behind it so "next" works.
    func siriPlay(_ refs: [PlayableRef]) {
        guard !refs.isEmpty else { return }
        let commands = container.playbackServices.playbackCommands
        if refs.count == 1 {
            commands.load(refs[0], preserveQueue: false)
        } else {
            commands.setQueue(refs, startIndex: 0, shuffled: false)
        }
    }

    /// Every song in the library (starred and imported playlists), newest first. The library is
    /// playlist rows: starring a song writes no `Song`.
    func siriSavedSongs(limit: Int) async -> [PlayableRef] {
        let items = await container.libraryServices.playlistLibraryStore.allItemSnapshots()
        // A plain loop on purpose: a lazy chain walks a stateful dedupe filter twice and traps.
        var seen = Set<String>()
        var refs: [PlayableRef] = []
        for item in items.sorted(by: { $0.createdAt > $1.createdAt }) where refs.count < limit {
            guard let ref = item.playableRef(), seen.insert(item.sourceTrackFingerprint).inserted else { continue }
            refs.append(ref)
        }
        return refs
    }

    /// Shuffles the user's saved songs. Returns false when the library is empty.
    @discardableResult
    func siriPlayLibrary() async -> Bool {
        let refs = await siriSavedSongs(limit: 500)
        guard !refs.isEmpty else { return false }
        container.playbackServices.playbackCommands.setQueue(refs.shuffled(), startIndex: 0, shuffled: false)
        return true
    }

    /// The user's playlists that have songs, most recently updated first.
    func siriPlaylists() async -> [PlaylistSnapshot] {
        let store = container.libraryServices.playlistLibraryStore
        let filled = await Set(store.allItemSnapshots().map(\.playlistID))
        return await store.playlistSnapshots().filter { filled.contains($0.playlistID) }
    }

    /// The playlist the user named. "my gym playlist" means "Gym". With `exact` false, part of a
    /// title is enough.
    func siriPlaylist(named spoken: String, exact: Bool) async -> PlaylistSnapshot? {
        let name = spoken.lowercased().split(separator: " ")
            .filter { $0 != "my" && $0 != "playlist" }
            .joined(separator: " ")
        guard !name.isEmpty else { return nil }
        let playlists = await siriPlaylists()
        return playlists.first { $0.title.lowercased() == name || $0.title.lowercased() == spoken.lowercased() }
            ?? (exact ? nil : playlists.first { $0.title.localizedCaseInsensitiveContains(name) })
    }

    /// Plays a playlist in its own order. False when nothing in it can be played.
    @discardableResult
    func siriPlayPlaylist(id: String, shuffled: Bool = false) async -> Bool {
        let items = await container.libraryServices.playlistLibraryStore.itemSnapshots(for: id)
        let refs = items.compactMap { $0.playableRef() }
        guard !refs.isEmpty else { return false }
        container.playbackServices.playbackCommands.setQueue(shuffled ? refs.shuffled() : refs, startIndex: 0, shuffled: false)
        return true
    }

    /// Resume what was playing, never toggle: "play" while playing must not pause.
    func siriResume() {
        let transport = container.playbackServices.transportState
        if !transport.isPlaying { container.playbackServices.playbackCommands.togglePlayPause() }
    }

    func siriPause() {
        let transport = container.playbackServices.transportState
        if transport.isPlaying { container.playbackServices.playbackCommands.togglePlayPause() }
    }

    func siriNext() { container.playbackServices.playbackCommands.skipToNext() }
    func siriPrevious() { container.playbackServices.playbackCommands.skipToPrevious() }
}
