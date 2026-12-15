import CryptoKit
import Foundation
import Security

// MARK: - Keychain: the device session, the device id and Apple's first email (spec §3.3, §3.5)
//
// The session (access + refresh) lives in the Keychain, never in UserDefaults. Items are
// `AfterFirstUnlockThisDeviceOnly`: a background push can refresh the session after the first
// unlock, and nothing moves to another device through a backup.

enum ConnectKeychain {
    private static let service = "com.openclaw.landlordhours.connect"

    static func data(_ account: String) -> Data? {
        var query = base(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    @discardableResult
    static func set(_ data: Data?, for account: String) -> Bool {
        SecItemDelete(base(account) as CFDictionary)
        guard let data else { return true }
        var add = base(account)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    static func string(_ account: String) -> String? { data(account).flatMap { String(data: $0, encoding: .utf8) } }
    static func set(_ value: String?, for account: String) { set(value.map { Data($0.utf8) }, for: account) }

    private static func base(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}

/// The signed-in device session for one environment.
struct ConnectSession: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    var accessExpiresAt: Date
    /// When this device last signed in. Deleting the account and changing logins need a sign-in in
    /// the last 10 minutes (server `requireRecentSignIn`).
    var signedInAt: Date
    var provider: ConnectProvider

    var accessIsFresh: Bool { accessExpiresAt.timeIntervalSinceNow > 60 }
    var isRecentSignIn: Bool { Date().timeIntervalSince(signedInAt) < 9 * 60 }
}

enum ConnectProvider: String, Codable, Equatable {
    case google
    case apple
}

enum ConnectSessionStore {
    private static func key(_ env: ConnectEnvironment) -> String { "session.\(env.rawValue)" }

    static func load(_ env: ConnectEnvironment) -> ConnectSession? {
        guard let data = ConnectKeychain.data(key(env)) else { return nil }
        return try? JSONDecoder().decode(ConnectSession.self, from: data)
    }

    static func save(_ session: ConnectSession?, _ env: ConnectEnvironment) {
        ConnectKeychain.set(session.flatMap { try? JSONEncoder().encode($0) }, for: key(env))
    }
}

// MARK: - Device and household identity

enum ConnectIdentity {
    /// One random id per install, kept in the Keychain (`device_id`).
    static var deviceId: UUID {
        if let raw = ConnectKeychain.string("device.id"), let id = UUID(uuidString: raw) { return id }
        let id = UUID()
        ConnectKeychain.set(id.uuidString, for: "device.id")
        return id
    }

    /// The household's record-set key (contract 2026-12-13): 32 random bytes, base64url without
    /// padding, 43 characters. It lives in iCloud key-value storage, which every device on the same
    /// iCloud account shares, so all of a household's devices send the same key and land on one
    /// Dormer account. With iCloud off it stays on this device (a local key).
    /// `publish: false` keeps a key minted here off iCloud until a sign-in succeeds with it, so a
    /// slow first iCloud download cannot be overwritten by this device (and a later 409 can still
    /// adopt the household's key when it arrives).
    static func recordSetKey(store: NSUbiquitousKeyValueStore = .default, defaults: UserDefaults = .standard,
                             publish: Bool = true) -> String {
        store.synchronize()
        if let key = store.string(forKey: recordSetKeyName), isValidKey(key) {
            defaults.set(key, forKey: recordSetKeyName)
            return key
        }
        if let key = defaults.string(forKey: recordSetKeyName), isValidKey(key) {
            if publish { store.set(key, forKey: recordSetKeyName) }
            return key
        }
        let key = newRecordSetKey()
        defaults.set(key, forKey: recordSetKeyName)
        if publish {
            store.set(key, forKey: recordSetKeyName)
            store.synchronize()
        }
        return key
    }

    static let recordSetKeyName = "dormer.connect.recordSetKey"

    /// The key for a sign-in. On a fresh install iCloud key-value storage may not have downloaded
    /// yet; minting a key then would overwrite the household's shared key and land this device on a
    /// second account (`409 different_records`). So with iCloud signed in and no key seen yet, wait
    /// up to `wait` for the first download before falling back to a new key.
    @MainActor
    static func recordSetKeyForSignIn(store: NSUbiquitousKeyValueStore = .default, defaults: UserDefaults = .standard,
                                      iCloudSignedIn: Bool = FileManager.default.ubiquityIdentityToken != nil,
                                      wait: Duration = .seconds(5)) async -> String {
        store.synchronize()
        if store.string(forKey: recordSetKeyName).map(isValidKey) != true, iCloudSignedIn {
            let arrived = NotificationCenter.default.notifications(named: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                                                   object: store)
            _ = await withTaskGroup(of: Void.self) { group in
                group.addTask { for await _ in arrived { return } }
                group.addTask { try? await Task.sleep(for: wait) }
                await group.next()
                group.cancelAll()
            }
        }
        return recordSetKey(store: store, defaults: defaults, publish: false)
    }

    /// After a sign-in the server accepted: share this device's key through iCloud if iCloud has
    /// none yet. Never overwrites a key iCloud already holds.
    static func publishRecordSetKey(_ key: String, store: NSUbiquitousKeyValueStore = .default) {
        store.synchronize()
        guard store.string(forKey: recordSetKeyName).map(isValidKey) != true else { return }
        store.set(key, forKey: recordSetKeyName)
        store.synchronize()
    }

    /// After `409 different_records`: if iCloud now holds a different household key than the one
    /// sent, keep it locally so the next try uses it. True when it changed.
    static func adoptICloudKey(sent: String, defaults: UserDefaults = .standard,
                               iCloudKey: () -> String? = {
                                   NSUbiquitousKeyValueStore.default.synchronize()
                                   return NSUbiquitousKeyValueStore.default.string(forKey: recordSetKeyName)
                               }) -> Bool {
        guard let shared = iCloudKey(), isValidKey(shared), shared != sent else { return false }
        defaults.set(shared, forKey: recordSetKeyName)
        return true
    }

    static func newRecordSetKey() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64url(Data(bytes))
    }

    static func isValidKey(_ key: String) -> Bool {
        guard key.count == 43, key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return false }
        return decodeBase64url(key)?.count == 32
    }

    /// A fresh raw nonce for one sign-in (≥ 16 characters, as the server requires).
    static func newNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64url(Data(bytes))
    }

    /// Apple carries SHA-256(raw nonce) as lowercase hex (server `appleNonceHash`).
    static func appleNonceHash(_ raw: String) -> String {
        SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func base64url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decodeBase64url(_ s: String) -> Data? {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        return Data(base64Encoded: b)
    }
}
