import Foundation
import Models
@testable import SearchCore
import Testing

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
