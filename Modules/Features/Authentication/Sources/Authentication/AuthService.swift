public import ClerkKit
import Foundation
import Observation
import Utilities

@Observable
@MainActor
public final class AuthService {
    private enum Keys {
        static let guestMode = "auth.guest_mode"
    }

    public enum SignInResult {
        case success
        case accountNotFound
        case needsProfile
        case failed(String)
    }

    public private(set) var session: Session?
    public private(set) var user: User?
    public private(set) var isLoading: Bool = false
    public private(set) var error: Error?
    public private(set) var isGuestMode: Bool

    /// False until the first session check completes (after Clerk finishes loading). Used to
    /// avoid flashing the login screen before we know whether the user is signed in.
    public private(set) var hasResolvedInitialSession = false

    public var isAuthenticated: Bool {
        session != nil && user != nil
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard, checksSessionOnInit: Bool = true) {
        self.defaults = defaults
        self.isGuestMode = defaults.bool(forKey: Keys.guestMode)
        if checksSessionOnInit {
            Task {
                await checkSession()
            }
        }
    }

    public func checkSession() async {
        // Wait (bounded) for Clerk's internal load so a signed-in user isn't briefly seen as
        // logged out. ponytail: 3s cap, 50ms poll — clerk-ios 1.2.3 exposes no awaitable load().
        var waitedMs = 0
        while !Clerk.shared.isLoaded, waitedMs < 3000 {
            try? await Task.sleep(for: .milliseconds(50))
            waitedMs += 50
        }
        session = Clerk.shared.session
        user = Clerk.shared.user
        error = nil
        hasResolvedInitialSession = true
        PerfLog.debug("[AuthService] checkSession: authenticated=\(isAuthenticated), user=\(user?.id ?? "nil")")
    }

    // MARK: - Guest Mode

    public func enterGuestMode() {
        isGuestMode = true
        defaults.set(true, forKey: Keys.guestMode)
        PerfLog.debug("[AuthService] Entered guest mode")
    }

    public func exitGuestMode() {
        isGuestMode = false
        defaults.removeObject(forKey: Keys.guestMode)
        PerfLog.debug("[AuthService] Exited guest mode")
    }

    // MARK: - Sign In / Up

    public func signInWithEmailPassword(email: String, password: String) async -> SignInResult {
        isLoading = true
        defer { isLoading = false }
        PerfLog.debug("[AuthService] signIn: attempting with email=\(email)")

        do {
            _ = try await Clerk.shared.auth.signInWithPassword(identifier: email, password: password)
            session = Clerk.shared.session
            user = Clerk.shared.user
            error = nil
            PerfLog.debug("[AuthService] signIn:  success, user=\(user?.id ?? "nil")")
            return .success
        } catch {
            self.error = error
            let reflected = String(reflecting: error)
            let localized = error.localizedDescription

            if reflected.contains("form_identifier_not_found") {
                return .accountNotFound
            }
            return .failed(localized)
        }
    }

    public func signInWithApple() async -> SignInResult {
        isLoading = true
        defer { isLoading = false }
        PerfLog.debug("[AuthService] signInWithApple: attempting")

        do {
            let result = try await Clerk.shared.auth.signInWithApple()
            return handleTransferFlowResult(result)
        } catch {
            self.error = error
            PerfLog.debug("[AuthService] signInWithApple:  \(error.localizedDescription)")
            return .failed(error.localizedDescription)
        }
    }

    public func signInWithGoogle() async -> SignInResult {
        isLoading = true
        defer { isLoading = false }
        PerfLog.debug("[AuthService] signInWithGoogle: attempting")

        do {
            let result = try await Clerk.shared.auth.signInWithOAuth(provider: .google)
            return handleTransferFlowResult(result)
        } catch {
            self.error = error
            PerfLog.debug("[AuthService] signInWithGoogle:  \(error.localizedDescription)")
            return .failed(error.localizedDescription)
        }
    }

    private func handleTransferFlowResult(_ result: TransferFlowResult) -> SignInResult {
        switch result {
        case let .signIn(signIn):
            if signIn.status == .complete {
                session = Clerk.shared.session
                user = Clerk.shared.user
                error = nil
                return .success
            }
            return .failed("Sign in incomplete: \(signIn.status)")

        case let .signUp(signUp):
            if signUp.status == .complete {
                session = Clerk.shared.session
                user = Clerk.shared.user
                error = nil
                return .success
            } else if signUp.status == .missingRequirements {
                return .needsProfile
            }
            return .failed("Sign up incomplete: \(signUp.status)")
        }
    }

    public func completeOAuthSignUp(username: String, firstName: String, lastName: String) async -> SignInResult {
        isLoading = true
        defer { isLoading = false }

        do {
            guard let currentSignUp = Clerk.shared.client?.signUp else {
                return .failed(String(localized: "No active sign up found"))
            }
            let updated = try await currentSignUp.update(
                firstName: firstName.isEmpty ? nil : firstName,
                lastName: lastName.isEmpty ? nil : lastName,
                username: username
            )
            if updated.status == .complete {
                session = Clerk.shared.session
                user = Clerk.shared.user
                return .success
            }
            return .failed("Sign up incomplete: \(updated.status)")
        } catch {
            self.error = error
            return .failed(error.localizedDescription)
        }
    }

