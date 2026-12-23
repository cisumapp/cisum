//
//  SpokenSearch.swift
//  SearchCore
//
//  Picking one song for "play X": a voice request gets the first result, with no list to choose from.
//

import Models
import PlaybackCore
import Utilities
import YouTubeSDK

public enum SpokenSearch {
    /// The service's order, with what the listener did not ask for moved behind the rest: another
    /// artist's song when they named one, then covers, karaoke, slowed, live and remixed versions,
    /// then fan uploads. Nothing is dropped, so a song that only exists as a remix still plays.
    public static func ranked(_ songs: [YouTubeMusicSong], query: String, artist: String?) -> [YouTubeMusicSong] {
        let asked = VariantDetector.detect(in: query)
        let artist = tokenSet(from: artist ?? "")
        func faults(_ song: YouTubeMusicSong) -> Int {
            // Karaoke and cover albums keep the plain title and say so in the album or artist.
            let label = [song.title, song.album ?? "", song.artistsDisplay].joined(separator: " ")
            var faults = 0
            if !artist.isEmpty, share(of: artist, foundIn: tokenSet(from: song.artistsDisplay)) < 0.5 { faults += 4 }
            if !VariantDetector.isAcceptable(candidateTitle: label, queryVariants: asked) { faults += 2 }
            if song.videoType == .userUpload { faults += 1 }
            return faults
        }
        return songs.enumerated()
            .sorted { (faults($0.element), $0.offset) < (faults($1.element), $1.offset) }
            .map(\.element)
    }
}
