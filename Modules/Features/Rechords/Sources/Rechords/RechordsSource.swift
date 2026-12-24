/// Where a recap's numbers came from. The UI labels every recap with this; sources are never silently mixed.
public enum RechordsSource: String, Sendable, Equatable {
    case cisum, spotifyWrapped

    public var title: String {
        switch self {
        case .cisum: String(localized: "From cisum")
        case .spotifyWrapped: String(localized: "From Spotify Wrapped")
        }
    }
}
