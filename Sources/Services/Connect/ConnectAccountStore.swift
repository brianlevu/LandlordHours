import AuthenticationServices
import Foundation
import GoogleSignIn
import SwiftUI
import UIKit
import UserNotifications

// MARK: - The optional Dormer account behind "AI assistants" (spec §3.3, §3.5, §6.4, §6.5)
//
// Sign-in is optional: with no account the app behaves exactly as before. Signing in with Google
// or Apple gives this device a session; the household's record-set key ties every device on one
// iCloud account to one Dormer account. The server never sees a Google or Apple token except the
// one-time identity token (and, on delete, a fresh Apple code it revokes at once).

@MainActor
final class ConnectAccountStore: ObservableObject {
    static let shared = ConnectAccountStore()

    enum Phase: Equatable {
        case signedOut
        case signingIn(ConnectProvider)
        case signedIn
    }

    @Published private(set) var phase: Phase = .signedOut
    @Published private(set) var account: ConnectAccountView?
    @Published private(set) var connections: [ConnectConnection] = []
    @Published private(set) var connectionsLoaded = false
    /// A short, plain message for the last failure (already in the user's words), or nil.
    @Published var problem: String?

    let environment: ConnectEnvironment
    private var api: ConnectAPI
    private var session: ConnectSession?
    private var refreshTask: Task<ConnectSession, Error>?
    /// The APNs token this device registered, hex. Sent after sign-in and whenever it changes.
    private(set) var pushToken: String?
    private let defaults: UserDefaults
    /// False only in tests: the session is never written to the Keychain.
    private var persists = true

    /// Tests: a signed-in store on a stubbed network that never touches the Keychain.
    init(testing environment: ConnectEnvironment, defaults: UserDefaults, urlSession: URLSession, session: ConnectSession?) {
        self.environment = environment
        self.api = ConnectAPI(environment: environment, session: urlSession)
        self.defaults = defaults
        self.persists = false
        self.session = session
        self.phase = session == nil ? .signedOut : .signedIn
    }

    init(environment: ConnectEnvironment = .current, defaults: UserDefaults = .standard) {
        self.environment = environment
        self.api = ConnectAPI(environment: environment)
        self.defaults = defaults
        self.session = ConnectSessionStore.load(environment)
        self.account = Self.loadAccount(defaults, environment)
        self.phase = session == nil ? .signedOut : .signedIn
        self.pushToken = defaults.string(forKey: "connect.pushToken")
        #if DEBUG
        DebugConnectFixtures.apply(to: self)
        #endif
    }

    var isSignedIn: Bool { phase == .signedIn }

    /// "Signed in with Google · name@gmail.com" style facts for the Settings row.
    var loginSummary: (provider: ConnectProvider, email: String?)? {
        guard let provider = session?.provider ?? account?.logins.first.flatMap({ ConnectProvider(rawValue: $0.provider) }) else { return nil }
        let email = account?.logins.first(where: { $0.provider == provider.rawValue })?.email
        return (provider, email)
    }

    // MARK: Sign in

    func signInWithGoogle() async {
        guard phase != .signingIn(.google) else { return }
        problem = nil
        phase = .signingIn(.google)
        do {
            let nonce = ConnectIdentity.newNonce()
            let idToken = try await GoogleSignInFlow.idToken(environment: environment, nonce: nonce)
            try await completeSignIn(provider: .google, idToken: idToken, nonce: nonce)
        } catch {
            finishFailedSignIn(error)
        }
    }

    func signInWithApple() async {
        guard phase != .signingIn(.apple) else { return }
        problem = nil
        phase = .signingIn(.apple)
        do {
            let nonce = ConnectIdentity.newNonce()
            let result = try await AppleSignInFlow.run(nonceHash: ConnectIdentity.appleNonceHash(nonce))
            try await completeSignIn(provider: .apple, idToken: result.idToken, nonce: nonce)
        } catch {
            finishFailedSignIn(error)
        }
    }

