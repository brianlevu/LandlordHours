import Foundation

// MARK: - Intake outbox (shared by the app and the share extension)
//
// The Inbox store is deliberately NOT in the App Group (SuggestionStore). So the share extension
// never touches it: it drops ONE small file per shared item into the App Group's intake outbox
// (text, source, received time), and the app drains the outbox through `CaptureIntake` on launch
// and on becoming active, deleting each file only after its item is in the Inbox.
//
// Idempotent: the item's key is `share:<file item id>`, fixed when the file is written. A crash
// between ingest and delete re-reads the same file next time, and `CaptureIntake` drops a key the
// Inbox already has, so one share never becomes two items.
//
// This file compiles into the share extension too: Foundation only, no app types.

/// What the share extension hands to the app. Small and plain on purpose.
struct PendingIntake: Codable, Equatable {
    /// The shared text, already cleaned and capped by `IntakeText`.
    var text: String
    /// Stored source name. Only "share" today.
    var source: String
    /// When the user shared it.
    var receivedAt: Date
    /// The sharing app, when the system says (it usually doesn't). Machine detail only.
    var appBundleId: String?

    static let shareSource = "share"
}

enum IntakeOutbox {
    /// Its own folder, so draining it never consumes (or deletes) another kind of drop-box item.
    static let folderName = "IntakeOutbox"

    /// The App Group outbox, or nil when the entitlement is missing.
    static var live: AppGroupDropBox? {
        AppGroup.containerURL.map { box(in: $0) }
    }

    static func box(in container: URL) -> AppGroupDropBox {
        AppGroupDropBox(directory: container.appendingPathComponent(folderName, isDirectory: true))
    }

    /// The Inbox key of an outbox item: `share:<uuid>`, the same on every read of the file.
    static func sourceKey(for itemId: UUID) -> String { "share:\(itemId.uuidString.lowercased())" }
}

// MARK: - Untrusted text

/// Text that arrives from outside the app (a Siri sentence, shared text, later an agent) is
/// untrusted. Before it is stored or shown: control characters and bidirectional-override
/// characters are removed, whitespace runs collapse to one space, and it is capped at 1,000
/// characters. Show it only with `Text(verbatim:)`.
enum IntakeText {
    static let maxCharacters = 1_000

    /// Bidi embedding, override and isolate controls, plus the directional marks.
    static let bidiControls: Set<Unicode.Scalar> = Set(
        [0x061C, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069]
            .compactMap(Unicode.Scalar.init)
    )

    static func clean(_ raw: String) -> String {
        var scalars = String.UnicodeScalarView()
        var lastWasSpace = true
        for scalar in raw.unicodeScalars {
            if bidiControls.contains(scalar) { continue }
            let isControl = scalar.properties.generalCategory == .control
            let isSpace = isControl || scalar.properties.isWhitespace
            if isSpace {
                // Tabs, newlines and other controls become one space; runs collapse.
                if !lastWasSpace { scalars.append(" ") }
                lastWasSpace = true
                continue
            }
            scalars.append(scalar)
            lastWasSpace = false
        }
        var text = String(scalars).trimmingCharacters(in: .whitespaces)
        if text.count > maxCharacters {
            text = String(text.prefix(maxCharacters)).trimmingCharacters(in: .whitespaces)
        }
        return text
    }
}
