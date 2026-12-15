import Foundation
import UIKit
import UserNotifications

// MARK: - Collect an assistant's items into the Inbox (spec §6.2)
//
// Every signed-in device collects (no elected collector): the item id is the Inbox key
// (`agent:<id>`), and the confirmed entry's id comes from that key, so two devices never make two
// records. Triggers: a push (silent or visible), foreground, sign-in, pull-to-refresh in the Inbox.
//
//   1. GET /v1/app/entries?after=<cursor>   (this device's own cursor)
//   2. open item  → CaptureIntake.submit(.agent(label:entryId:))  (one parser, one Inbox path)
//      dismissed / expired / revoked on the server → dismissed here, not reported back
//   3. POST /v1/app/entries/ack  (the assistant then sees "in the Inbox")
//   4. a local notification with fixed text only; tapping it opens the filled confirm sheet.
//
// The item's text is untrusted (another company's model wrote it): `IntakeText` cleans it inside
// intake, and the Inbox shows it with `Text(verbatim:)` only.

@MainActor
final class AgentInboxCollector {
    static let shared = AgentInboxCollector()

    private var running: Task<[Suggestion], Never>?
    /// A collect asked for while one runs: the running one goes round once more, so an item that
    /// arrived mid-run (the push that asked) is fetched now, not at the next trigger.
    private var again = false
    private let defaults: UserDefaults
    var account: () -> ConnectAccountStore = { ConnectAccountStore.shared }
    /// Injected in tests.
    var intake: () -> CaptureIntake = {
        CaptureIntake.live(reader: UIApplication.shared.applicationState == .active
                           ? ChainIntakeReader.live(budget: 8) : RulesIntakeReader())
    }
    var store: () -> SuggestionStore? = { AppModelHost.shared.suggestionStore }
    var notifier: AgentItemNotifying = AgentItemNotifier()
    var calendar: Calendar = .current

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var cursorKey: String { "connect.cursor.\(account().environment.rawValue)" }
    var cursor: Int64 {
        get { Int64(defaults.integer(forKey: cursorKey)) }
        set { defaults.set(Int(newValue), forKey: cursorKey) }
    }

    func resetCursor() { defaults.removeObject(forKey: cursorKey) }

    /// Collects every change since this device's cursor. Returns the items added to the Inbox.
    /// Concurrent calls share one run, which then goes round once more. iOS is asked for time so a
    /// push-woken collect finishes its fetch, ack and token refresh before the app is suspended.
    @discardableResult
    func collect(reason: String) async -> [Suggestion] {
        if let running {
            // The shared task covers the extra round, so this caller waits for its item too.
            again = true
            return await running.value
        }
        let background = UIApplication.shared.beginBackgroundTask(withName: "dormer.collect")
        defer { if background != .invalid { UIApplication.shared.endBackgroundTask(background) } }
        let task = Task { () -> [Suggestion] in
            var added: [Suggestion] = []
            var rounds = 0
            repeat {
                self.again = false
                added += await self.run(reason: reason)
                rounds += 1
            } while self.again && rounds < 3
            return added
        }
        running = task
        defer { running = nil }
        return await task.value
    }

    private func run(reason: String) async -> [Suggestion] {
        let account = account()
        guard account.isSignedIn else { return [] }
        var added: [Suggestion] = []
        await ack([])   // acks a failed earlier run left behind
        var after = cursor
        pages: for _ in 0..<10 {
            let page: ConnectEntriesPage
            do {
                page = try await account.authorized("GET", "/v1/app/entries",
                                                    query: [URLQueryItem(name: "after", value: String(after)),
                                                            URLQueryItem(name: "limit", value: "200")])
            } catch {
                connectLogger.info("Collect stopped (\(reason, privacy: .public)): fetch failed")
                break
            }
            var ackIds: [String] = []
            for entry in page.entries {
                switch await apply(entry) {
                case .added(let suggestion):
                    added.append(suggestion)
                    ackIds.append(entry.id.uuidString.lowercased())
                case .known:
                    if entry.isOpen { ackIds.append(entry.id.uuidString.lowercased()) }
                case .retryLater:
                    // No profile yet (first launch before onboarding): keep the cursor here.
                    await ack(ackIds)
                    break pages
                }
            }
            await ack(ackIds)
            after = page.cursor
            cursor = after
            if !page.more { break }
        }
        if !added.isEmpty {
            Analytics.assistantItemsCollected(count: added.count)
            await notifier.notify(added)
        }
        await AgentResolveOutbox.shared.flush()
        return added
    }

