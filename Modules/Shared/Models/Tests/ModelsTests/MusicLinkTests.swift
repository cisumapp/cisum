import Foundation
@testable import Models
import Testing

@Test(arguments: [
    ("https://open.spotify.com/track/4PTG3Z6ehGkBFwjybzWkR8?si=abc", MusicLink(provider: .spotify, kind: .song, id: "4PTG3Z6ehGkBFwjybzWkR8")),
    ("https://open.spotify.com/intl-de/track/4PTG3Z6ehGkBFwjybzWkR8", MusicLink(provider: .spotify, kind: .song, id: "4PTG3Z6ehGkBFwjybzWkR8")),
    ("spotify:playlist:37i9dQ", MusicLink(provider: .spotify, kind: .playlist, id: "37i9dQ")),
    ("Listen to this! https://youtu.be/dQw4w9WgXcQ?si=x", MusicLink(provider: .youtube, kind: .song, id: "dQw4w9WgXcQ")),
    ("https://m.youtube.com/watch?v=dQw4w9WgXcQ&list=PL1", MusicLink(provider: .youtube, kind: .song, id: "dQw4w9WgXcQ")),
    ("https://music.youtube.com/playlist?list=OLAK5uy_abc", MusicLink(provider: .youtubeMusic, kind: .playlist, id: "OLAK5uy_abc")),
    ("https://music.apple.com/in/album/x/1440935467?i=1440935808", MusicLink(provider: .appleMusic, kind: .song, id: "1440935808", storefront: "in")),
    ("https://music.apple.com/us/album/1989/1440935467", MusicLink(provider: .appleMusic, kind: .album, id: "1440935467")),
    ("https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb", MusicLink(provider: .appleMusic, kind: .playlist, id: "pl.f4d106fed2bd41149aaacabb233eb5eb")),
    ("cisum://open?url=https%3A%2F%2Fyoutu.be%2FdQw4w9WgXcQ", MusicLink(provider: .youtube, kind: .song, id: "dQw4w9WgXcQ")),
])
func musicLinksParse(text: String, expected: MusicLink) throws {
    #expect(try MusicLink.parse(#require(MusicLink.url(in: text))) == expected)
    #expect(MusicLink.opens(text))
}

@Test(arguments: [
    "anti hero taylor swift", "https://example.com/track/1", "https://open.spotify.com/artist/1",
    "https://music.apple.com/us/album/x/..%2F..%2Fme", "https://youtube.com/@someone",
])
func otherTextIsNotAMusicLink(text: String) {
    #expect(!MusicLink.opens(text))
}
