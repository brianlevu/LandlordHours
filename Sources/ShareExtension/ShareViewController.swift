import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Share to Dormer
//
// Takes shared plain text, writes ONE small pending-intake file to the App Group outbox
// (`IntakeOutbox`), and says it is waiting in the Inbox. It never reads or writes the Inbox, and
// never saves hours: the app drains the outbox through `CaptureIntake` on launch and on becoming
// active, and the item counts only after the user confirms it there.
final class ShareViewController: UIViewController {
    private let state = ShareState()

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareConfirmationView(state: state) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)

        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        Task { @MainActor in
            let text = await Self.sharedText(in: items)
            state.phase = Self.send(text, now: Date())
        }
    }

    /// The first plain text in the shared items, or the item's own text.
    static func sharedText(in items: [NSExtensionItem]) async -> String? {
        for item in items {
            for provider in item.attachments ?? [] where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                if let text = await loadText(provider), !text.isEmpty { return text }
            }
            if let text = item.attributedContentText?.string, !text.isEmpty { return text }
        }
        return nil
    }

    private static func loadText(_ provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { value, _ in
                switch value {
                case let string as String: continuation.resume(returning: string)
                case let attributed as NSAttributedString: continuation.resume(returning: attributed.string)
                case let data as Data: continuation.resume(returning: String(data: data, encoding: .utf8))
                default: continuation.resume(returning: nil)
                }
            }
        }
    }

    /// Writes the outbox file. The text is cleaned and capped first, so the file stays small and
    /// nothing unsafe is stored.
    static func send(_ raw: String?, now: Date, outbox: AppGroupDropBox? = IntakeOutbox.live) -> ShareState.Phase {
        let text = IntakeText.clean(raw ?? "")
        guard !text.isEmpty else { return .nothingToSend }
        guard let outbox else { return .failed }
        do {
            try outbox.drop(PendingIntake(text: text, source: PendingIntake.shareSource, receivedAt: now, appBundleId: nil),
                            profileId: nil, now: now)
            return .sent(text)
        } catch {
            return .failed
        }
    }
}

@MainActor
final class ShareState: ObservableObject {
    enum Phase: Equatable {
        case reading
        case sent(String)
        case nothingToSend
        case failed
    }

    @Published var phase: Phase = .reading
}
