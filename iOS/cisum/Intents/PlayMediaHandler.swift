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
        guard let ref = await IntentBridge.module?.siriSearch(query, limit: 1).first else {
            return [.unsupported()]
        }
        let item = INMediaItem(identifier: TrackEntity(ref).id, title: ref.title, type: .song, artwork: nil, artist: ref.artist)
        return INPlayMediaMediaItemResolutionResult.successes(with: [item])
    }

    func handle(intent: INPlayMediaIntent) async -> INPlayMediaIntentResponse {
        let failure = INPlayMediaIntentResponse(code: .failure, userActivity: nil)
        guard let module = IntentBridge.module else { return failure }

        if let id = intent.mediaItems?.first?.identifier,
           let ref = try? JSONDecoder().decode(PlayableRef.self, from: Data(id.utf8))
        {
            await module.siriPlay(followedByMatches: ref)
        } else if intent.resumePlayback == true {
            module.siriResume()
        } else if await !module.siriPlayLibrary() {
            module.siriResume()
        }
        return INPlayMediaIntentResponse(code: .success, userActivity: nil)
    }

    private static func query(_ intent: INPlayMediaIntent) -> String {
        [intent.mediaSearch?.mediaName, intent.mediaSearch?.artistName]
            .compactMap(\.self)
            .joined(separator: " ")
    }
}
