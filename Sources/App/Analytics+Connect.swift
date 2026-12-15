import Foundation

// MARK: - AI assistant events (spec §7.2, phase 0 finding 12)
//
// Counts and fixed enums only. Never an account id, email, item text, rental name or hours, and
// never `identify`: these events are not linked to a person or a Dormer account.

extension Analytics {
    /// Signed in for AI assistants. `provider`: google or apple. `created`: a new Dormer account.
    static func assistantSignedIn(provider: String, created: Bool) {
        capture("assistant_signed_in", properties: ["provider": provider == "apple" ? "apple" : "google", "created": created])
    }

    /// Items from assistants reached this device's Inbox.
    static func assistantItemsCollected(count: Int) {
        capture("assistant_items_collected", properties: ["count": min(max(count, 0), 50)])
    }

    /// The user confirmed or dismissed an assistant's item.
    static func assistantItemResolved(confirmed: Bool) {
        capture("assistant_item_resolved", properties: ["result": confirmed ? "confirmed" : "dismissed"])
    }

    static func assistantDisconnected() { capture("assistant_disconnected") }

    static func assistantAccountDeleted() { capture("assistant_account_deleted") }

    /// "How to connect": the assistant address was copied.
    static func assistantLinkCopied() { capture("assistant_link_copied") }
}