    private func completeSignIn(provider: ConnectProvider, idToken: String, nonce: String) async throws {
        let recordSetKey = await ConnectIdentity.recordSetKeyForSignIn()
        let body = SignInBody(idToken: idToken, nonce: nonce, deviceId: ConnectIdentity.deviceId.uuidString.lowercased(),
                              recordSetKey: recordSetKey, appVersion: Self.appVersion)
        let result: ConnectSignInResult
        do {
            result = try await api.send("POST", "/v1/auth/\(provider.rawValue)", body: body)
        } catch let error as ConnectAPIError where error.code == "different_records" {
            // iCloud may have delivered the household's key since: the next try uses it.
            _ = ConnectIdentity.adoptICloudKey(sent: recordSetKey)
            throw error
        }
        let session = ConnectSession(accessToken: result.accessToken, refreshToken: result.refreshToken,
                                     accessExpiresAt: Date().addingTimeInterval(result.expiresIn),
                                     signedInAt: Date(), provider: provider)
        store(session)
        setAccount(result.account)
        ConnectIdentity.publishRecordSetKey(recordSetKey)
        phase = .signedIn
        Analytics.assistantSignedIn(provider: provider.rawValue, created: result.created)
        await afterSignIn()
    }

    private func finishFailedSignIn(_ error: Error) {
        phase = session == nil ? .signedOut : .signedIn
        if let cancelled = error as? SignInCancelled, cancelled == .cancelled { return }
        problem = ConnectCopy.problem(for: error)
    }

    /// Runs after any sign-in: register for pushes, collect waiting items, send totals.
    private func afterSignIn() async {
        // Ask once, so an activity from an assistant can say it arrived. A "no" changes nothing else.
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        UIApplication.shared.registerForRemoteNotifications()
        await registerPushTokenIfNeeded(force: true)
        await refreshConnections()
        await AgentInboxCollector.shared.collect(reason: "sign-in")
        await ConnectSummaryPusher.shared.push(reason: "sign-in")
    }

    // MARK: Session

    /// A valid access token, refreshing once when it is old. Throws `.signedOut` when the server no
    /// longer knows the session (the device is then signed out locally).
    func accessToken() async throws -> String {
        guard let current = session else { throw ConnectAPIError.signedOut }
        if current.accessIsFresh { return current.accessToken }
        return try await refreshed().accessToken
    }

