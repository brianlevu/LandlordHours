import Foundation
import os.log

private let drainLogger = Logger(subsystem: "com.openclaw.landlordhours", category: "IntakeOutbox")

// MARK: - Draining the share-sheet outbox (app side)
//
// Oldest file first, one at a time, through `CaptureIntake`. A file is deleted only once its item
// is in the Inbox (or the Inbox already had that key). With no profile the file waits for the next
// drain. An unreadable file is deleted (it can never be ingested). The key comes from the file's
// own item id, so a crash between ingest and delete can never add the item twice.
@MainActor
struct IntakeOutboxDrainer {
    let outbox: AppGroupDropBox
    let intake: CaptureIntake

    struct Result: Equatable {
        var added = 0
        var duplicates = 0
        var discarded = 0
        var waiting = 0
    }

    @discardableResult
    func drain() async -> Result {
        var result = Result()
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
}
