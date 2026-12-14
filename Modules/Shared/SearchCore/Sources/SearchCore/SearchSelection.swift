//
//  SearchSelection.swift
//  SearchCore
//
//  What the results list shows of a search: the artists worth a bubble, the artist the query
//  names (who heads the results with their songs) and which service's playlists fill the shelf.
//  Moved out of SearchResultsList unchanged.
//

import Foundation
import Models
import Utilities

public enum SearchSelection {
    /// The artists the query names, then the artists of the top songs; sources pad their artist
    /// lists with anyone popular, and those are left out. Spotify's first, then YouTube Music's,
    /// one per name.
    public static func artists(query: String, songs: [FederatedSearchItem], spotify: [FederatedSearchItem], youtube: [FederatedSearchItem]) -> [FederatedSearchItem] {
        let query = tokenSet(from: query)
        let topSongArtists = songs.prefix(3).map { normalizedRankingText($0.displayArtist) }
        var seen = Set<String>()
        let relevant = (spotify + youtube).filter { artist in
            let name = normalizedRankingText(artist.title)
            guard !name.isEmpty, seen.insert(name).inserted else { return false }
            return isNamed(artist, in: query) || topSongArtists.contains { $0.contains(name) }
        }
        return relevant.filter { isNamed($0, in: query) } + relevant.filter { !isNamed($0, in: query) }
    }

    /// The artist the query names, if one does.
    public static func namedArtist(in artists: [FederatedSearchItem], query: String) -> FederatedSearchItem? {
        artists.first.flatMap { isNamed($0, in: tokenSet(from: query)) ? $0 : nil }
    }

    /// Every word of the artist's name is in the query ("anti-hero taylor swift"), or the query is
    /// the start of their name ("kendrick").
    static func isNamed(_ artist: FederatedSearchItem, in query: Set<String>) -> Bool {
        let name = tokenSet(from: artist.title)
        return share(of: name, foundIn: query) == 1 || share(of: query, foundIn: name) == 1
    }

    /// YouTube Music's first: those open as a `PlaylistCard` with their tracks and no import.
    /// Spotify's only fill in when YouTube has none, so the shelf never mixes cards and tiles.
    public static func playlists(youtube: [FederatedSearchItem], spotify: [FederatedSearchItem]) -> [FederatedSearchItem] {
        youtube.isEmpty ? spotify : youtube
    }

    public static func songs(by artist: FederatedSearchItem, in songs: [FederatedSearchItem]) -> [FederatedSearchItem] {
        let name = normalizedRankingText(artist.title)
        return songs.filter { normalizedRankingText($0.displayArtist).contains(name) }
    }
}