    enum Applied { case added(Suggestion), known, retryLater }

    /// One change from the server into the Inbox.
    func apply(_ entry: ConnectEntry) async -> Applied {
        let key = IntakeSource.agentKey(entry.id)
        guard entry.isOpen else {
            // Resolved elsewhere. Confirmed reaches this device through iCloud (reconcile); a
            // dismissal, expiry or disconnect only through here, so drop the local copy quietly.
            if entry.state != "confirmed", let store = store(), store.suggestion(forKey: key)?.isPending == true {
                store.dismiss(key: key, reason: .other, report: false)
                AgentNotificationCopy.removeDetails(for: [key])
                NotificationCenter.default.post(name: .captureSuggestionsDidChange, object: nil)
            }
            return .known
        }
        guard let text = entry.text else { return .known }
        let request = IntakeRequest(text: text, fields: fields(entry), source: .agent(label: entry.sourceLabel ?? "", entryId: entry.id),
                                    sourceKey: key, detectedAt: entry.receivedAt ?? Date())
        switch await intake().submit(request) {
        case .added(let suggestion): return .added(suggestion)
        case .duplicate, .emptyText: return .known
        case .noProfile: return .retryLater
        }
    }

    /// The server's structured fields as intake fields. Every one is checked again inside intake.
    func fields(_ entry: ConnectEntry) -> IntakeFields {
        var fields = IntakeFields()
        if let raw = entry.fields?.date { fields.date = Self.day(raw, calendar: calendar) }
        fields.hours = entry.fields?.hours
        fields.propertyName = entry.fields?.property
        fields.category = entry.fields?.category.flatMap(Self.category)
        // The server already resolved "me" and "other" to Self or Spouse (spec §5.3).
        fields.person = entry.person == "spouse" ? .spouse : nil
        return fields
    }

    /// "2026-12-15" as that day in this device's calendar (noon, so no zone shift moves the day).
    static func day(_ raw: String, calendar: Calendar) -> Date? {
        let parts = raw.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// The tool's category keys (spec §5.3) to the app's categories.
    static func category(_ key: String) -> ActivityCategory? {
        switch key {
        case "repairs": return .repairs
        case "management": return .management
        case "leasing": return .leasing
        case "bookkeeping": return .bookkeeping
        case "legal": return .legal
        case "insurance": return .insurance
        case "travel": return .travel
        case "renovations": return .renovations
        case "investing": return .investing
        case "financing": return .financing
        case "contract_negotiation": return .contractNegotiation
        default: return nil
        }
    }

    private var ackKey: String { "connect.ackQueue.\(account().environment.rawValue)" }
    /// Ids collected but not yet acknowledged. The cursor moves past them either way, and the server
    /// never sends an item again just because its ack failed, so they are kept here until it lands.
    var unacked: [String] {
        get { defaults.stringArray(forKey: ackKey) ?? [] }
        set { defaults.set(newValue, forKey: ackKey) }
    }

    private func ack(_ ids: [String]) async {
        var queue = unacked
        for id in ids where !queue.contains(id) { queue.append(id) }
        unacked = queue
        guard !queue.isEmpty else { return }
        for chunk in stride(from: 0, to: queue.count, by: Self.maxIdsPerCall).map({ Array(queue[$0..<min($0 + Self.maxIdsPerCall, queue.count)]) }) {
            do {
                let _: ConnectIgnored = try await account().authorized("POST", "/v1/app/entries/ack", body: AckBody(ids: chunk))
                unacked.removeAll { chunk.contains($0) }
            } catch let error as ConnectAPIError where error.status == 400 {
                // Malformed (never expected for ids we parsed as UUIDs): drop this chunk only.
                unacked.removeAll { chunk.contains($0) }
            } catch {
                connectLogger.info("Ack failed; the next collect sends it again")
                return
            }
        }
    }

    /// The server takes at most 500 ids per ack or resolve call.
    static let maxIdsPerCall = 500
}

// MARK: - Resolve outbox (spec §6.2 step 8)
//
// Confirm and dismiss are reported to the server so the assistant sees them and the server drops
// the text at once. Offline, the report waits here and retries. A short delay lets an Undo cancel a
// dismissal before it is sent; confirmed always wins on the server.

@MainActor
final class AgentResolveOutbox {
    static let shared = AgentResolveOutbox()

