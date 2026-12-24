import Foundation
import Observation
import Security
import Utilities
import WebKit

#if canImport(SpotifySDK)
import SpotifySDK
#endif

#if canImport(SpotifySDK)
public actor SpotifyKeychainTokenStore: SpotifyTokenStore {
    private struct StoredTokens: Codable {
        let accessTokenValue: String
        let accessTokenType: String
        let accessTokenExpiresAt: Date

        let clientTokenValue: String?
        let clientTokenExpiresAt: Date?

        let refreshToken: String?
        let scope: [String]
        let clientID: String?
        let spotifyWebPlayerCookie: String?
        // Optional so previously-stored blobs (without these keys) still decode.
        let spDcCookie: String?
        let spKeyCookie: String?
        let isAnonymous: Bool

        init(tokens: SpotifySessionTokens) {
            self.accessTokenValue = tokens.accessToken.value
            self.accessTokenType = tokens.accessToken.tokenType
            self.accessTokenExpiresAt = tokens.accessToken.expiresAt
            self.clientTokenValue = tokens.clientToken?.value
            self.clientTokenExpiresAt = tokens.clientToken?.expiresAt
            self.refreshToken = tokens.refreshToken
            self.scope = Array(tokens.scope).sorted()
            self.clientID = tokens.clientID
            self.spotifyWebPlayerCookie = tokens.spotifyWebPlayerCookie
            self.spDcCookie = tokens.spDcCookie
            self.spKeyCookie = tokens.spKeyCookie
            self.isAnonymous = tokens.isAnonymous
        }

        func asDomainTokens() -> SpotifySessionTokens {
            SpotifySessionTokens(
                accessToken: SpotifyAccessToken(
                    value: accessTokenValue,
                    tokenType: accessTokenType,
                    expiresAt: accessTokenExpiresAt
                ),
                clientToken: clientTokenValue.map {
                    SpotifyClientToken(value: $0, expiresAt: clientTokenExpiresAt)
                },
                refreshToken: refreshToken,
                scope: Set(scope),
                clientID: clientID,
                spotifyWebPlayerCookie: spotifyWebPlayerCookie,
                spDcCookie: spDcCookie,
                spKeyCookie: spKeyCookie,
                isAnonymous: isAnonymous
            )
        }
    }

    public enum StoreError: LocalizedError {
        case invalidData

        public var errorDescription: String? {
            switch self {
            case .invalidData:
                String(localized: "Unable to decode Spotify session tokens from secure storage.")
            }
        }
    }

    private let service = "cisum.spotify.session"
    private let account: String

    public init(account: String = "authenticated.tokens.v1") {
        self.account = account
    }

    public func loadTokens() async throws -> SpotifySessionTokens? {
        guard let data = try readData() else {
            return nil
        }

        guard let payload = try? JSONDecoder().decode(StoredTokens.self, from: data) else {
            throw StoreError.invalidData
        }

        return payload.asDomainTokens()
    }

    public func saveTokens(_ tokens: SpotifySessionTokens) async throws {
        let payload = StoredTokens(tokens: tokens)
        let data = try JSONEncoder().encode(payload)
        try writeData(data)
    }

    public func clearTokens() async throws {
        try deleteData()
    }

    private func readData() throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound {
            return nil
        }

        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }

        return result as? Data
    }

    private func writeData(_ data: Data) throws {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }

        if updateStatus != errSecItemNotFound {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(updateStatus))
        }

        var insertQuery = baseQuery
        for (key, value) in attributes {
            insertQuery[key] = value
        }

        let insertStatus = SecItemAdd(insertQuery as CFDictionary, nil)
        guard insertStatus == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(insertStatus))
        }
    }

    private func deleteData() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
}

@Observable
@MainActor
public final class SpotifySessionCoordinator {
    public static let shared = SpotifySessionCoordinator()

    public private(set) var session: SpotifyOAuthSession?
    public private(set) var sdk: SpotifySDK?
    public private(set) var accountProfile: SpotifyAccountProfile?

    // Dedicated fallback session for anonymous search when authenticated
    public private(set) var anonymousFallbackSession: SpotifyOAuthSession?
    public private(set) var anonymousFallbackSdk: SpotifySDK?

