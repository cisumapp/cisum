import Foundation
import YouTubeSDK

/// `youtube.auth.*`: YouTubeOAuthDeviceFlowView's steps for Kotlin to draw, and the signed-in
/// YouTube Music client `YouTube.shared` keeps on iOS (not usable here: it is @MainActor).
///
/// - `start`: a device code to show; `poll` (deviceCode, interval, expiresIn): waits for the user
///   to enter it, saves the token; `status`: refreshes a stored token, `{"connected": Bool}`;
///   `signOut`: forgets it.
extension Bridge {
    static func youtubeAuthCall(_ step: String, _ args: [String: String]) async throws -> String {
        switch step {
        case "start":
            let r = try await YouTubeOAuthClient().startDeviceAuth()
            return try json([
                "deviceCode": r.deviceCode, "userCode": r.userCode, "verificationUrl": r.verificationUrl,
                "expiresIn": r.expiresIn, "interval": r.interval,
            ] as [String: Any])
        case "poll":
            guard let code = args["deviceCode"], let interval = Int(args["interval"] ?? ""), let expiresIn = Int(args["expiresIn"] ?? "")
            else { throw Failure("youtube.auth.poll: needs deviceCode, interval, expiresIn") }
            // Saves the token too.
            let token = try await YouTubeOAuthClient().pollForToken(
                deviceCode: code, interval: interval, expiresAt: Date().addingTimeInterval(TimeInterval(expiresIn)))
            YouTubeSession.use(token)
            return try json(["connected": true])
        case "status":
            return try json(["connected": await YouTubeSession.refresh()])
        case "signOut":
            YouTubeOAuthClient.logout()
            YouTubeSession.use(nil)
            return try json(["connected": false])
        default:
            throw Failure("unknown method 'youtube.auth.\(step)'")
        }
    }
}

/// The YouTube Music client, rebuilt with the account's Bearer token when it changes.
///
/// ponytail: NSLock around one var. An expired token is dropped on read (an expired Bearer fails
/// requests that would work signed out) and refreshed in the background.
enum YouTubeSession {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var client = YouTubeMusicClient()
    nonisolated(unsafe) private static var expiresAt: Date?
    nonisolated(unsafe) private static var started = false

    static var music: YouTubeMusicClient {
        lock.lock(); defer { lock.unlock() }
        if !started {
            // First use: pick up a token saved in an earlier launch.
            started = true
            Task { await refresh() }
        }
        if let expiresAt, Date() >= expiresAt {
            client = YouTubeMusicClient()
            self.expiresAt = nil
            Task { await refresh() }
        }
        return client
    }

    static func use(_ token: OAuthToken?) {
        lock.lock(); defer { lock.unlock() }
        client = YouTubeMusicClient(accessToken: token?.accessToken)
        expiresAt = token?.expiresAt
    }

    /// A valid token, refreshed if it expired, now in use. False when no account is connected.
    @discardableResult
    static func refresh() async -> Bool {
        guard await YouTubeOAuthClient().getAccessToken() != nil, let token = OAuthTokenStorage.load() else {
            use(nil)
            return false
        }
        use(token)
        return true
    }
}