    private let defaults: UserDefaults
    private var flushTask: Task<Void, Never>?
    var account: () -> ConnectAccountStore = { ConnectAccountStore.shared }
    static let delay: Duration = .seconds(6)

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private var storageKey: String { "connect.resolveOutbox.\(account().environment.rawValue)" }

    /// Item id (lowercased) → "confirmed" or "dismissed".
    var pending: [String: String] {
        get { (defaults.dictionary(forKey: storageKey) as? [String: String]) ?? [:] }
        set { defaults.set(newValue, forKey: storageKey) }
    }

    /// When each id was last changed here. A report is sent only once it is older than `delay`, so
    /// a collect that flushes early cannot send a dismissal (or a log) the user is about to Undo.
    private var changedAt: [String: Double] {
        get { (defaults.dictionary(forKey: storageKey + ".at") as? [String: Double]) ?? [:] }
        set { defaults.set(newValue, forKey: storageKey + ".at") }
    }
    var now: () -> Date = { Date() }

    /// Wired to `SuggestionStore.onAgentResolution`.
    func record(key: String, resolution: SuggestionStore.AgentResolution) {
        guard let id = IntakeSource.agentEntryId(fromKey: key)?.uuidString.lowercased() else { return }
        var queue = pending
        switch resolution {
        case .confirmed:
            queue[id] = "confirmed"
            Analytics.assistantItemResolved(confirmed: true)
        case .dismissed:
            if queue[id] != "confirmed" { queue[id] = "dismissed" }
            Analytics.assistantItemResolved(confirmed: false)
        case .restored:
            queue[id] = nil
        }
        pending = queue
        var times = changedAt
        times[id] = queue[id] == nil ? nil : now().timeIntervalSince1970
        changedAt = times
        AgentNotificationCopy.removeDetails(for: [key])
        scheduleFlush()
    }

    private func scheduleFlush() {
        flushTask?.cancel()
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: Self.delay)
            guard !Task.isCancelled else { return }
            await self?.flush()
        }
    }

    /// The reports old enough to send (outside the Undo window), oldest id order.
    func due() -> [ResolveBody.Item] {
        let cutoff = now().timeIntervalSince1970 - Double(Self.delay.components.seconds)
        let times = changedAt
        return pending.filter { (times[$0.key] ?? 0) <= cutoff }
            .sorted { $0.key < $1.key }
            .map { ResolveBody.Item(id: $0.key, state: $0.value) }
    }

    func flush() async {
        guard account().isSignedIn else { return }
        let items = due()
        // The rest, once their Undo window ends: scheduled after this flush, so it never cancels itself.
        defer { if due().count < pending.count { scheduleFlush() } }
        guard !items.isEmpty else { return }
        var sent = false
        for chunk in stride(from: 0, to: items.count, by: AgentInboxCollector.maxIdsPerCall).map({ Array(items[$0..<min($0 + AgentInboxCollector.maxIdsPerCall, items.count)]) }) {
            do {
                let _: ConnectIgnored = try await account().authorized("POST", "/v1/app/entries/resolve", body: ResolveBody(items: chunk))
                forget(chunk)
                sent = true
            } catch let error as ConnectAPIError where error.status == 400 || error.status == 404 {
                // A chunk the server will never take: drop that chunk, not the whole queue.
                connectLogger.info("Resolve chunk refused (\(error.status, privacy: .public)); dropped")
                forget(chunk)
            } catch {
                connectLogger.info("Resolve report waits for the network")
                return
            }
        }
        if sent { await ConnectSummaryPusher.shared.push(reason: "resolve") }
    }

    /// Clears what was sent, unless the user changed it again while the call was in flight.
    private func forget(_ items: [ResolveBody.Item]) {
        var left = pending
        var times = changedAt
        for item in items where left[item.id] == item.state {
            left[item.id] = nil
            times[item.id] = nil
        }
        pending = left
        changedAt = times
    }
}