    /// Maintain references to both stores so we can check if they exist independently
    private let authenticatedTokenStore = SpotifyKeychainTokenStore(
        account: "authenticated.tokens.v1"
    )
    private let anonymousTokenStore = SpotifyKeychainTokenStore(account: "anonymous.tokens.v1")

    public private(set) var cacheDelegate: (any SpotifyCacheDelegate)?

    public var isPresentingExtractor = false
    public private(set) var pendingMode: SpotifyAuthMode = .anonymous
    public private(set) var isRestoringSession: Bool = false
    public private(set) var didAttemptRestore: Bool = false
    public private(set) var lastErrorMessage: String?
    public private(set) var sessionRevision = UUID()

    /// True when an authenticated session can't be revalidated (sp_dc dead / silent recovery failed).
    /// Drives the subtle "Reconnect Spotify" affordance — never a disruptive popup.
    public private(set) var needsReconnect = false

    /// Single "Anonymous Spotify Mode" switch (shared with search's catalog-tier routing).
    /// ON  → search uses the anonymous token AND, when signed out, the app stays anonymous.
    /// OFF → search uses the account token AND, when signed out, login is auto-retried.
    private var anonymousModeEnabled: Bool {
        StreamingProviderSettings.shared.spotifyPreferAnonymousFallback
    }

    public init() {}

    public func setCacheDelegate(_ delegate: any SpotifyCacheDelegate) {
        cacheDelegate = delegate
        if let session, sdk != nil {
            let activeTokenStore =
                session.mode == .authenticated ? authenticatedTokenStore : anonymousTokenStore
            sdk = SpotifySDK(
                session: session, tokenStore: activeTokenStore, cacheDelegate: delegate
            )
        }
        if let fallbackSession = anonymousFallbackSession {
            anonymousFallbackSdk = SpotifySDK(
                session: fallbackSession, tokenStore: anonymousTokenStore,
                cacheDelegate: delegate
            )
        }
    }

    public var isAuthenticated: Bool {
        session?.isAuthenticated == true
    }

    /// True if a session exists, even if the token is temporarily expired (pending refresh).
    /// Use this for UI that should show "Connected" while a silent refresh is in progress.
    public var hasSession: Bool {
        session?.tokens != nil
    }

    public var sessionStatusLabel: String {
        if session?.tokens?.isAnonymous == true {
            return String(localized: "Anonymous")
        }

        if accountProfile != nil {
            return String(localized: "Connected")
        }

        if isAuthenticated {
            return String(localized: "Connected")
        }

        if isRestoringSession {
            return String(localized: "Restoring")
        }

        return String(localized: "Not Connected")
    }

    public var accountDescriptor: String {
        if let profile = accountProfile {
            return profile.displayName
        }

        guard let tokens = session?.tokens else {
            return String(localized: "No active Spotify session.")
        }

        if tokens.isAnonymous {
            return String(localized: "Anonymous guest session")
        }

        return String(localized: "Personal account connected")
    }

    public func restoreSessionIfNeeded() async {
        guard !didAttemptRestore else {
            return
        }

        didAttemptRestore = true
        isRestoringSession = true
        defer { isRestoringSession = false }

        // Always keep an anonymous catalog SDK ready — search/metadata must work signed in or out.
        let fallbackSession = SpotifyOAuthSession(mode: .anonymous, tokenStore: anonymousTokenStore)
        anonymousFallbackSession = fallbackSession
        anonymousFallbackSdk = SpotifySDK(
            session: fallbackSession, tokenStore: anonymousTokenStore, cacheDelegate: cacheDelegate
        )
        await fallbackSession.restoreFromCache()

        // Authenticated session for library / imports / profile, only if the user has logged in.
        if await (try? authenticatedTokenStore.loadTokens()) != nil {
            let restoredSession = SpotifyOAuthSession(mode: .authenticated, tokenStore: authenticatedTokenStore)
            session = restoredSession
            sdk = SpotifySDK(
                session: restoredSession, tokenStore: authenticatedTokenStore, cacheDelegate: cacheDelegate
            )
            await restoredSession.restoreFromCache()
            await refreshAccountProfile()
        }
    }

