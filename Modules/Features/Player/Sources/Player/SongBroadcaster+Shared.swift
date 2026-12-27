//
//  SongBroadcaster+Shared.swift
//  Player
//

import Foundation
import PlaybackCore
import YouTubeSDK

extension SongBroadcaster {
    private static let storageKey = "song_endpoints"

    /// The app's endpoints, in the Keychain because an address or its key is as good as a password.
    public static let shared = {
        // The Keychain outlives the app. Without the flag this is a new install, and addresses from
        // the last one must not quietly start hearing about songs again.
        let isKnown = UserDefaults.standard.bool(forKey: storageKey)
        if !isKnown { Keychain.delete(key: storageKey) }
        let stored = Keychain.load(key: storageKey).flatMap { try? JSONDecoder().decode([SongEndpoint].self, from: Data($0.utf8)) }
        return SongBroadcaster(endpoints: stored ?? []) { endpoints in
            guard !endpoints.isEmpty, let data = try? JSONEncoder().encode(endpoints) else {
                return Keychain.delete(key: storageKey)
            }
            Keychain.save(String(decoding: data, as: UTF8.self), key: storageKey)
            UserDefaults.standard.set(true, forKey: storageKey)
        }
    }()
}
