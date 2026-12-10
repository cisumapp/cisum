/// Where a recap's numbers came from. The UI labels every recap with this; sources are never silently mixed.
public enum RechordsSource: String, Sendable, Equatable {
    case cisum, tunesimo, spotifyWrapped

    public var title: String {
        switch self {
        case .cisum: "From cisum"
        case .tunesimo: "From Tunesimo"
        case .spotifyWrapped: "From Spotify Wrapped"
        }
    }
}
