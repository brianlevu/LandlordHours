import Foundation

// MARK: - Assistant link: where the app's Dormer account lives (spec §3.3, §4.1)
//
// `dormer-connect` holds an optional Dormer account so AI assistants (Claude first) can send
// activities to the Inbox. Production is the default for every build. DEBUG builds can point at
// staging with `-DCEnvironment staging`, the `connect.environment` default, or a build pin
// (`DC_ENVIRONMENT_PIN=staging`, which survives a cold launch from a notification), so agents can test
// against staging's seeded account without touching production.
//
// Words the user never sees (spec §6.3): connector, MCP, server, token, and the raw link (the one
// exception is "How to connect", which copies the address Brian decided to show).

enum ConnectEnvironment: String, CaseIterable, Codable {
    case production
    case staging

    /// Base URL of the account server.
    var baseURL: URL {
        switch self {
        case .production: return URL(string: "https://dormer-connect.altaiventures.co")!
        case .staging: return URL(string: "https://dormer-connect-staging.up.railway.app")!
        }
    }

    /// The address a person pastes into their AI assistant ("How to connect").
    var assistantLink: String { baseURL.appendingPathComponent("mcp").absoluteString }
    /// The web account page (sign in with Google, make or revoke the personal key Muse uses).
    var accountPage: URL { baseURL.appendingPathComponent("account") }

    /// Google's iOS OAuth client for this environment (its reversed form is a URL scheme in
    /// Info.plist). Not a secret.
    var googleClientID: String {
        switch self {
        case .production: return "521250525880-m94tab2tpg574r6m9lcsh5hhd0leugrt.apps.googleusercontent.com"
        case .staging: return "80467362613-bp18b53oate54i8mggtvr4v9crn8nfsq.apps.googleusercontent.com"
        }
    }

    /// Google's web client for this environment. Passed as the server client, so the ID token's
    /// audience is one the server always accepts (production has no iOS client set server-side).
    var googleServerClientID: String {
        switch self {
        case .production: return "521250525880-53k3icjtkodn7b9ojl8905n730mo0dkq.apps.googleusercontent.com"
        case .staging: return "80467362613-cji3tuv2ago1mcvlug6iagkg6u4695ad.apps.googleusercontent.com"
        }
    }

    static let defaultsKey = "connect.environment"

    /// The environment this run uses. Release builds always use production.
    static var current: ConnectEnvironment {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-DCEnvironment"), i + 1 < args.count,
           let env = ConnectEnvironment(rawValue: args[i + 1]) {
            return env
        }
        if let raw = UserDefaults.standard.string(forKey: defaultsKey), let env = ConnectEnvironment(rawValue: raw) {
            return env
        }
        // A test build pinned at build time (`DC_ENVIRONMENT_PIN=staging`) stays on that environment
        // when iOS cold-launches it from a notification, where launch arguments are gone.
        if let env = pinned(Bundle.main.object(forInfoDictionaryKey: pinKey) as? String) {
            return env
        }
        #endif
        return .production
    }

    static let pinKey = "DCEnvironmentPin"

    /// The environment a build pin names; empty or unknown pins (every Release build) give nil.
    static func pinned(_ raw: String?) -> ConnectEnvironment? {
        guard let raw, !raw.isEmpty else { return nil }
        return ConnectEnvironment(rawValue: raw)
    }

    /// APNs environment of this build: Xcode (development-signed) builds are sandbox; TestFlight
    /// and App Store builds are production (dormer-connect RUNBOOK: debug pushes need "sandbox").
    static var pushEnvironment: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }
}
