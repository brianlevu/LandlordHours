import Foundation
import os.log

private let intakeLogger = Logger(subsystem: "com.openclaw.landlordhours", category: "CaptureIntake")

// MARK: - Capture intake: ONE path from outside text to the Inbox
//
// Free text (plus optional structured fields) from a source → the note reader (`NoteReaderChain`,
// same hard rules as Log time) → one `Suggestion` → `SuggestionStore.ingest`. It NEVER writes a
// `TimeEntry`: the user confirms in the Inbox (`AppViewModel.confirm`).
//
// Callers: the "Log time" App Intent (`.logTimeIntent`), the share-sheet outbox drain
// (`.shareSheet`), and later the agent connector (`.agent(label:entryId:)`, not added here; see
// docs/specs/agent-connector-spec.md §6.2 and §6.7). Every source gets the same rules:
//   - hours only when stated (text or a checked field); never a default, never 0;
//   - property only matched from the user's names and aliases, else empty; never a new property;
//   - never a future date, judged in the device time zone; else the received day;
//   - a spouse mention → Spouse, kept even with spouse tracking off (confirm then asks who);
//   - text is untrusted: cleaned and capped by `IntakeText`, shown only with `Text(verbatim:)`;
//   - the caller's `sourceKey` is the Inbox key AS GIVEN (no rewriting, prefixing or hashing), so
//     `CaptureIdentity.entryId(profileId:sourceKey:)` on confirm gets exactly that key.

/// Where an intake item came from.
enum IntakeSource: Equatable {
    /// The "Log time" App Intent (Siri, Shortcuts, the Action button, Apple Intelligence).
    case logTimeIntent
    /// Text shared from another app. The bundle id only when the system gives it (rarely).
    case shareSheet(appBundleId: String?)
    // The connector adds: case agent(label: String, entryId: UUID)
    //   kind .agent, sourceDetail = label, sourceLabel = label.

    var kind: Suggestion.Kind {
        switch self {
        case .logTimeIntent: return .intent
        case .shareSheet: return .share
        }
    }

    /// Written to `TimeEntry.sourceDetail` on confirm. Machine detail, never shown as a sentence.
    var sourceDetail: String? {
        switch self {
        case .logTimeIntent: return nil
        case .shareSheet(let bundleId): return bundleId.flatMap { $0.isEmpty ? nil : String($0.prefix(120)) }
        }
    }

    /// The name for "Sent from <label>" when the source brings its own (an agent's product
    /// name). Nil: the Inbox shows the kind's own name ("Siri", "another app").
    var label: String? {
        switch self {
        case .logTimeIntent, .shareSheet: return nil
        }
    }
}

/// Structured fields a caller may lay over the reader. Each one is checked by the same rules.
struct IntakeFields: Equatable {
    var date: Date?
    var hours: Double?
    var propertyName: String?
    var category: ActivityCategory?
    var person: Participant?

    init(date: Date? = nil, hours: Double? = nil, propertyName: String? = nil,
         category: ActivityCategory? = nil, person: Participant? = nil) {
        self.date = date
        self.hours = hours
        self.propertyName = propertyName
        self.category = category
        self.person = person
    }
}

struct IntakeRequest: Equatable {
    /// What the person said, in their words. Cleaned and capped before anything else.
    var text: String
    var fields: IntakeFields
    var source: IntakeSource
    /// Stable dedupe key and idempotency key ("intent:<uuid>", "share:<uuid>", later
    /// "agent:<uuid>"). Used unchanged as the Inbox key and for the confirmed entry's id.
    var sourceKey: String
    /// When it was received (said, shared, sent). The fallback day comes from it.
    var detectedAt: Date

    init(text: String, fields: IntakeFields = IntakeFields(), source: IntakeSource, sourceKey: String, detectedAt: Date) {
        self.text = text
        self.fields = fields
        self.source = source
        self.sourceKey = sourceKey
        self.detectedAt = detectedAt
    }
}

