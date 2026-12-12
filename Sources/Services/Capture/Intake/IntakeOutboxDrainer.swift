import Foundation
import os.log

private let drainLogger = Logger(subsystem: "com.openclaw.landlordhours", category: "IntakeOutbox")

// MARK: - Draining the share-sheet outbox (app side)
//
// Oldest file first, one at a time, through `CaptureIntake`. A file is deleted only once its item
// is in the Inbox (or the Inbox already had that key). With no profile the file waits for the next
// drain. An unreadable file is deleted (it can never be ingested). The key comes from the file's
// own item id, so a crash between ingest and delete can never add the item twice.
//
// Capped: before a drain, files older than `maxAge` and any beyond the newest `maxFiles` are
// deleted, oldest first, and the count is logged. Waiting files (no profile yet) can't pile up.
@MainActor
struct IntakeOutboxDrainer {
    let outbox: AppGroupDropBox
    let intake: CaptureIntake
    var now: () -> Date = Date.init

    static let maxFiles = 200
    static let maxAge: TimeInterval = 60 * 24 * 60 * 60

    struct Result: Equatable {
        var added = 0
        var duplicates = 0
        var discarded = 0
        var waiting = 0
        /// Deleted unread by the cap (too old, or beyond the newest `maxFiles`).
        var pruned = 0
    }

    @discardableResult
    func drain() async -> Result {
        var result = Result()
        result.pruned = prune()
        for url in outbox.pendingFiles() {
            guard let data = try? Data(contentsOf: url),
                  let item = try? JSONDecoder.captureDecoder.decode(AppGroupDropBox.Item<PendingIntake>.self, from: data),
                  item.payload.source == PendingIntake.shareSource else {
                try? FileManager.default.removeItem(at: url)
                result.discarded += 1
                continue
            }
            let request = IntakeRequest(
                text: item.payload.text,
                source: .shareSheet(appBundleId: item.payload.appBundleId),
                sourceKey: IntakeOutbox.sourceKey(for: item.id),
                detectedAt: item.payload.receivedAt
            )
            switch await intake.submit(request) {
            case .added:
                result.added += 1
            case .duplicate:
                result.duplicates += 1
            case .emptyText:
                result.discarded += 1
            case .noProfile:
                // Keep it: it goes in once a profile is active.
                result.waiting += 1
                continue
            }
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                drainLogger.error("Outbox file not deleted: \(error.localizedDescription, privacy: .public)")
            }
        }
        return result
    }

    /// Deletes files past the cap, oldest first. Returns how many.
    @discardableResult
    func prune() -> Int {
        let files = outbox.pendingFiles()  // oldest first
        let cutoff = now().addingTimeInterval(-Self.maxAge)
        var doomed = files.filter { (Self.writtenAt($0) ?? .distantFuture) < cutoff }
        let kept = files.filter { !doomed.contains($0) }
        if kept.count > Self.maxFiles { doomed += kept.prefix(kept.count - Self.maxFiles) }
        var removed = 0
        for url in doomed where (try? FileManager.default.removeItem(at: url)) != nil { removed += 1 }
        if removed > 0 {
            drainLogger.notice("Outbox cap: deleted \(removed, privacy: .public) unread file(s), oldest first")
        }
        return removed
    }

    /// When the file was written: the milliseconds in its name (`<millis>-<id>.json`).
    static func writtenAt(_ url: URL) -> Date? {
        guard let millis = url.lastPathComponent.split(separator: "-").first.flatMap({ Int64($0) }) else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(millis) / 1000)
    }
}
