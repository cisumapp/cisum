import Foundation
import Models
import Radio
import SpotifySDK
import YouTubeSDK

/// `radio.next` (seed, continuation?): the endless queue's next page, from the same `StationMixer`
/// iOS runs (YouTube Music radio + Spotify's picks + the user's own music). Replies
/// `{"refs": [PlayableRef], "continuation": String?}`; Kotlin appends the refs to the queue.
extension Bridge {
    /// YouTube ids of seeds that aren't YouTube refs, matched before the mixer asks (it asks synchronously).
    @MainActor private static var seedVideoIDs: [String: String] = [:]

    @MainActor static let station = makeStation()

    @MainActor private static func makeStation() -> StationMixer {
        StationMixer(
        youtube: .shared,
        spotify: {
            guard let auth = SpotifySession.auth() else { return .anonymous }
            let pathfinder = SpotifyPathfinderClient(auth: auth)
            let rest = SpotifyRESTClient(auth: auth)
            return SpotifyStationClients(
                search: SpotifySearchClient(pathfinder: pathfinder),
                recommendations: SpotifyRecommendationEngine(pathfinder: pathfinder, restClient: rest),
                account: SpotifySession.account(),
                rest: rest)
        },
        youtubeVideoID: { ref in
            ref.sourceID.hasPrefix("youtube") ? ref.sourceTrackID : seedVideoIDs["\(ref.sourceID):\(ref.sourceTrackID)"]
        },
        localHistory: { (try? await listeningHistory.get().recentPlays(limit: 200, minimumSeconds: 30)) ?? [] }
        )
    }

    struct RadioReply: Encodable {
        let refs: [PlayableRef]
        let continuation: String?
    }

    static func radioCall(_ args: [String: String]) async throws -> String {
        guard let json = args["seed"] else { throw Failure("radio.next: missing 'seed'") }
        let seed = try JSONDecoder().decode(PlayableRef.self, from: Data(json.utf8))
        let videoID = seed.sourceID.hasPrefix("youtube") ? nil : try? await youtubeMatch(for: seed)
        let continuation = args["continuation"].flatMap { $0.isEmpty ? nil : $0 }
        let batch = await MainActor.run { () -> Task<RadioBatch?, Never> in
            if let videoID { seedVideoIDs["\(seed.sourceID):\(seed.sourceTrackID)"] = videoID }
            return Task { @MainActor in await station.nextPage(seed: seed, continuation: continuation) }
        }.value
        return try encode(RadioReply(refs: batch?.refs ?? [], continuation: batch?.continuation))
    }
}
