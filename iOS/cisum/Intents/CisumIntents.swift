//
//  CisumIntents.swift
//  cisum
//
//  Siri, Shortcuts, Spotlight and the Action Button drive the player from here.
//
//  Every intent is an `AudioPlaybackIntent`: the system performs it inside the app's own process
//  without bringing the UI forward, and keeps the app alive in the background for the audio. That
//  is what makes "Hey Siri, play X on cisum" start sound without a launch screen in between.
//

import AppIntents
import Core
import Foundation
import Models

/// The running app's module, set once at launch. Intents run in the same process, so this is the
/// live player rather than a copy of it.
@MainActor
enum IntentBridge {
    static var module: cisumModule?
}

// MARK: - Entity

/// A song Siri can name. The id is the whole `PlayableRef` (JSON), so Siri can hand it back later
/// (Shortcuts, Spotlight, a repeated request) and playback needs no second search.
struct TrackEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Song")
    static let defaultQuery = TrackQuery()

    let id: String
    let ref: PlayableRef

    init(_ ref: PlayableRef) {
        self.ref = ref
        self.id = (try? JSONEncoder().encode(ref)).flatMap { String(data: $0, encoding: .utf8) } ?? ref.sourceTrackID
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(ref.title)",
            subtitle: ref.artist.isEmpty ? nil : "\(ref.artist)",
            image: ref.artworkURL.map { DisplayRepresentation.Image(url: $0) }
        )
    }
}

/// `EntityStringQuery` is what lets Siri pass the words the user spoke ("blinding lights") to a
/// search instead of only matching a fixed list.
struct TrackQuery: EntityStringQuery {
    func entities(matching string: String) async throws -> [TrackEntity] {
        guard let module = await IntentBridge.module else { return [] }
        return await module.siriSearch(string).map(TrackEntity.init)
    }

    func entities(for identifiers: [String]) async throws -> [TrackEntity] {
        identifiers.compactMap {
            $0.data(using: .utf8).flatMap { try? JSONDecoder().decode(PlayableRef.self, from: $0) }.map(TrackEntity.init)
        }
    }

    /// The only names Siri can hear inside "Play X on cisum": an App Shortcut phrase matches the
    /// values listed here, never free speech. Any other song goes through `PlayMusicIntent`,
    /// which asks for the name.
    // ponytail: 100 newest saved songs (the system caps an app at 1000 phrases, 3 per song).
    // Free speech goes through `PlayMediaHandler` (SiriKit).
    func suggestedEntities() async throws -> [TrackEntity] {
        guard let module = await IntentBridge.module else { return [] }
        return await module.siriSavedSongs(limit: 100).map(TrackEntity.init)
    }
}

/// A playlist Siri can name. The names are listed in advance, so "play <playlist> on cisum" works.
struct PlaylistEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Playlist")
    static let defaultQuery = PlaylistQuery()

    let id: String
    let title: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }
}

struct PlaylistQuery: EntityStringQuery {
    func entities(matching string: String) async throws -> [PlaylistEntity] {
        guard let module = await IntentBridge.module,
              let match = await module.siriPlaylist(named: string, exact: false)
        else { return [] }
        return [PlaylistEntity(id: match.playlistID, title: match.title)]
    }

    func entities(for identifiers: [String]) async throws -> [PlaylistEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [PlaylistEntity] {
        guard let module = await IntentBridge.module else { return [] }
        return await module.siriPlaylists().map { PlaylistEntity(id: $0.playlistID, title: $0.title) }
    }
}

// MARK: - Intents

struct PlayPlaylistIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play a Playlist"
    static let description = IntentDescription("Plays one of your cisum playlists.")

    @Parameter(title: "Playlist", requestValueDialog: "Which playlist?")
    var playlist: PlaylistEntity

    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$playlist)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let module = IntentBridge.module else { throw IntentError.notReady }
        guard await module.siriPlayPlaylist(id: playlist.id) else { throw IntentError.nothingFound(playlist.title) }
        return .result(dialog: "Playing \(playlist.title)")
    }
}

