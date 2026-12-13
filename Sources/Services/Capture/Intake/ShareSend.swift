import Foundation
import UniformTypeIdentifiers

// MARK: - The share extension's write side (compiled into the app and the extension)
//
// What the extension does with shared items: find the first plain text, clean and cap it, and drop
// ONE `PendingIntake` file in the App Group outbox. It lives here, not in Sources/ShareExtension, so
// LandlordHoursTests (which hosts in the app) can cover it. The extension's view controller only
// calls `ShareSend.sharedText(in:)` and `ShareSend.send(_:now:outbox:)`.

enum ShareSend {
    /// The first plain text in the shared items, or an item's own text.
    static func sharedText(in items: [NSExtensionItem]) async -> String? {
        for item in items {
            for provider in item.attachments ?? [] where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                if let text = await loadText(provider), !text.isEmpty { return text }
            }
            if let text = item.attributedContentText?.string, !text.isEmpty { return text }
        }
        return nil
    }

    static func loadText(_ provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { value, _ in
                continuation.resume(returning: text(from: value))
            }
        }
    }

    /// The text in what an item provider returned: a string, attributed text or UTF-8 data.
    static func text(from value: Any?) -> String? {
        switch value {
        case let string as String: return string
        case let attributed as NSAttributedString: return attributed.string
        case let data as Data: return String(data: data, encoding: .utf8)
        default: return nil
        }
    }

    #if DEBUG
    /// DEBUG only: shared text starting with this marker shows the failure state, so the
    /// "Couldn't send this" sheet can be captured from a signed build.
    static let debugFailMarker = "[lh-debug-fail]"
    #endif

    /// Writes the outbox file. The text is cleaned and capped first, so the file stays small and
    /// nothing unsafe is stored. No profile id: the extension doesn't know who is signed in, and the
    /// app's drain files it under the current profile.
    static func send(_ raw: String?, now: Date, outbox: AppGroupDropBox? = IntakeOutbox.live) -> ShareState.Phase {
        let text = IntakeText.clean(raw ?? "")
        guard !text.isEmpty else { return .nothingToSend }
        #if DEBUG
        if text.hasPrefix(debugFailMarker) { return .failed }
        #endif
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