// MARK: - Notification (fixed text only; spec §6.2 step 6)

protocol AgentItemNotifying {
    @MainActor func notify(_ added: [Suggestion]) async
}

enum AgentNotificationCopy {
    static let category = "DORMER_AGENT_ITEM"
    static let threadId = "dormer.agent"
    /// userInfo key holding the deep link a tap opens.
    static let linkKey = "dormerLink"

    /// The one sentence any agent-item notification shows, locked or not. Same as the server's push.
    static func body(count: Int) -> String {
        count > 1
            ? String(localized: "agent.notify.many", defaultValue: "\(count) activities are waiting to confirm", table: "Connect")
            : String(localized: "agent.notify.one", defaultValue: "An activity is waiting to confirm", table: "Connect")
    }

    /// The server's own visible push text (dormer-connect `PUSH_TEXT`).
    static let serverBodies: Set<String> = [
        "An activity is waiting to confirm",
        "An activity waiting to confirm will be removed in 7 days",
    ]

    /// `dormer://inbox?item=agent:<id>` for one item, `dormer://inbox` for several.
    static func link(for added: [Suggestion]) -> URL {
        var components = URLComponents()
        components.scheme = AppDeepLink.scheme
        components.host = "inbox"
        if added.count == 1 { components.queryItems = [URLQueryItem(name: "item", value: added[0].sourceKey)] }
        return components.url!
    }

    static func removeDetails(for keys: [String]) {
        let ids = keys.map { "agent-item.\($0)" }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    static func isServerPush(_ content: UNNotificationContent) -> Bool {
        content.userInfo[linkKey] == nil && content.userInfo["ck"] == nil && serverBodies.contains(content.body)
    }
}

struct AgentItemNotifier: AgentItemNotifying {
    @MainActor func notify(_ added: [Suggestion]) async {
        guard !added.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        // The server's plain push said the same thing; replace it with ours, which can open the item.
        let delivered = await center.deliveredNotifications()
        let serverIds = delivered.filter { AgentNotificationCopy.isServerPush($0.request.content) }.map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: serverIds)

        let content = UNMutableNotificationContent()
        content.title = "Dormer"
        content.body = AgentNotificationCopy.body(count: added.count)
        content.sound = .default
        content.categoryIdentifier = AgentNotificationCopy.category
        content.threadIdentifier = AgentNotificationCopy.threadId
        content.userInfo = [AgentNotificationCopy.linkKey: AgentNotificationCopy.link(for: added).absoluteString]
        let id = added.count == 1 ? "agent-item.\(added[0].sourceKey)" : "agent-item.batch"
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        } catch {
            connectLogger.info("Agent item notification not posted")
        }
    }
}

/// A tap on an assistant notification. Kept until the shell is on screen (a cold launch from the
/// notification posts before `ContentView` exists), then handed over once.
@MainActor
enum AgentOpenRequest {
    /// Present when a request waits: the item key, or nil for "the newest assistant item".
    private(set) static var pending: String?? = nil

    static func post(key: String?) {
        pending = .some(key)
        NotificationCenter.default.post(name: .openInboxItem, object: key)
    }

    /// Takes the waiting request, if any.
    static func take() -> String?? {
        defer { pending = nil }
        return pending
    }
}

extension Notification.Name {
    /// Open the Inbox at one item: object is the `sourceKey` (or nil for the Inbox itself).
    static let openInboxItem = Notification.Name("LandlordHours.openInboxItem")
}

/// The deep link `dormer://inbox?item=<key>` names one Inbox item.
enum InboxItemLink {
    static func key(in url: URL) -> String? {
        guard AppDeepLink.isAppLink(url) else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return items.first(where: { $0.name == "item" })?.value
    }
}
