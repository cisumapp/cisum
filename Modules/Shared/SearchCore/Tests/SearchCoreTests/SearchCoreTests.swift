import Foundation
import Models
@testable import SearchCore
import Testing
import YouTubeSDK

private func song(_ id: String, _ title: String, _ artist: String, music: Bool = true) -> FederatedSearchItem {
    FederatedSearchItem(
        id: id, title: title, subtitle: "\(artist) • Album", artworkURL: nil, durationSeconds: 200,
        isPlayable: true, isExplicit: false, audioQualityLabel: nil, audioCodecLabel: nil,
        payload: .youtube(YouTubeMediaRef(videoID: id, title: title, artist: artist, durationSeconds: 200, isExplicit: false, isMusic: music))
    )
}

private func artist(_ name: String) -> FederatedSearchItem {
    FederatedSearchItem(
        id: "ytm:\(name)", title: name, subtitle: "Artist", artworkURL: nil, durationSeconds: nil,
        isPlayable: false, isExplicit: false, audioQualityLabel: nil, audioCodecLabel: nil, payload: .youtubeArtist(browseID: name)
    )
}

@Test func theNamedArtistHeadsTheResults() {
    let songs = [song("a", "Anti-Hero", "Taylor Swift"), song("b", "Lavender Haze", "Taylor Swift")]
    let artists = SearchSelection.artists(query: "anti hero taylor swift", songs: songs, spotify: [], youtube: [artist("Popular Padding"), artist("Taylor Swift")])
    #expect(artists.map(\.title) == ["Taylor Swift"])
    #expect(SearchSelection.namedArtist(in: artists, query: "anti hero taylor swift")?.title == "Taylor Swift")
    #expect(SearchSelection.namedArtist(in: artists, query: "anti hero") == nil)
}

@Test func rankingKeepsOneCopyOfASong() {
    var sections = FederatedSearchSection.defaultSections
    let music = sections.firstIndex { $0.service == .youtubeMusic }!
    let video = sections.firstIndex { $0.service == .youtube }!
    sections[music].items = [song("ytm-1", "Anti-Hero", "Taylor Swift")]
    sections[video].items = [song("yt-1", "Anti-Hero", "Taylor Swift", music: false)]
    let top = SearchRanking.buildUnifiedTopResults(for: "anti hero", in: sections)
    #expect(top.count == 1)
}

private func spoken(_ title: String, _ artist: String, album: String? = nil) -> YouTubeMusicSong {
    YouTubeMusicSong(id: title + artist, title: title, artists: [artist], album: album, duration: 200, thumbnailURL: nil, videoId: title + artist, isExplicit: false)
}

@Test func siriPlaysTheOriginalUnlessAskedOtherwise() {
    let songs = [
        spoken("Perfect (Slowed + Reverb)", "Luke Muzzic"),
        spoken("Perfect", "Sing King", album: "Karaoke Hits"),
        spoken("Perfect", "Ed Sheeran", album: "Divide"),
        spoken("Perfect", "Simple Plan", album: "No Pads, No Helmets"),
    ]
    #expect(SpokenSearch.ranked(songs, query: "perfect", artist: nil).first?.artists == ["Ed Sheeran"])
    #expect(SpokenSearch.ranked(songs, query: "perfect simple plan", artist: "Simple Plan").first?.artists == ["Simple Plan"])
    #expect(SpokenSearch.ranked(songs, query: "perfect slowed", artist: nil).first?.artists == ["Luke Muzzic"])
    #expect(SpokenSearch.ranked(songs, query: "perfect", artist: nil).count == songs.count)
}
