import Aesthetics
import SwiftUI
import Utilities

@Observable
@MainActor
public final class AppRouter: Router {
    public var onTabSwitch: ((TabItem) -> Void)?
    public var onPush: ((AppRoute) -> Void)?
    public var onPop: (() -> Void)?
    public var onPopToRoot: (() -> Void)?
    /// macOS only: shows the sign-in pages in their own window instead of pushing them.
    public var onOpenWindow: ((AppRoute) -> Void)?

    public init() {}

    public func navigate(to route: AppRoute) {
        switch route {
        case .home:
            onTabSwitch?(.home)
        case .library, .recents:
            onTabSwitch?(.library)
        case .search:
            onTabSwitch?(.search)
        case .spotifyLogin, .youtubeLogin:
            if let onOpenWindow { onOpenWindow(route) } else { onPush?(route) }
        case .profile, .settings, .plugins, .playlist, .artist, .album, .login,
             .librarySongs, .libraryAlbums, .libraryArtists, .libraryPlaylists, .libraryAlbum, .libraryArtist,
             .equalizer:
            onPush?(route)
        }
    }

    public func pop() {
        onPop?()
    }

    public func popToRoot() {
        onPopToRoot?()
    }
}
