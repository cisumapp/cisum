//
//  PlayMediaHandler.swift
//  cisum
//
//  "Hey Siri, play <anything> on cisum". An App Shortcut phrase only matches song names listed in
//  advance, so free speech comes through SiriKit's `INPlayMediaIntent`, handled in the app itself
//  (no extension). Needs the Siri entitlement and `INIntentsSupported` in Info.plist.
//

import Core
import Intents
import Models
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_: UIApplication, handlerFor intent: INIntent) -> Any? {
        intent is INPlayMediaIntent ? PlayMediaHandler() : nil
    }
}

@MainActor
final class PlayMediaHandler: NSObject, @preconcurrency INPlayMediaIntentHandling {
    func resolveMediaItems(for intent: INPlayMediaIntent) async -> [INPlayMediaMediaItemResolutionResult] {
        let query = Self.query(intent)
        // "Play cisum" / "play music on cisum": nothing to look up.
        guard !query.isEmpty else { return [.notRequired()] }
        // A playlist when Siri heard "playlist", or when the words are exactly one's title.
        let wantsPlaylist = intent.mediaSearch?.mediaType == .playlist
        if let playlist = await IntentBridge.module?.siriPlaylist(named: query, exact: !wantsPlaylist) {
            let item = INMediaItem(identifier: Self.playlistPrefix + playlist.playlistID, title: playlist.title, type: .playlist, artwork: nil)
            return INPlayMediaMediaItemResolutionResult.successes(with: [item])
        }
        if wantsPlaylist { return [.unsupported()] }
        guard let ref = await IntentBridge.module?.siriSearch(query, artist: intent.mediaSearch?.artistName, limit: 1).first else {
            return [.unsupported()]
        }
        let item = INMediaItem(identifier: TrackEntity(ref).id, title: ref.title, type: .song, artwork: nil, artist: ref.artist)
        return INPlayMediaMediaItemResolutionResult.successes(with: [item])
    }

    func handle(intent: INPlayMediaIntent) async -> INPlayMediaIntentResponse {
        let failure = INPlayMediaIntentResponse(code: .failure, userActivity: nil)
        guard let module = IntentBridge.module else { return failure }

        let identifier = intent.mediaItems?.first?.identifier
        if let identifier, identifier.hasPrefix(Self.playlistPrefix) {
            let playlistID = String(identifier.dropFirst(Self.playlistPrefix.count))
            guard await module.siriPlayPlaylist(id: playlistID, shuffled: intent.playShuffled == true) else { return failure }
        } else if let id = identifier,
           let ref = try? JSONDecoder().decode(PlayableRef.self, from: Data(id.utf8))
        {
            module.siriPlay([ref])
        } else if intent.resumePlayback == true {
            module.siriResume()
        } else if await !module.siriPlayLibrary() {
            module.siriResume()
        }
        return INPlayMediaIntentResponse(code: .success, userActivity: nil)
    }

    private static let playlistPrefix = "playlist:"

    private static func query(_ intent: INPlayMediaIntent) -> String {
        [intent.mediaSearch?.mediaName, intent.mediaSearch?.artistName]
            .compactMap(\.self)
            .joined(separator: " ")
    }
}
