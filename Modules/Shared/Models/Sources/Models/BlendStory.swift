import Foundation

/// One card of the stories a service makes for a Blend playlist (Spotify's data stories).
public struct BlendStory: Sendable, Hashable, Identifiable {
    public let id: Int
    public let title: String?
    public let subtitle: String?
    public let body: String?
    public let imageURL: URL?
    /// `#RRGGBB` as the service sends it.
    public let backgroundColor: String?
    public let textColor: String?

    public init(id: Int, title: String?, subtitle: String?, body: String?, imageURL: URL?, backgroundColor: String?, textColor: String? = nil) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.imageURL = imageURL
        self.backgroundColor = backgroundColor
        self.textColor = textColor
    }
}
