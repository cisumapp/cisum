import Foundation
import Models
import PlaybackCore
import ProviderSDK
import SQLiteStore
import YouTubeSDK

/// `match.*`: which YouTube Music track a Spotify or Apple Music song is, so Android can play it.
///
/// The resolver's step 3 on iOS, with the same `SongMatcher` (variants, user uploads refused,
/// official audio over the video, a 0.55 floor), persisted so it runs once per song. Android
/// plays only YouTube streams and resolves them itself, so the cached-URL step and the
/// cross-provider stream ranking have nothing to do here.
extension Bridge {
    static let bindings: Result<SQLiteSongBindingStore, Error> = Result { try SQLiteSongBindingStore(path: databasePath) }
    static let youtubeMusicID = "youtube_music"

    static func matchCall(_ method: String, _ args: [String: String]) async throws -> String {
        let ref = try JSONDecoder().decode(PlayableRef.self, from: Data((args["ref"] ?? "").utf8))
        switch method {
        case "match.youtube":
            return try encode(try await youtubeMatch(for: ref))
        case "match.forget":
            await (try bindings.get()).unbind(ref, on: youtubeMusicID)
            return "null"
        default:
            throw Failure("unknown method '\(method)'")
        }
    }

    /// The YouTube Music video id to play for `ref`, or nil when nothing matches well enough.
    static func youtubeMatch(for ref: PlayableRef) async throws -> String? {
        if ref.sourceID == "youtube" || ref.sourceID == youtubeMusicID { return ref.sourceTrackID }
        let store = try bindings.get()
        if let known = await store.binding(for: ref, on: youtubeMusicID) { return known }

        let target = MatchTarget(title: ref.title, artist: ref.artist, album: ref.album, durationSeconds: ref.durationSeconds, isrc: ref.isrc)
        let result = try await SongMatcher().match(target, sourceID: youtubeMusicID) { query, limit in
            try await music.searchSongs(query).prefix(limit).map(sourceTrack)
        }
        guard let id = result?.track.id else { return nil }
        await store.bind(ref, on: youtubeMusicID, to: id)
        return id
    }

    /// YouTubeMusicSource.searchTracks's mapping (Core, Apple-only).
    private static func sourceTrack(_ song: YouTubeMusicSong) -> SourceTrack {
        let kind: RecordingKind? = switch song.videoType {
        case .officialAudio: .officialAudio
        case .musicVideo: .musicVideo
        case .userUpload: .userUpload
        case .other, nil: nil
        }
        return SourceTrack(
            id: song.videoId, title: song.title, artist: song.artists.joined(separator: ", "), album: song.album,
            durationSeconds: song.duration, artworkURL: song.thumbnailURL, isExplicit: song.isExplicit, recordingKind: kind
        )
    }
}