/// What one intake did.
enum IntakeOutcome: Equatable {
    /// A new pending item is in the Inbox.
    case added(Suggestion)
    /// The Inbox already has (or dismissed) this key. Nothing changed.
    case duplicate
    /// Nothing left after cleaning the text. Nothing changed.
    case emptyText
    /// No active profile, so no Inbox to add to. Nothing changed; a caller may retry later.
    case noProfile

    var suggestion: Suggestion? {
        if case .added(let suggestion) = self { return suggestion }
        return nil
    }
}

// MARK: - Readers

/// The note reader as intake uses it.
protocol IntakeReading {
    func read(_ request: NoteReadRequest) async -> NoteReading
}

/// The rules tier alone: instant, offline, deterministic.
struct RulesIntakeReader: IntakeReading {
    func read(_ request: NoteReadRequest) async -> NoteReading { NoteRules.read(request) }
}

/// The reader chain under a hard time budget: past it, the rules' answer stands.
struct ChainIntakeReader: IntakeReading {
    var chain: NoteReaderChain

    func read(_ request: NoteReadRequest) async -> NoteReading {
        await chain.read(request).reading
    }

    /// For the App Intent: rules, then Apple's on-device model only if it answers within `budget`
    /// seconds. Never Private Cloud Compute (it needs the network). Works offline.
    static func onDeviceOnly(budget: TimeInterval = 4) -> ChainIntakeReader {
        #if DEBUG
        if let debug = NoteReaderDebug.chain() {
            var chain = debug
            chain.onDeviceTimeout = min(chain.onDeviceTimeout, budget)
            chain.overallCap = budget
            return ChainIntakeReader(chain: chain)
        }
        #endif
        let onDevice = CaptureFlags().isEnabled(.noteModel)
            ? NoteModelBackends.onDevice()
            : UnavailableNoteBackend(tier: .onDevice, reason: .disabledByFlag)
        let chain = NoteReaderChain(onDevice: onDevice,
                                    pcc: UnavailableNoteBackend(tier: .pcc, reason: .disabledByFlag),
                                    pccGate: PCCGate(isFlagEnabled: { false }),
                                    onDeviceTimeout: budget, cooldown: .shared, cache: .shared,
                                    overallCap: budget)
        return ChainIntakeReader(chain: chain)
    }

    /// For the share outbox drain (the app is open): the full chain, as the Log time sheet uses
    /// it, PCC included only under the user's setting and the remote flag.
    static func live(budget: TimeInterval = 12) -> ChainIntakeReader {
        var chain = NoteReaderChain.live()
        chain.overallCap = min(chain.overallCap, budget)
        return ChainIntakeReader(chain: chain)
    }
}

// MARK: - Intake

@MainActor
final class CaptureIntake {
    private let store: () -> SuggestionStore?
    private let properties: () -> [RentalProperty]
    private let entries: () -> [TimeEntry]
    private let spouseTracking: () -> Bool
    private let reader: IntakeReading
    private let now: () -> Date
    private let calendar: Calendar

    init(
        store: @escaping () -> SuggestionStore?,
        properties: @escaping () -> [RentalProperty],
        entries: @escaping () -> [TimeEntry],
        spouseTracking: @escaping () -> Bool,
        reader: IntakeReading,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.store = store
        self.properties = properties
        self.entries = entries
        self.spouseTracking = spouseTracking
        self.reader = reader
        self.now = now
        self.calendar = calendar
    }

    /// The app's single model and Inbox (`AppModelHost`).
    static func live(reader: IntakeReading) -> CaptureIntake {
        CaptureIntake(
            store: { AppModelHost.shared.suggestionStore },
            properties: { AppModelHost.shared.viewModel.properties },
            entries: { AppModelHost.shared.viewModel.timeEntries },
            spouseTracking: { TaxProfileManager.shared.spouseTracking },
            reader: reader,
            // The app's one clock (pinned by DEBUG captures, `Date()` otherwise).
            now: { InboxClock.now() }
        )
    }

    /// The shared contract: the new Inbox item, or nil when nothing was added (a duplicate key,
    /// empty text, or no profile). Never writes a `TimeEntry`.
    @discardableResult
    func intake(_ request: IntakeRequest) async -> Suggestion? {
        await submit(request).suggestion
    }