    /// Refresh tokens rotate with no grace window: a refresh token used twice ends the session. So
    /// one refresh runs at a time, every caller shares its result, iOS is asked for time so the new
    /// tokens are saved before a suspend, and a sign-out during the call is never undone.
    private func refreshed() async throws -> ConnectSession {
        guard let current = session else { throw ConnectAPIError.signedOut }
        // Joiners get the same settled result as the starter, checked against the session in place now.
        if let refreshTask { return try await refreshTask.value }
        let api = self.api
        let background = UIApplication.shared.beginBackgroundTask(withName: "dormer.refresh")
        defer { if background != .invalid { UIApplication.shared.endBackgroundTask(background) } }
        let task = Task { @MainActor () throws -> ConnectSession in
            do {
                let tokens: ConnectTokens = try await api.send("POST", "/v1/auth/refresh", body: RefreshBody(refreshToken: current.refreshToken))
                return try self.settle(refreshed: current) {
                    var next = current
                    next.accessToken = tokens.accessToken
                    next.refreshToken = tokens.refreshToken
                    next.accessExpiresAt = Date().addingTimeInterval(tokens.expiresIn)
                    self.store(next)
                    return next
                }
            } catch let error as ConnectAPIError where error.isUnauthorized || error.code == "invalid_token" {
                return try self.settle(refreshed: current) {
                    self.signOutLocally()
                    throw ConnectAPIError.signedOut
                }
            }
        }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    /// Applies a refresh outcome only to the session that was refreshed. Signed out meanwhile: the
    /// caller is signed out. Signed in again meanwhile: the newer session is kept and returned.
    private func settle(refreshed: ConnectSession, _ apply: () throws -> ConnectSession) throws -> ConnectSession {
        guard let now = session else { throw ConnectAPIError.signedOut }
        guard now.refreshToken == refreshed.refreshToken else { return now }
        return try apply()
    }

    /// One authorized call. A 401 refreshes once and retries; a second 401 signs out locally.
    func authorized<T: Decodable>(_ method: String, _ path: String, body: (any Encodable)? = nil,
                                  query: [URLQueryItem] = [], as type: T.Type = T.self) async throws -> T {
        #if DEBUG
        if isFixture { throw ConnectAPIError.offline }
        #endif
        let token = try await accessToken()
        do {
            return try await api.send(method, path, bearer: token, body: body, query: query)
        } catch let error as ConnectAPIError where error.isUnauthorized {
            let fresh = try await refreshed()
            return try await api.send(method, path, bearer: fresh.accessToken, body: body, query: query)
        }
    }

    private func store(_ session: ConnectSession?) {
        self.session = session
        if persists { ConnectSessionStore.save(session, environment) }
    }

    private func setAccount(_ account: ConnectAccountView?) {
        self.account = account
        let data = account.flatMap { try? JSONEncoder().encode($0) }
        defaults.set(data, forKey: "connect.account.\(environment.rawValue)")
    }

    private static func loadAccount(_ defaults: UserDefaults, _ env: ConnectEnvironment) -> ConnectAccountView? {
        defaults.data(forKey: "connect.account.\(env.rawValue)").flatMap { try? JSONDecoder().decode(ConnectAccountView.self, from: $0) }
    }

    private func signOutLocally() {
        store(nil)
        setAccount(nil)
        connections = []
        connectionsLoaded = false
        phase = .signedOut
        AgentInboxCollector.shared.resetCursor()
    }

    // MARK: Push

    /// APNs handed the app a token (AppDelegate). Saved, then sent when signed in.
    func didRegisterPushToken(_ deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        guard hex != pushToken else { return }
        pushToken = hex
        defaults.set(hex, forKey: "connect.pushToken")
        defaults.set(false, forKey: sentPushKey)
        Task { await registerPushTokenIfNeeded(force: false) }
    }

    private var sentPushKey: String { "connect.pushToken.sent.\(environment.rawValue)" }

    func registerPushTokenIfNeeded(force: Bool) async {
        guard isSignedIn, let pushToken else { return }
        if !force && defaults.bool(forKey: sentPushKey) { return }
        do {
            let _: ConnectIgnored = try await authorized("PUT", "/v1/app/devices/push-token",
                                                         body: PushTokenBody(pushToken: pushToken, environment: ConnectEnvironment.pushEnvironment))
            defaults.set(true, forKey: sentPushKey)
        } catch {
            connectLogger.info("Push token not saved yet")
        }
    }

    // MARK: Connections (connected AIs)

    func refreshConnections() async {
        guard isSignedIn else { return }
        #if DEBUG
        if isFixture { return }
        #endif
        struct List: Decodable { var connections: [ConnectConnection] }
        do {
            let list: List = try await authorized("GET", "/v1/app/connections")
            connections = list.connections.sorted { ($0.lastUsedAt ?? $0.connectedAt) > ($1.lastUsedAt ?? $1.connectedAt) }
            connectionsLoaded = true
        } catch {
            if (error as? ConnectAPIError) != .signedOut { problem = ConnectCopy.problem(for: error) }
        }
    }

    /// Revokes one assistant's access and deletes its items not yet confirmed (spec §4.3).
    func disconnect(_ connection: ConnectConnection) async -> Bool {
        do {
            let _: ConnectIgnored = try await authorized("DELETE", "/v1/app/connections/\(connection.id)")
            connections.removeAll { $0.id == connection.id }
            Analytics.assistantDisconnected()
            await AgentInboxCollector.shared.collect(reason: "disconnect")
            return true
        } catch {
            problem = ConnectCopy.problem(for: error)
            return false
        }
    }

    // MARK: Sign out and delete

    /// Ends this device's session. Records and Inbox items stay on the phone (spec §3.3).
    func signOut() async {
        if isSignedIn {
            do { let _: ConnectIgnored = try await authorized("POST", "/v1/auth/signout") } catch {}
        }
        if session?.provider == .google { GIDSignIn.sharedInstance.signOut() }
        signOutLocally()
    }

    /// Deletes the Dormer account (spec §6.5). The server needs a sign-in on this device in the last
    /// 10 minutes, and an Apple login needs a fresh Apple code it revokes first; both come from one
    /// fresh sign-in with the same provider. Cancelling that sign-in deletes nothing.
    func deleteAccount() async -> Bool {
        guard let provider = session?.provider else { return false }
        problem = nil
        do {
            var appleCode: String?
            let needsApple = account?.logins.contains { $0.provider == "apple" } ?? (provider == .apple)
            if provider == .apple || needsApple {
                let nonce = ConnectIdentity.newNonce()
                let result = try await AppleSignInFlow.run(nonceHash: ConnectIdentity.appleNonceHash(nonce))
                appleCode = result.authorizationCode
                if !(session?.isRecentSignIn ?? false) {
                    try await completeSignIn(provider: .apple, idToken: result.idToken, nonce: nonce)
                }
            } else if !(session?.isRecentSignIn ?? false) {
                let nonce = ConnectIdentity.newNonce()
                let idToken = try await GoogleSignInFlow.idToken(environment: environment, nonce: nonce)
                try await completeSignIn(provider: .google, idToken: idToken, nonce: nonce)
            }
            let _: ConnectIgnored = try await authorized("DELETE", "/v1/app/account",
                                                         body: DeleteAccountBody(appleAuthorizationCode: appleCode))
            if provider == .google || account?.logins.contains(where: { $0.provider == "google" }) == true {
                GIDSignIn.sharedInstance.disconnect { _ in }
            }
            signOutLocally()
            Analytics.assistantAccountDeleted()
            return true
        } catch {
            if let cancelled = error as? SignInCancelled, cancelled == .cancelled { return false }
            problem = ConnectCopy.problem(for: error)
            return false
        }
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "0"
        let b = info?["CFBundleVersion"] as? String ?? "0"
        return String("\(v) (\(b))".prefix(32))
    }

    #if DEBUG
    /// The signed-in page is a fixture (`-DCDebugSignedIn`): no network call is made.
    private(set) var isFixture = false

    /// Tests: sign out, or put a newer session in place, as a sign-in would.
    func replaceSessionForTesting(_ newer: ConnectSession?) {
        if let newer { store(newer); phase = .signedIn } else { signOutLocally() }
    }
    var refreshTokenForTesting: String? { session?.refreshToken }

    /// Captures and UI tests: show a signed-in page with fixed connections, no network.
    func debugShowSignedIn(account: ConnectAccountView, connections: [ConnectConnection], provider: ConnectProvider) {
        self.account = account
        self.connections = connections
        self.connectionsLoaded = true
        self.isFixture = true
        self.phase = .signedIn
        self.session = ConnectSession(accessToken: "debug", refreshToken: "debug", accessExpiresAt: .distantFuture,
                                      signedInAt: Date(), provider: provider)
    }
    #endif
}

// MARK: - Sign-in flows

enum SignInCancelled: Error, Equatable { case cancelled }

enum GoogleSignInFlow {
    /// Google's sign-in sheet, basic scopes only (`openid email profile`), with our nonce in the token.
    @MainActor
    static func idToken(environment: ConnectEnvironment, nonce: String) async throws -> String {
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: environment.googleClientID,
                                                                  serverClientID: environment.googleServerClientID)
        guard let presenter = UIApplication.shared.connectTopViewController else { throw ConnectAPIError.badResponse }
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter, hint: nil,
                                                                  additionalScopes: nil, nonce: nonce)
            guard let token = result.user.idToken?.tokenString else { throw ConnectAPIError.badResponse }
            return token
        } catch let error as NSError where error.domain == kGIDSignInErrorDomain && error.code == GIDSignInError.canceled.rawValue {
            throw SignInCancelled.cancelled
        }
    }
}

