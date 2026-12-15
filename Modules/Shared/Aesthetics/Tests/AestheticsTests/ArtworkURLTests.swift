@testable import Aesthetics
import Foundation
import Testing

@Test func spotifyUpgradesToLargestAndKeepsHash() throws {
    let low = try #require(URL(string: "https://i.scdn.co/image/ab67616d00001e02abc123def456abc123def4560"))
    let best = try #require(ArtworkURL.best(from: low)?.absoluteString)
    #expect(best.contains("ab67616d0000b273")) // 640² size code
    #expect(best.hasSuffix("abc123def456abc123def4560")) // unique hash untouched
}

@Test func iTunesUpgradesTo1000() throws {
    let low = try #require(URL(string: "https://is1-ssl.mzstatic.com/image/thumb/xyz/100x100bb.jpg"))
    #expect(try #require(ArtworkURL.best(from: low)?.absoluteString.contains("1000x1000bb.jpg")))
}

@Test func youTubeMusicUpgradesTo1000() throws {
    let low = try #require(URL(string: "https://lh3.googleusercontent.com/abc=w120-h120"))
    #expect(try #require(ArtworkURL.best(from: low)?.absoluteString.contains("w1000-h1000")))
}

@Test func rowSizedArtworkRequestsASmallImage() throws {
    let yt = try #require(URL(string: "https://lh3.googleusercontent.com/abc=w120-h120"))
    #expect(try #require(ArtworkURL.best(from: yt, pixels: 168)?.absoluteString.hasSuffix("w180-h180")))
    let spotify = try #require(URL(string: "https://i.scdn.co/image/ab67616d0000b273abc123def456abc123def4560"))
    #expect(try #require(ArtworkURL.best(from: spotify, pixels: 168)?.absoluteString.contains("ab67616d00001e02")))
    let apple = try #require(URL(string: "https://is1-ssl.mzstatic.com/image/thumb/xyz/100x100bb.jpg"))
    #expect(try #require(ArtworkURL.best(from: apple, pixels: 400)?.absoluteString.contains("544x544bb.jpg")))
}
