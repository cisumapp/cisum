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
import SwiftData
import Utilities
import YouTubeSDK

@MainActor
public extension cisumModule {
    /// Songs matching what the user said, best first.
    ///
    /// One YouTube Music request, not the full federated search: Siri waits on this, and the song
    /// search is the one request that needs no sign-in and has the fastest anonymous path. The
    /// player resolves the actual stream (cache, then provider ladder) once it is handed the ref.
    func siriSearch(_ query: String, limit: Int = 8) async -> [PlayableRef] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        guard let songs = try? await container.providerServices.youtube.music.search(query) else { return [] }
        return songs.prefix(limit).map { song in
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

    /// Shuffles the user's saved songs. Returns false when the library is empty.
    @discardableResult
    func siriPlayLibrary() -> Bool {
        let context = ModelContext(modelContainer)
        var descriptor = FetchDescriptor<Song>()
        descriptor.fetchLimit = 500
        let refs = ((try? context.fetch(descriptor)) ?? []).compactMap { $0.playableRef() }
        guard !refs.isEmpty else { return false }
        container.playbackServices.playbackCommands.setQueue(refs.shuffled(), startIndex: 0, shuffled: false)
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