enum AppleSignInFlow {
    struct Result {
        var idToken: String
        var authorizationCode: String?
    }

    @MainActor
    static func run(nonceHash: String) async throws -> Result {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.email]
        request.nonce = nonceHash
        let delegate = AppleSignInDelegate()
        return try await withCheckedThrowingContinuation { continuation in
            delegate.continuation = continuation
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = delegate
            controller.presentationContextProvider = delegate
            delegate.controller = controller
            controller.performRequests()
        }
    }
}

private final class AppleSignInDelegate: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    var continuation: CheckedContinuation<AppleSignInFlow.Result, Error>?
    var controller: ASAuthorizationController?
    private var keepAlive: AppleSignInDelegate?

    override init() {
        super.init()
        keepAlive = self
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        defer { finish() }
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = credential.identityToken, let token = String(data: tokenData, encoding: .utf8) else {
            continuation?.resume(throwing: ConnectAPIError.badResponse)
            return
        }
        let code = credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
        continuation?.resume(returning: .init(idToken: token, authorizationCode: code))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        defer { finish() }
        if let auth = error as? ASAuthorizationError, auth.code == .canceled {
            continuation?.resume(throwing: SignInCancelled.cancelled)
        } else {
            continuation?.resume(throwing: error)
        }
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        UIApplication.shared.connectKeyWindow ?? ASPresentationAnchor()
    }

    private func finish() {
        continuation = nil
        self.controller = nil
        keepAlive = nil
    }
}

extension UIApplication {
    var connectKeyWindow: UIWindow? {
        connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }

    var connectTopViewController: UIViewController? {
        var top = connectKeyWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