    public func beginSession(mode: SpotifyAuthMode) {
        lastErrorMessage = nil
        pendingMode = mode
        accountProfile = nil

        let previousSession = session
        let activeTokenStore =
            mode == .authenticated ? authenticatedTokenStore : anonymousTokenStore
        let newSession = SpotifyOAuthSession(mode: mode, tokenStore: activeTokenStore)
        session = newSession
        sdk = nil

        if mode == .authenticated {
            let fallbackSession = SpotifyOAuthSession(
                mode: .anonymous, tokenStore: anonymousTokenStore
            )
            anonymousFallbackSession = fallbackSession
            anonymousFallbackSdk = SpotifySDK(
                session: fallbackSession, tokenStore: anonymousTokenStore,
                cacheDelegate: cacheDelegate
            )
            Task { await fallbackSession.restoreFromCache() }
        } else {
            anonymousFallbackSession = nil
            anonymousFallbackSdk = nil
        }

        isPresentingExtractor = true
        newSession.beginExtraction()

        Task {
            await previousSession?.signOut()
        }
    }

    public func completeSession(tokens: SpotifySessionTokens) {
        PerfLog.debug(" [SpotifySessionCoordinator] completeSession. tokens.isAnonymous: \(tokens.isAnonymous), pendingMode: \(pendingMode)")
        guard let session else { return }
        lastErrorMessage = nil

        // Update the session with new tokens (this might be a partial update)
        session.handleExtractedTokens(tokens)

        let activeTokenStore =
            session.mode == .authenticated ? authenticatedTokenStore : anonymousTokenStore

        // Re-initialize the SDK with the updated session if needed
        if sdk == nil {
            sdk = SpotifySDK(
                session: session, tokenStore: activeTokenStore, cacheDelegate: cacheDelegate
            )
        }

        Task {
            await self.refreshAccountProfile()
        }

        // Non-eager dismissal:
        // For authenticated mode, we wait for both tokens to ensure Pathfinder (search) works immediately.
        // For anonymous mode, accessToken is usually enough to start, but we still prefer having both.
        let hasBoth =
            !tokens.accessToken.value.isEmpty && (tokens.clientToken?.value.count ?? 0) > 0

        if hasBoth || tokens.isAnonymous {
            // Give it a tiny bit of time to settle if we just got the second token
            Task {
                try? await Task.sleep(nanoseconds: 500_000_000)
                await MainActor.run {
                    self.isPresentingExtractor = false
                    self.sessionRevision = UUID()
                }
            }
        }
    }

    public func cancelSessionSetup() {
        let pendingSession = session
        session = nil
        sdk = nil
        accountProfile = nil
        isPresentingExtractor = false
        Task {
            await pendingSession?.signOut()
        }
    }

    /// The track's Canvas video, for animated artwork; `nil` when signed out or it has none.
    /// Without a Spotify ID (the song came from YouTube or Apple) the track is found by name.
    public func canvasURL(trackID: String?, title: String, artist: String) async -> URL? {
        guard let sdk else {
            PerfLog.info("Canvas: no Spotify session")
            return nil
        }
        do {
            var trackID = trackID
            if trackID == nil {
                trackID = try await spotifyTrackID(title: title, artist: artist, in: sdk)
            }
            guard let trackID else {
                PerfLog.info("Canvas: '\(title)' not found on Spotify")
                return nil
            }
            let url = try await sdk.pathfinder.canvasURL(trackID: trackID)
            PerfLog.info("Canvas: \(trackID) → \(url?.absoluteString ?? "none")")
            return url
        } catch {
            PerfLog.error("Canvas: '\(title)' failed: \(error)")
            return nil
        }
    }

    /// The Spotify track with this title by this artist: the first search hit whose title starts
    /// the same and shares an artist, so a cover or a remix is not taken for the song.
    private func spotifyTrackID(title: String, artist: String, in sdk: SpotifySDK) async throws -> String? {
        let tracks = try await sdk.search.search("\(title) \(artist)", limit: 5).tracks?.items ?? []
        let wantedTitle = title.lowercased().prefix(while: { $0 != "(" && $0 != "-" }).trimmingCharacters(in: .whitespaces)
        let wantedArtist = artist.lowercased()
        return tracks.first { track in
            track.name.lowercased().hasPrefix(wantedTitle)
                && track.artists.contains { wantedArtist.contains($0.name.lowercased()) }
        }?.id
    }

