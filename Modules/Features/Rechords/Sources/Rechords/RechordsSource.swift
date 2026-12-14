/// Where a recap's numbers came from. The UI labels every recap with this; sources are never silently mixed.
public enum RechordsSource: String, Sendable, Equatable {
    case cisum, spotifyWrapped

    public var title: String {
        switch self {
        case .cisum: "From cisum"
        case .spotifyWrapped: "From Spotify Wrapped"
        }
    }
}
