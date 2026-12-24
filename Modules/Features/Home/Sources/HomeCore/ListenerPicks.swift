//
//  ListenerPicks.swift
//  HomeCore
//
//  Home's recommendations from what the user played in cisum, with or without a sign-in.
//

import Foundation
import Models
import PlaybackCore
import Utilities
import YouTubeSDK

/// Songs like one the user played.
public struct HomeShelf: Codable, Sendable {
    public let title: String
    public let items: [HomeFeedItem]
}

/// One round of picks: a few of the user's songs, what YouTube Music plays after each, and
/// playlists around their artists.
@MainActor
final class ListenerPicks {
    struct Page {
        /// The songs like the first seed, apart from the rest.
        var like: HomeShelf?
        var songs: [HomeFeedItem] = []
        var playlists: [HomeFeedItem] = []
    }

    static let seedsPerPage = 4
    /// How far back a seed may come from; what was played before that no longer sounds like them.
    private static let seedPool = 60
    private static let songsPerSeed = 12
    private static let playlistsPerSeed = 3

    private let youtube: YouTube
    /// Seeds already used, so each later page follows other songs.
    private var used = Set<String>()

    init(youtube: YouTube) {
        self.youtube = youtube
    }

    func restart() {
        used.removeAll()
    }

    /// `plays` is newest first. Nil when no seed is left or none could be reached.
    func nextPage(plays: [PlayableRef], leadsWithShelf: Bool) async -> Page? {
        let seeds = Self.seeds(from: plays, excluding: used, startingWithNewest: leadsWithShelf)
        guard !seeds.isEmpty else { return nil }
        used.formUnion(seeds.map(PlaybackQueue.songKey))

        let youtube = youtube
        let answers = await withTaskGroup(of: (Int, [YouTubeMusicSong], [YouTubeMusicPlaylist]).self) { group in
            for (index, seed) in seeds.enumerated() {
                group.addTask {
                    async let songs = Self.radio(after: seed, youtube: youtube)
                    async let playlists = try? youtube.music.searchPlaylists(seed.artist)
                    return await (index, songs, playlists ?? [])
                }
            }
            var answers: [(Int, [YouTubeMusicSong], [YouTubeMusicPlaylist])] = []
            for await answer in group { answers.append(answer) }
            return answers.sorted { $0.0 < $1.0 }
        }

        // Something new: songs they have played are already in Jump Back In and the Library.
        var known = Set(plays.map(PlaybackQueue.songKey))
        var rows = answers.map { _, songs, _ in
            Array(songs.filter { known.insert(PlaybackQueue.songKey(Self.ref(from: $0))).inserted }
                .prefix(Self.songsPerSeed).map(HomeFeedItem.musicSong))
        }

        var page = Page()
        if leadsWithShelf, let first = rows.first, !first.isEmpty {
            let title = normalizedMusicDisplayTitle(seeds[0].title, artist: seeds[0].artist)
            // Uploads list the film, cast and label after a bar.
            let name = title.split(separator: "|").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? title
            page.like = HomeShelf(title: String(localized: "More Like \(name)"), items: first)
            rows.removeFirst()
        }
        page.songs = Self.interleave(rows)
        page.playlists = Self.interleave(answers.map { _, _, playlists in
            playlists.prefix(Self.playlistsPerSeed).map(HomeFeedItem.musicPlaylist)
        })
        return page.like == nil && page.songs.isEmpty && page.playlists.isEmpty ? nil : page
    }

    /// Different artists, picked at random from recent plays so Home is not the same every time.
    static func seeds(from plays: [PlayableRef], excluding used: Set<String>, startingWithNewest: Bool) -> [PlayableRef] {
        let pool = plays.prefix(seedPool).filter { !used.contains(PlaybackQueue.songKey($0)) }
        let ordered = startingWithNewest ? Array(pool.prefix(1)) + pool.dropFirst().shuffled() : pool.shuffled()
        var artists = Set<String>()
        return Array(ordered.filter { artists.insert(artistKey($0)).inserted }.prefix(seedsPerPage))
    }

    static func interleave<T>(_ rows: [[T]]) -> [T] {
        (0 ..< (rows.map(\.count).max() ?? 0)).flatMap { column in
            rows.compactMap { column < $0.count ? $0[column] : nil }
        }
    }

    private static func artistKey(_ ref: PlayableRef) -> String {
        PlaybackQueue.songKey(ref).split(separator: "|").last.map(String.init) ?? ""
    }

    private nonisolated static func radio(after seed: PlayableRef, youtube: YouTube) async -> [YouTubeMusicSong] {
        do {
            var id: String? = seed.sourceTrackID
            if !seed.sourceID.hasPrefix("youtube") {
                id = try await youtube.music.searchSongs("\(seed.title) \(seed.artist)").first?.videoId
            }
            guard let id else { return [] }
            return try await youtube.music.getRadio(videoId: id).items.filter { $0.videoId != id }
        } catch {
            PerfLog.warning("Home: no songs like '\(seed.title)': \(error.localizedDescription)")
            return []
        }
    }

    private static func ref(from song: YouTubeMusicSong) -> PlayableRef {
        PlayableRef(songID: nil, sourceID: "youtube_music", sourceTrackID: song.videoId, title: song.title, artist: song.artistsDisplay)
    }
}
