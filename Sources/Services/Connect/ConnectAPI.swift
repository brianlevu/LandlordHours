import Foundation
import os.log

let connectLogger = Logger(subsystem: "com.openclaw.landlordhours", category: "Connect")

// MARK: - App API client (dormer-connect `/v1/auth/*`, `/v1/app/*`; `{ data, error }` responses)
//
// Never logs a token, an item's text or an email. Errors carry the server's short code; the UI
// maps known codes to its own words (`ConnectCopy`).

struct ConnectAPIError: Error, Equatable {
    var status: Int
    var code: String
    var message: String

    static let offline = ConnectAPIError(status: 0, code: "offline", message: "")
    static let signedOut = ConnectAPIError(status: 401, code: "signed_out", message: "")
    static let badResponse = ConnectAPIError(status: 0, code: "bad_response", message: "")

    var isUnauthorized: Bool { status == 401 }
}

// MARK: Wire types (snake_case on the wire)

struct ConnectTokens: Decodable {
    var accessToken: String
    var refreshToken: String
    var expiresIn: Double
}

struct ConnectAccountView: Codable, Equatable {
    struct Login: Codable, Equatable {
        var provider: String
        var email: String?
    }
    var id: String
    var logins: [Login]
}

struct ConnectSignInResult: Decodable {
    var accessToken: String
    var refreshToken: String
    var expiresIn: Double
    var created: Bool
    var account: ConnectAccountView
}

struct ConnectConnection: Codable, Equatable, Identifiable {
    var id: String
    var label: String
    var defaultPerson: String
    var connectedAt: Date
    var lastUsedAt: Date?
}

/// One item change from `GET /v1/app/entries`. Open items carry text and fields; resolved ones
/// carry only `id` and `state`.
struct ConnectEntry: Decodable, Equatable {
    struct Fields: Decodable, Equatable {
        var date: String?
        var hours: Double?
        var property: String?
        var category: String?
    }
    var id: UUID
    var state: String
    var text: String?
    var fields: Fields?
    var person: String?
    var sourceLabel: String?
    var receivedAt: Date?
    var expiresAt: Date?

    var isOpen: Bool { state == "pending" || state == "collected" }
}

struct ConnectEntriesPage: Decodable {
    var entries: [ConnectEntry]
    var cursor: Int64
    var more: Bool
}

// MARK: Client

/// Talks to one environment. Stateless apart from the session it is given; `ConnectAccountStore`
/// owns the session and its refresh.
struct ConnectAPI {
    var environment: ConnectEnvironment
    var session: URLSession = .shared

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            if let date = ConnectAPI.isoFractional.date(from: raw) ?? ConnectAPI.iso.date(from: raw) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "date"))
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private struct Envelope<T: Decodable>: Decodable {
        struct Failure: Decodable { var code: String; var message: String }
        var data: T?
        var error: Failure?
    }

    /// Sends one request and decodes `data`. `body` is JSON-encoded with snake_case keys, or sent
    /// as given when it is already `Data`.
    func send<T: Decodable>(_ method: String, _ path: String, bearer: String? = nil,
                            body: (any Encodable)? = nil, query: [URLQueryItem] = [],
                            as type: T.Type = T.self) async throws -> T {
        var components = URLComponents(url: environment.baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!, timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try (body as? Data) ?? Self.encoder.encode(body)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            connectLogger.info("Connect request failed offline: \(method, privacy: .public) \(path, privacy: .private)")
            throw ConnectAPIError.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard let envelope = try? Self.decoder.decode(Envelope<T>.self, from: data) else {
            connectLogger.error("Connect bad response \(status) for \(path, privacy: .private)")
            throw ConnectAPIError(status: status, code: "bad_response", message: "")
        }
        if let error = envelope.error {
            connectLogger.info("Connect \(path, privacy: .private) → \(status) \(error.code, privacy: .public)")
            throw ConnectAPIError(status: status, code: error.code, message: error.message)
        }
        guard (200..<300).contains(status), let value = envelope.data else {
            throw ConnectAPIError(status: status, code: "bad_response", message: "")
        }
        return value
    }
}

// MARK: Bodies

struct SignInBody: Encodable {
    var idToken: String
    var nonce: String
    var deviceId: String
    var recordSetKey: String
    var platform = "ios"
    var appVersion: String?
}

struct RefreshBody: Encodable { var refreshToken: String }

struct PushTokenBody: Encodable {
    var pushToken: String?
    var environment: String
}

struct AckBody: Encodable { var ids: [String] }

struct ResolveBody: Encodable {
    struct Item: Encodable, Equatable { var id: String; var state: String }
    var items: [Item]
}

struct DeleteAccountBody: Encodable {
    var appleAuthorizationCode: String?
}

/// Decodes any `data` object and ignores it.
struct ConnectIgnored: Decodable {}