    public enum SignUpResult {
        case success
        /// Clerk emailed a code; the sign-up finishes with `verifySignUpEmail(code:)`.
        case needsEmailCode
        case failed(String)
    }

    /// Creates the account, or, after a rejected attempt (a taken or invalid username), corrects
    /// the sign-up already in progress rather than starting a second one.
    public func signUpWithEmailPassword(
        email: String, password: String, firstName: String?, lastName: String?, username: String?
    ) async -> SignUpResult {
        isLoading = true
        defer { isLoading = false }
        PerfLog.debug("[AuthService] signUp: attempting with firstName=\(firstName ?? "nil")")

        do {
            let signUp: SignUp = if let pending = Clerk.shared.client?.signUp, pending.emailAddress == email, pending.status == .missingRequirements {
                try await pending.update(password: password, firstName: firstName, lastName: lastName, username: username)
            } else {
                try await Clerk.shared.auth.signUp(
                    emailAddress: email, password: password, firstName: firstName, lastName: lastName, username: username
                )
            }
            return try await finish(signUp, sendingCode: true)
        } catch {
            self.error = error
            PerfLog.debug("[AuthService] signUp: \(String(reflecting: error))")
            return .failed(error.localizedDescription)
        }
    }

    public func verifySignUpEmail(code: String) async -> SignUpResult {
        isLoading = true
        defer { isLoading = false }
        do {
            guard let pending = Clerk.shared.client?.signUp else { return .failed(String(localized: "The sign-up expired. Start again.")) }
            return try await finish(pending.verifyEmailCode(code), sendingCode: false)
        } catch {
            self.error = error
            return .failed(error.localizedDescription)
        }
    }

    /// A sign-up that is not `complete` has no session yet: it still needs a verified email or a
    /// field the instance requires. Treating that as success is what left people on the page.
    private func finish(_ signUp: SignUp, sendingCode: Bool) async throws -> SignUpResult {
        switch signUp.status {
        case .complete:
            session = Clerk.shared.session
            user = Clerk.shared.user
            error = nil
            return .success
        case .missingRequirements where signUp.unverifiedFields.contains(.emailAddress):
            guard sendingCode else { return .failed(String(localized: "That code didn't work. Check the email and try again.")) }
            try await signUp.sendEmailCode()
            return .needsEmailCode
        default:
            let missing = signUp.missingFields.map { "\($0)" }.joined(separator: ", ")
            return .failed(missing.isEmpty ? String(localized: "Sign-up couldn't be completed.") : String(localized: "Still needed: \(missing)"))
        }
    }

    // MARK: - Account Linking

    public func connectAppleAccount() async -> Bool {
        isLoading = true
        defer { isLoading = false }
        PerfLog.debug("[AuthService] connectAppleAccount: attempting")

        do {
            guard let currentUser = Clerk.shared.user else { return false }
            _ = try await currentUser.connectAppleAccount()
            user = Clerk.shared.user
            error = nil
            PerfLog.debug("[AuthService] connectAppleAccount:  success")
            return true
        } catch {
            self.error = error
            PerfLog.debug("[AuthService] connectAppleAccount:  \(error.localizedDescription)")
            return false
        }
    }

    public func connectGoogleAccount() async -> Bool {
        isLoading = true
        defer { isLoading = false }
        PerfLog.debug("[AuthService] connectGoogleAccount: attempting")

        do {
            guard let currentUser = Clerk.shared.user else { return false }
            let account = try await currentUser.createExternalAccount(provider: .google)
            _ = try await account.reauthorize()
            user = Clerk.shared.user
            error = nil
            PerfLog.debug("[AuthService] connectGoogleAccount:  success")
            return true
        } catch {
            self.error = error
            PerfLog.debug("[AuthService] connectGoogleAccount:  \(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Sign Out

    public func signOut() async {
        PerfLog.debug("[AuthService] signOut: attempting")
        do {
            try await Clerk.shared.auth.signOut()
            session = nil
            user = nil
            error = nil
            exitGuestMode()
            PerfLog.debug("[AuthService] signOut:  success")
        } catch {
            self.error = error
            PerfLog.debug("[AuthService] signOut:  \(error.localizedDescription)")
        }
    }

    public func getSessionToken() async -> String? {
        do {
            let token = try await Clerk.shared.session?.getToken()
            PerfLog.debug("[AuthService] getSessionToken: \(token != nil ? " got token" : " nil")")
            return token
        } catch {
            self.error = error
            PerfLog.debug("[AuthService] getSessionToken:  \(error.localizedDescription)")
            return nil
        }
    }
}

public extension User {
    var fullName: String {
        let first = firstName ?? ""
        let last = lastName ?? ""
        let combined = "\(first) \(last)".trimmingCharacters(in: .whitespaces)
        return combined.isEmpty ? "Unknown" : combined
    }
}