    /// Spotify's answer to a search, as plain data for matching a cover to a song. Anonymous: it
    /// works signed out and never spends the account's token.
    public func coverCandidates(query: String) async -> [(title: String, artists: [String], cover: URL?)] {
        let client = anonymousFallbackSdk ?? SpotifySDK(mode: .anonymous)
        guard let tracks = try? await client.search.search(query, limit: 5).tracks?.items else { return [] }
        return tracks.map { track in
            // The largest picture, 640² for cover art.
            let cover = track.album?.images.max { ($0.width ?? 0) < ($1.width ?? 0) }?.url
            return (track.name, track.artists.map(\.name), cover)
        }
    }

    public func signOut() async {
        lastErrorMessage = nil
        let currentSession = session
        session = nil
        sdk = nil
        accountProfile = nil
        isPresentingExtractor = false
        await currentSession?.signOut()

        let currentFallback = anonymousFallbackSession
        anonymousFallbackSession = nil
        anonymousFallbackSdk = nil
        await currentFallback?.signOut()

        // Also wipe the isolated anonymous WebKit data store to ensure no accidental auth leaks
        await MainActor.run {
            if #available(iOS 17.0, macOS 14.0, *) {
                let store = WKWebsiteDataStore(
                    forIdentifier: UUID(uuidString: "5AF3D87F-646C-49D6-9C49-E8D56A496E37")!
                )
                store.removeData(
                    ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                    modifiedSince: Date.distantPast, completionHandler: {}
                )
            }
        }
    }

    public func refreshAccountProfile() async {
        guard let sdk else {
            accountProfile = nil
            return
        }

        PerfLog.debug(
            " [SpotifySessionCoordinator] refreshAccountProfile called. tokens.isAnonymous: \(String(describing: session?.tokens?.isAnonymous))"
        )

        guard session?.tokens?.isAnonymous == false else {
            PerfLog.debug(
                " [SpotifySessionCoordinator] Bailing out of profile fetch because tokens are marked anonymous."
            )
            accountProfile = nil
            // Authenticated session that resolved to anonymous = sp_dc dead. Only nag if the user
            // hasn't opted to prefer anonymous mode.
            needsReconnect = session?.mode == .authenticated && !anonymousModeEnabled
            return
        }

        do {
            accountProfile = try await sdk.account.profileAttributes()
            needsReconnect = false
            PerfLog.debug(
                " [SpotifySessionCoordinator] Successfully fetched profile: \(accountProfile?.displayName ?? "nil")"
            )
        } catch {
            PerfLog.debug(" [SpotifySessionCoordinator] Failed to fetch account profile: \(error)")
            accountProfile = nil
            needsReconnect = session?.mode == .authenticated && !anonymousModeEnabled
        }
    }

    /// Refresh the active + anonymous sessions headlessly. Called hourly, on foreground, and from
    /// the background refresh task. Best-effort — never throws.
    public func refreshActiveSessions() async {
        PerfLog.info(" [SpotifySessionCoordinator] refreshActiveSessions")
        if let session {
            _ = try? await session.validTokens()
        }
        if let anonymousFallbackSession {
            _ = try? await anonymousFallbackSession.validTokens()
        }
        await refreshAccountProfile()
    }
}
#else
@Observable
@MainActor
public final class SpotifySessionCoordinator {
    public static let shared = SpotifySessionCoordinator()

    public private(set) var isAuthenticated: Bool = false
    public private(set) var sessionStatusLabel: String = String(localized: "Unavailable")
    public private(set) var accountDescriptor: String =
        "SpotifySDK is not linked to this target."
    public private(set) var accountProfile: Any?

    public init() {}

    public func restoreSessionIfNeeded() async {}
    public func signOut() async {}
    public func canvasURL(trackID _: String?, title _: String, artist _: String) async -> URL? { nil }
    public func coverCandidates(query _: String) async -> [(title: String, artists: [String], cover: URL?)] { [] }
}
#endif