struct PlayTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play a Song"
    static let description = IntentDescription("Plays a song in cisum.")

    @Parameter(title: "Song", requestValueDialog: "Which song?")
    var song: TrackEntity

    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$song)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let module = IntentBridge.module else { throw IntentError.notReady }
        module.siriPlay([song.ref])
        return .result(dialog: "Playing \(song.ref.title)")
    }
}

/// For Shortcuts and for "play a song on cisum": Siri asks what, then searches for anything.
struct PlayMusicIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Music"
    static let description = IntentDescription("Searches cisum and plays the best match.")

    @Parameter(title: "Search", requestValueDialog: "What do you want to play?")
    var query: String

    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$query)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let module = IntentBridge.module else { throw IntentError.notReady }
        let refs = await module.siriSearch(query)
        guard let first = refs.first else { throw IntentError.nothingFound(query) }
        module.siriPlay(refs)
        return .result(dialog: "Playing \(first.title)")
    }
}

struct PlayLibraryIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play My Library"
    static let description = IntentDescription("Shuffles the songs saved in cisum.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let module = IntentBridge.module else { throw IntentError.notReady }
        guard await module.siriPlayLibrary() else { throw IntentError.emptyLibrary }
        return .result(dialog: "Shuffling your library")
    }
}

struct ResumeIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Resume"
    @MainActor func perform() async throws -> some IntentResult {
        IntentBridge.module?.siriResume()
        return .result()
    }
}

struct PauseIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Pause"
    @MainActor func perform() async throws -> some IntentResult {
        IntentBridge.module?.siriPause()
        return .result()
    }
}

struct NextTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next Song"
    @MainActor func perform() async throws -> some IntentResult {
        IntentBridge.module?.siriNext()
        return .result()
    }
}

struct PreviousTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous Song"
    @MainActor func perform() async throws -> some IntentResult {
        IntentBridge.module?.siriPrevious()
        return .result()
    }
}

enum IntentError: Error, CustomLocalizedStringResourceConvertible {
    case notReady, emptyLibrary, nothingFound(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady: "cisum isn't ready yet. Try again in a moment."
        case .emptyLibrary: "Your cisum library is empty."
        case let .nothingFound(query): "I couldn't find \(query) in cisum."
        }
    }
}

// MARK: - Siri phrases

struct CisumShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayTrackIntent(),
            phrases: [
                "Play \(\.$song) on \(.applicationName)",
                "Play \(\.$song) in \(.applicationName)",
                "\(.applicationName) play \(\.$song)",
            ],
            shortTitle: "Play a Song",
            systemImageName: "play.circle.fill"
        )
        AppShortcut(
            intent: PlayPlaylistIntent(),
            phrases: [
                "Play my \(\.$playlist) playlist on \(.applicationName)",
                "Play the \(\.$playlist) playlist on \(.applicationName)",
                "Play playlist \(\.$playlist) on \(.applicationName)",
            ],
            shortTitle: "Play a Playlist",
            systemImageName: "music.note.list"
        )
        AppShortcut(
            intent: PlayMusicIntent(),
            phrases: [
                "Play music on \(.applicationName)",
                "Play a song on \(.applicationName)",
                "Search \(.applicationName)",
            ],
            shortTitle: "Play Music",
            systemImageName: "magnifyingglass"
        )
        AppShortcut(
            intent: PlayLibraryIntent(),
            phrases: [
                "Play my library on \(.applicationName)",
                "Shuffle my library on \(.applicationName)",
                "Shuffle \(.applicationName)",
            ],
            shortTitle: "Shuffle Library",
            systemImageName: "shuffle"
        )
        AppShortcut(
            intent: ResumeIntent(),
            phrases: ["Resume \(.applicationName)", "Resume music on \(.applicationName)"],
            shortTitle: "Resume",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: PauseIntent(),
            phrases: ["Pause \(.applicationName)"],
            shortTitle: "Pause",
            systemImageName: "pause.fill"
        )
        AppShortcut(
            intent: NextTrackIntent(),
            phrases: ["Next song on \(.applicationName)", "Skip on \(.applicationName)"],
            shortTitle: "Next",
            systemImageName: "forward.fill"
        )
        AppShortcut(
            intent: PreviousTrackIntent(),
            phrases: ["Previous song on \(.applicationName)"],
            shortTitle: "Previous",
            systemImageName: "backward.fill"
        )
    }
}
