//
//  FederatedSearch.swift
//  SearchCore
//
//  One search across Spotify, YouTube Music, YouTube and Apple Music, as SearchViewModel runs
//  it: all five requests at once, each service's section, then the ranked Top Results and
//  You Might Like. Android calls this whole; iOS's view model runs the same steps itself
//  because it also feeds its caches and prefetch as each request lands.
//

import Foundation
import iTunesKit
import Models
import SpotifySDK
import Utilities
import YouTubeSDK

public struct FederatedSearchResults: Sendable {
    public var sections: [FederatedSearchSection]
    public var spotifyArtists: [FederatedSearchItem] = []
    public var spotifyPlaylists: [FederatedSearchItem] = []
    public var youtubeArtists: [FederatedSearchItem] = []
    public var youtubePlaylists: [FederatedSearchItem] = []
    public var topResults: [FederatedSearchItem] = []
    public var youMightLike: [FederatedSearchItem] = []
    /// The playlist a pasted link names, to ask about instead of listing results.
    public var sharedPlaylist: SharedPlaylist?

    /// The first failing service's message, when every service failed (offline, mostly).
    public var errorMessage: String? {
        let failures = sections.compactMap { if case let .error(message) = $0.state { message } else { nil } }
        return failures.count == sections.count ? failures.first : nil
    }
}

public struct FederatedSearch: Sendable {
    private let music: YouTubeMusicClient
    private let youtube: YouTubeClient
    private let spotify: SpotifySearchClient?
    private let itunes: SearchService
    private let links: LinkResolver?

    public init(music: YouTubeMusicClient, youtube: YouTubeClient, spotify: SpotifySearchClient?, itunes: SearchService = SearchService(), links: LinkResolver? = nil) {
        self.music = music
        self.youtube = youtube
        self.spotify = spotify
        self.itunes = itunes
        self.links = links
    }

    public func search(_ query: String) async -> FederatedSearchResults {
        if MusicLink.opens(query), let links {
            var out = FederatedSearchResults(sections: [])
            switch try? await links.resolve(query) {
            case let .song(song): out.topResults = [SearchItems.shared(song)]
            case let .playlist(playlist): out.sharedPlaylist = playlist
            case nil: out.sections = [FederatedSearchSection(service: .spotify, state: .error("Couldn't open that link"), items: [])]
            }
            return out
        }
        async let spotifyFetch: SpotifySearchResults? = try? await spotify?.search(query, limit: 8, numberOfTopResults: 5, includeAudiobooks: false)
        async let musicFetch = result { try await music.search(query).prefix(5).map(SearchItems.youtubeMusic) }
        async let videoFetch = videos(query)
        async let appleFetch = result {
            try await itunes.search(term: query, media: "music", entity: "song", limit: 10).results.compactMap(SearchItems.appleMusic)
        }
        async let artistsFetch = (try? await music.searchArtists(query)) ?? []
        async let playlistsFetch = (try? await music.searchPlaylists(query)) ?? []

        let (spotifyResults, musicItems, videoItems, appleItems, ytArtists, ytPlaylists) =
            await (spotifyFetch, musicFetch, videoFetch, appleFetch, artistsFetch, playlistsFetch)

        var out = FederatedSearchResults(sections: FederatedSearchSection.defaultSections)
        func apply(_ service: FederatedService, _ result: Result<[FederatedSearchItem], Error>) {
            guard let index = out.sections.firstIndex(where: { $0.service == service }) else { return }
            switch result {
            case let .success(items):
                out.sections[index].items = Array(items.prefix(10))
                out.sections[index].state = .success
            case let .failure(error):
                out.sections[index].items = []
                out.sections[index].state = .error(error.localizedDescription)
            }
        }
        if let spotifyResults {
            apply(.spotify, .success((spotifyResults.tracks?.items ?? []).prefix(8).map(SearchItems.spotify)))
            out.spotifyArtists = (spotifyResults.artists?.items ?? []).prefix(4).map(SearchItems.spotify)
            out.spotifyPlaylists = (spotifyResults.playlists?.items ?? []).prefix(4).map(SearchItems.spotify)
        } else {
            apply(.spotify, .failure(FederatedSearchError.providerUnavailable("Failed to load Spotify")))
        }
        apply(.youtubeMusic, musicItems)
        apply(.youtube, videoItems)
        apply(.providerSDK, appleItems)
        out.youtubeArtists = ytArtists.map(SearchItems.youtubeMusic)
        out.youtubePlaylists = ytPlaylists.map(SearchItems.youtubeMusic)

        out.topResults = SearchRanking.buildUnifiedTopResults(for: query, in: out.sections)
        out.youMightLike = SearchRanking.buildYouMightLikeResults(
            for: query, in: out.sections, anchorResults: out.topResults, excludingIDs: Set(out.topResults.map(\.id))
        )
        return out
    }

    /// Videos search with the music-video rewrite, retrying the raw query if that fails.
    private func videos(_ query: String) async -> Result<[FederatedSearchItem], Error> {
        let rewritten = musicVideoSearchQuery(query)
        let first = await result { try await SearchItems.musicVideos(in: youtube.search(rewritten).items).prefix(5).map(SearchItems.youtube) }
        let raw = rewritten.replacingOccurrences(of: " (Official Music Video)", with: "")
        guard case .failure = first, raw != rewritten else { return first }
        return await result { try await SearchItems.musicVideos(in: youtube.search(raw).items).prefix(5).map(SearchItems.youtube) }
    }

    private func result(_ body: () async throws -> [FederatedSearchItem]) async -> Result<[FederatedSearchItem], Error> {
        do { return try await .success(body()) } catch { return .failure(error) }
    }
}
