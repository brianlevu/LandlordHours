#if DEBUG
import Foundation

// MARK: - DEBUG: the AI assistants page without the network (UI tests and frame captures)
//
// `-DCDebugSignedIn google|apple` shows the signed-in page with two connected assistants and an
// email; without it the page is signed out (unless a real session exists). `-DCDebugConnections 0|1|2|3`
// keeps only the first N of those connections (captures: none, one, two); 3 adds a second Claude
// connection with the same label, to show two rows for one assistant; `grok` connects only Grok (its
// detail page carries the Grok tile). Compiled out of Release.
@MainActor
enum DebugConnectFixtures {
    static func apply(to store: ConnectAccountStore) {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-DCDebugSignedIn"), i + 1 < args.count,
              let provider = ConnectProvider(rawValue: args[i + 1]) else { return }
        let now = Date()
        var keep = 2
        var onlyGrok = false
        if let c = args.firstIndex(of: "-DCDebugConnections"), c + 1 < args.count {
            if let n = Int(args[c + 1]) { keep = max(0, n) } else if args[c + 1] == "grok" { onlyGrok = true }
        }
        let grok = ConnectConnection(id: "44444444-4444-4444-8444-444444444444", label: "Grok", defaultPerson: "self",
                                     connectedAt: now.addingTimeInterval(-86_400 * 2), lastUsedAt: now.addingTimeInterval(-5_400))
        let email = provider == .apple ? "k7x2mq9p4d@privaterelay.appleid.com" : "pat.landlord@gmail.com"
        let fixtures: [ConnectConnection] = [
            ConnectConnection(id: "11111111-1111-4111-8111-111111111111", label: "Claude", defaultPerson: "self",
                              connectedAt: now.addingTimeInterval(-86_400 * 3), lastUsedAt: now.addingTimeInterval(-7_200)),
            ConnectConnection(id: "22222222-2222-4222-8222-222222222222", label: "ChatGPT", defaultPerson: "self",
                              connectedAt: now.addingTimeInterval(-86_400), lastUsedAt: nil),
            ConnectConnection(id: "33333333-3333-4333-8333-333333333333", label: "Claude", defaultPerson: "self",
                              connectedAt: now.addingTimeInterval(-3_600), lastUsedAt: now.addingTimeInterval(-600)),
        ]
        store.debugShowSignedIn(
            account: ConnectAccountView(id: "debug", logins: [.init(provider: provider.rawValue, email: email)]),
            connections: onlyGrok ? [grok] : Array(fixtures.prefix(keep)),
            provider: provider)
    }
}
#endif