    /// Same as `intake`, saying why nothing was added.
    func submit(_ request: IntakeRequest) async -> IntakeOutcome {
        // A received time ahead of this device's clock (another process or device ran ahead) is
        // taken as now, so an item never sits in the future.
        var request = request
        request.detectedAt = min(request.detectedAt, now())
        let text = IntakeText.clean(request.text)
        guard !text.isEmpty else { return .emptyText }
        guard let store = store() else { return .noProfile }
        guard isNew(request.sourceKey, in: store) else { return .duplicate }

        let properties = properties()
        let spouseOn = spouseTracking()
        let reading = await reader.read(NoteReadRequest(text: text, properties: properties, spouseTracking: spouseOn,
                                                        now: request.detectedAt, calendar: calendar))
        let candidate = suggestion(for: request, text: text, reading: reading, properties: properties)

        // The read awaited: the store may have changed, or the profile switched.
        guard let current = self.store(), current.userId == store.userId else { return .noProfile }
        guard isNew(request.sourceKey, in: current) else { return .duplicate }
        current.ingest([candidate], existingEntries: entries(), calendar: calendar)
        guard let added = current.suggestion(forKey: request.sourceKey) else {
            intakeLogger.info("Intake item was not added (\(request.source.kind.rawValue, privacy: .public))")
            return .duplicate
        }
        NotificationCenter.default.post(name: .captureSuggestionsDidChange, object: nil)
        return .added(added)
    }

    private func isNew(_ key: String, in store: SuggestionStore) -> Bool {
        !store.isDismissed(key) && store.suggestion(forKey: key) == nil
    }

    /// The reader's answer with the caller's fields laid on top, every field checked.
    func suggestion(for request: IntakeRequest, text: String, reading: NoteReading, properties: [RentalProperty]) -> Suggestion {
        let fields = request.fields
        let normalized = RulesEngine.normalize(text)

        // Property: a named property must match the user's list; no match leaves it empty.
        var propertyId = reading.propertyId
        if let name = fields.propertyName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            propertyId = NoteRules.property(normalized: RulesEngine.normalize(name), properties: properties)?.id
        }

        // Category: a non-countable signal in the text still wins over a countable field.
        var category = fields.category ?? reading.category
        if let chosen = category, chosen.countsForREPS, let nonCountable = NoteRules.nonCountableCategory(normalized: normalized) {
            category = nonCountable
        }

        // Hours: only when stated. A field outside the app's limits is dropped.
        var hours = reading.hours
        if let stated = fields.hours, stated.isFinite, stated > 0, stated <= Self.maxHours { hours = stated }
        if let value = hours, !(value > 0 && value <= Self.maxHours) { hours = nil }

        // Day: never ahead of today on this device. A future day falls back to the received day.
        let today = calendar.startOfDay(for: now())
        let receivedDay = min(calendar.startOfDay(for: request.detectedAt), today)
        var day = reading.date.map { calendar.startOfDay(for: $0) } ?? receivedDay
        if let given = fields.date { day = calendar.startOfDay(for: given) }
        if day > today { day = receivedDay }

        // Person: Spouse when the text says the spouse did it, even with spouse tracking off.
        let readPerson = reading.participant ?? NoteRules.participant(normalized: normalized, spouseTracking: true)
        let person = fields.person ?? readPerson

        return Suggestion(
            sourceKey: request.sourceKey,
            kind: request.source.kind,
            detectedAt: request.detectedAt,
            start: day,
            title: text,
            proposedPropertyId: propertyId,
            proposedCategory: category,
            proposedHours: hours,
            hoursBasis: hours == nil ? .none : .stated,
            // The user sent it on purpose: never "Not sure this is rental work".
            confidence: 1,
            tier: reading.tier,
            proposedParticipant: person == .spouse ? .spouse : nil,
            sourceText: text,
            sourceDetail: request.source.sourceDetail,
            sourceLabel: request.source.label
        )
    }

    /// The confirm sheet's own limit (`SuggestionConfirmSheet.maxHours`).
    static let maxHours = 24.0
}
