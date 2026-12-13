#if canImport(SwiftUI)
import SwiftUI

@MainActor
public enum AppRoute: Hashable {
    case home
    case profile
    case settings
    case plugins
    case search
    case library
    case recents
    case playlist(id: String)
    case artist(id: String)
    case album(id: String)
    /// One of the Library's own pages, e.g. from the macOS sidebar.
    case librarySongs
    case libraryAlbums
    case libraryArtists
    case libraryPlaylists
    /// An album or artist built from the user's own songs, not the catalog's.
    case libraryAlbum(id: String)
    case libraryArtist(id: String)
    case equalizer
    case login
    case spotifyLogin
    case youtubeLogin
}

@MainActor
public protocol Router: AnyObject {
    func navigate(to route: AppRoute)
    func pop()
    /// Clears the selected tab's stack back to its root.
    func popToRoot()
}

@MainActor
public final class EmptyRouter: Router {
    public init() {}
    public func navigate(to _: AppRoute) {}
    public func pop() {}
    public func popToRoot() {}
}

private struct RouterKey: @preconcurrency EnvironmentKey {
    @MainActor static let defaultValue: Router = EmptyRouter()
}

public extension EnvironmentValues {
    var router: Router {
        get { self[RouterKey.self] }
        set { self[RouterKey.self] = newValue }
    }
}

public extension View {
    @MainActor
    func usingRouter(_ router: Router = EmptyRouter()) -> some View {
        environment(\.router, router)
    }
}

private struct DismissLoginWindowKey: EnvironmentKey {
    static let defaultValue: (@MainActor () -> Void)? = nil
}

public extension EnvironmentValues {
    /// Set when a login page is shown in its own macOS window; closes that window. `nil` on iOS,
    /// where the login page is pushed onto the navigation stack and `dismiss` is enough.
    var dismissLoginWindow: (@MainActor () -> Void)? {
        get { self[DismissLoginWindowKey.self] }
        set { self[DismissLoginWindowKey.self] = newValue }
    }
}

public extension Notification.Name {
    /// Posted after the YouTube sign-in finishes, so pages showing its state can re-read it.
    static let youtubeSessionChanged = Notification.Name("cisum.youtubeSessionChanged")
}
#endif
