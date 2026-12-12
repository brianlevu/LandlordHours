import XCTest
import CloudKit
@testable import LandlordHours

// MARK: - CaptureIntake: the one path from outside text to the Inbox

/// A model tier that never answers in time (the bounded on-device path must fall back to rules).
private struct NeverAnswersBackend: NoteModelBackend {
    var tier: Suggestion.Tier { .onDevice }
    var availability: ModelAvailability { .available }
    func draft(_ prompt: NoteModelPrompt) async throws -> NoteModelDraft {
        try await Task.sleep(nanoseconds: 60_000_000_000)
        throw CancellationError()
    }
}

@MainActor
class IntakeTestCase: CaptureTestCase {
    /// Saturday, Dec 12 2026, 3 PM in Los Angeles.
    var now: Date!
    var oak: RentalProperty!
    var properties: [RentalProperty] = []

    override func setUp() async throws {
        try await super.setUp()
        now = date(2026, 12, 12, 15)
        oak = RentalProperty(name: "Oak St", address: "12 Oak St", propertyType: .ltr)
        properties = [oak, RentalProperty(name: "Pine Cabin", address: "4 Pine Rd", propertyType: .str)]
    }

    func makeIntake(store: SuggestionStore?, spouseTracking: Bool = true, entries: [TimeEntry] = [],
                    reader: IntakeReading = RulesIntakeReader()) -> CaptureIntake {
        let props = properties
        let fixedNow = now!
        return CaptureIntake(store: { store }, properties: { props }, entries: { entries },
                             spouseTracking: { spouseTracking }, reader: reader,
                             now: { fixedNow }, calendar: calendar)
    }

    func request(_ text: String, fields: IntakeFields = IntakeFields(), source: IntakeSource = .logTimeIntent,
                 key: String = "intent:\(UUID().uuidString.lowercased())", at: Date? = nil) -> IntakeRequest {
        IntakeRequest(text: text, fields: fields, source: source, sourceKey: key, detectedAt: at ?? now)
    }

    func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.startOfDay(for: date(y, m, d)) }

    /// `XCTUnwrap` takes an autoclosure, which can't hold an `await`.
    func unwrapped<T>(_ value: T?, file: StaticString = #filePath, line: UInt = #line) throws -> T {
        try XCTUnwrap(value, file: file, line: line)
    }
}

@MainActor
final class CaptureIntakeTests: IntakeTestCase {
    func testSentenceBecomesOneInboxSuggestion() async throws {
        let store = makeStore()
        let key = "intent:fixed-key-1"
        let added = await makeIntake(store: store).intake(request("2 hours fixing the gutter at Oak St yesterday", key: key))
        let s = try XCTUnwrap(added)
        XCTAssertEqual(store.pending.count, 1)
        XCTAssertEqual(s.sourceKey, key)
        XCTAssertEqual(s.kind, .intent)
        XCTAssertEqual(s.kind.entrySource, .intent)
        XCTAssertEqual(s.proposedPropertyId, oak.id)
        XCTAssertEqual(s.proposedHours, 2.0)
        XCTAssertEqual(s.hoursBasis, .stated)
        XCTAssertEqual(s.proposedCategory, .repairs)
        XCTAssertEqual(s.start, day(2026, 12, 11))
        XCTAssertEqual(s.detectedAt, now)
        XCTAssertEqual(s.sourceText, "2 hours fixing the gutter at Oak St yesterday")
        XCTAssertNil(s.proposedParticipant)
        XCTAssertTrue(s.isPending)
        XCTAssertFalse(InboxLogic.badges(for: s).notSure)
    }

    func testNoPropertyMatchLeavesPropertyEmpty() async throws {
        let store = makeStore()
        let intake = makeIntake(store: store)
        let s = try unwrapped(await intake.intake(request("2 hours fixing the gutter at Elm Ave")))
        XCTAssertNil(s.proposedPropertyId)
        // A named property that isn't on the list is never created or guessed.
        let named = try unwrapped(await intake.intake(request("2 hours on the gutter at Oak St",
                                                              fields: IntakeFields(propertyName: "Maple Court"))))
        XCTAssertNil(named.proposedPropertyId)
        let matched = try unwrapped(await intake.intake(request("2 hours on the gutter",
                                                                fields: IntakeFields(propertyName: "pine cabin"))))
        XCTAssertEqual(matched.proposedPropertyId, properties[1].id)
        XCTAssertEqual(properties.count, 2)
    }

    func testNoHoursStaysNilNeverAZeroOrDefault() async throws {
        let store = makeStore()
        let intake = makeIntake(store: store)
        let s = try unwrapped(await intake.intake(request("fixed the gutter at Oak St")))
        XCTAssertNil(s.proposedHours)
        XCTAssertEqual(s.hoursBasis, .none)
        XCTAssertTrue(InboxLogic.badges(for: s).needsHours)
        // Fields outside the app's limits are dropped, not clamped.
        for bad in [0, -1, 30, .nan] as [Double] {
            let t = try unwrapped(await intake.intake(request("fixed the gutter at Oak St", fields: IntakeFields(hours: bad))))
            XCTAssertNil(t.proposedHours, "\(bad)")
        }
        let ok = try unwrapped(await intake.intake(request("fixed the gutter at Oak St", fields: IntakeFields(hours: 1.5))))
        XCTAssertEqual(ok.proposedHours, 1.5)
        XCTAssertEqual(ok.hoursBasis, .stated)
    }

    func testFutureDateFallsBackToTheReceivedDay() async throws {
        let store = makeStore()
        let intake = makeIntake(store: store)
        let received = day(2026, 12, 12)
        for text in ["next Tuesday clean the gutters at Oak St, 2 hours", "tomorrow 2 hours at Oak St",
                     "this coming Friday showing at Oak St"] {
            let s = try unwrapped(await intake.intake(request(text)))
            XCTAssertEqual(s.start, received, text)
        }
        // No date at all: the received day.
        let none = try unwrapped(await intake.intake(request("2 hours at Oak St")))
        XCTAssertEqual(none.start, received)
        // A structured future day is dropped; a past one is kept.
        let future = try unwrapped(await intake.intake(request("2 hours at Oak St", fields: IntakeFields(date: date(2026, 12, 14)))))
        XCTAssertEqual(future.start, received)
        let past = try unwrapped(await intake.intake(request("2 hours at Oak St", fields: IntakeFields(date: date(2026, 12, 9)))))
        XCTAssertEqual(past.start, day(2026, 12, 9))
        // Received late at night in the device time zone: that day, not the UTC day.
        let lateNight = date(2026, 12, 11, 23)
        let late = try unwrapped(await intake.intake(request("2 hours at Oak St", at: lateNight)))
        XCTAssertEqual(late.start, day(2026, 12, 11))
    }

    func testDateResolverNeverResolvesADayAhead() {
        for text in ["next tuesday", "tomorrow", "next week", "this coming friday", "upcoming saturday"] {
            XCTAssertNil(NoteDateResolver.resolve(text, now: now, calendar: calendar), text)
        }
        XCTAssertEqual(NoteDateResolver.resolve("on tuesday", now: now, calendar: calendar), day(2026, 12, 8))
        XCTAssertEqual(NoteDateResolver.resolve("last tuesday", now: now, calendar: calendar), day(2026, 12, 8))
    }

    func testSpouseMentionBecomesSpouseWithTrackingOnAndOff() async throws {
        let on = try unwrapped(await makeIntake(store: makeStore(), spouseTracking: true)
            .intake(request("my wife spent 3 hours showing Oak St")))
        XCTAssertEqual(on.proposedParticipant, .spouse)
        XCTAssertEqual(on.proposedHours, 3)

        let offStore = SuggestionStore(userId: profileId + "-off", baseDirectory: baseDir)
        let off = try unwrapped(await makeIntake(store: offStore, spouseTracking: false)
            .intake(request("my wife spent 3 hours showing Oak St")))
        XCTAssertEqual(off.proposedParticipant, .spouse, "Spouse stays Spouse with tracking off")

        // The owner was there: Self (nil).
        let me = try unwrapped(await makeIntake(store: makeStore()).intake(request("me and my wife spent 3 hours at Oak St")))
        XCTAssertNil(me.proposedParticipant)
        // A structured person wins.
        let field = try unwrapped(await makeIntake(store: makeStore())
            .intake(request("3 hours at Oak St", fields: IntakeFields(person: .spouse))))
        XCTAssertEqual(field.proposedParticipant, .spouse)
    }

    func testSpouseItemWithTrackingOffCannotBeConfirmedUntilAPersonIsPicked() async throws {
        let viewModel = AppViewModel()
        viewModel.suppressCelebrations = true
        viewModel.addProperty(name: "Oak St", address: "12 Oak St", type: .ltr)
        properties = viewModel.properties
        let store = makeStore()
        let s = try unwrapped(await makeIntake(store: store, spouseTracking: false)
            .intake(request("my wife spent 3 hours fixing the gutter at Oak St")))
        XCTAssertEqual(s.proposedParticipant, .spouse)

        let blocked = viewModel.confirm(s, store: store, spouseTracking: false, now: now)
        XCTAssertEqual(blocked, .needsInput(missing: [.person]))
        XCTAssertTrue(viewModel.timeEntries.isEmpty, "Never moved to Self silently")
        XCTAssertTrue(store.suggestion(forKey: s.sourceKey)?.isPending ?? false)

        // The Inbox asks for a person too.
        let inbox = InboxViewModel(app: viewModel, storeProvider: { store }, spouseTracking: { false })
        XCTAssertTrue(inbox.missingFields(s, edits: SuggestionEdits()).contains(.person))
        XCTAssertFalse(inbox.missingFields(s, edits: SuggestionEdits(participant: .selfParticipant)).contains(.person))
        XCTAssertFalse(inbox.missingFields(s, edits: SuggestionEdits(participant: .spouse)).contains(.person),
                       "An explicit pick, Spouse included, is the user's choice")

        // The user picks Me: saved as Self.
        let picked = viewModel.confirm(s, edits: SuggestionEdits(participant: .selfParticipant), store: store,
                                       spouseTracking: false, now: now)
        XCTAssertNotNil(picked.entryId)
        XCTAssertEqual(viewModel.timeEntries.first?.participant, .selfParticipant)
    }

    func testSpouseItemWithTrackingOnConfirmsAsSpouse() async throws {
        let viewModel = AppViewModel()
        viewModel.suppressCelebrations = true
        viewModel.addProperty(name: "Oak St", address: "12 Oak St", type: .ltr)
        properties = viewModel.properties
        let store = makeStore()
        let s = try unwrapped(await makeIntake(store: store).intake(request("my wife spent 3 hours fixing the gutter at Oak St")))
        let result = viewModel.confirm(s, store: store, spouseTracking: true, now: now)
        XCTAssertNotNil(result.entryId)
        XCTAssertEqual(viewModel.timeEntries.first?.participant, .spouse)
    }

    func testDuplicateKeyAddsNothing() async throws {
        let store = makeStore()
        let intake = makeIntake(store: store)
        let first = request("2 hours fixing the gutter at Oak St", key: "intent:same")
        let firstAdded = await intake.intake(first)
        XCTAssertNotNil(firstAdded)
        let again = await intake.submit(first)
        XCTAssertEqual(again, .duplicate)
        let reworded = await intake.intake(request("different words", key: "intent:same"))
        XCTAssertNil(reworded)
        XCTAssertEqual(store.suggestions.count, 1)
        XCTAssertEqual(store.suggestions.first?.title, "2 hours fixing the gutter at Oak St")
        // A dismissed key never comes back.
        store.dismiss(key: "intent:same", reason: .notLandlordWork)
        let afterDismiss = await intake.submit(first)
        XCTAssertEqual(afterDismiss, .duplicate)
        XCTAssertEqual(store.pending.count, 0)
    }

    func testControlAndBidiCharactersAreStrippedAndTextIsCapped() async throws {
        let store = makeStore()
        let intake = makeIntake(store: store)
        let raw = "\u{202E}2 hours\u{0007} fixing\n\n the\u{2066} gutter\u{200F}\tat Oak St\u{0000}"
        let s = try unwrapped(await intake.intake(request(raw)))
        XCTAssertEqual(s.title, "2 hours fixing the gutter at Oak St")
        XCTAssertEqual(s.sourceText, s.title)
        XCTAssertEqual(s.proposedPropertyId, oak.id)
        for scalar in s.title.unicodeScalars {
            XCTAssertFalse(IntakeText.bidiControls.contains(scalar))
            XCTAssertNotEqual(scalar.properties.generalCategory, .control)
        }
        let long = String(repeating: "a", count: 1_500)
        let capped = try unwrapped(await intake.intake(request(long)))
        XCTAssertEqual(capped.title.count, 1_000)
        XCTAssertEqual(capped.sourceText?.count, 1_000)
        // Nothing left after cleaning: nothing added.
        let empty = await intake.submit(request("\u{202E}\u{0007}  \n"))
        XCTAssertEqual(empty, .emptyText)
        XCTAssertEqual(store.suggestions.count, 2)
    }

    func testOfflineRulesOnlyPathAndBoundedModel() async throws {
        // Rules only.
        let rules = try unwrapped(await makeIntake(store: makeStore()).intake(request("2 hours fixing the gutter at Oak St yesterday")))
        XCTAssertEqual(rules.tier, .rules)
        XCTAssertEqual(rules.proposedHours, 2)

        // A model that never answers (or no network for PCC): the rules' answer stands, fast.
        let chain = NoteReaderChain(onDevice: NeverAnswersBackend(),
                                    pcc: UnavailableNoteBackend(tier: .pcc, reason: .disabledByFlag),
                                    pccGate: PCCGate(isFlagEnabled: { false }),
                                    onDeviceTimeout: 0.3, cooldown: NoteModelCooldown(), cache: NoteReadCache(),
                                    overallCap: 0.5)
        let store = SuggestionStore(userId: profileId + "-chain", baseDirectory: baseDir)
        let started = Date()
        let s = try unwrapped(await makeIntake(store: store, reader: ChainIntakeReader(chain: chain))
            .intake(request("2 hours fixing the gutter at Oak St yesterday")))
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
        XCTAssertEqual(s.proposedPropertyId, oak.id)
        XCTAssertEqual(s.proposedHours, 2)
        XCTAssertEqual(s.start, day(2026, 12, 11))

        // The intent's own reader never asks PCC.
        let intentChain = ChainIntakeReader.onDeviceOnly(budget: 2).chain
        XCTAssertFalse(intentChain.pccAvailability().isAvailable)
        XCTAssertLessThanOrEqual(intentChain.overallCap, 2)
    }

    func testIntakeNeverWritesATimeEntry() async throws {
        let (viewModel, _) = makeViewModel()
        let before = viewModel.timeEntries.count
        let store = makeStore()
        properties = viewModel.properties
        let intake = CaptureIntake(store: { store }, properties: { viewModel.properties }, entries: { viewModel.timeEntries },
                                   spouseTracking: { true }, reader: RulesIntakeReader(), now: { self.now }, calendar: calendar)
        for text in ["2 hours fixing the gutter at Oak St yesterday", "1 hour at Oak", "my wife 3 hours showing Oak"] {
            let added = await intake.intake(request(text))
            XCTAssertNotNil(added)
        }
        XCTAssertEqual(viewModel.timeEntries.count, before)
        XCTAssertEqual(store.pending.count, 3)
    }

    func testSourceKeyRoundTripsUnchangedToTheConfirmedEntryId() async throws {
        let viewModel = AppViewModel()
        viewModel.suppressCelebrations = true
        viewModel.addProperty(name: "Oak St", address: "12 Oak St", type: .ltr)
        properties = viewModel.properties
        let store = makeStore()
        for key in ["agent:3F2504E0-4F89-11D3-9A0C-0305E82C3301", "intent:0a1b", "share:ABC def/ü"] {
            let s = try unwrapped(await makeIntake(store: store)
                .intake(request("2 hours fixing the gutter at Oak St", key: key)))
            XCTAssertEqual(s.sourceKey, key)
            let result = viewModel.confirm(s, store: store, spouseTracking: true, now: now)
            let entryId = try XCTUnwrap(result.entryId)
            XCTAssertEqual(entryId, CaptureIdentity.entryId(profileId: profileId, sourceKey: key))
            let entry = try XCTUnwrap(viewModel.timeEntries.first { $0.id == entryId })
            XCTAssertEqual(entry.sourceKey, key)
        }
    }

    func testConfirmWritesSourceFieldsAndKeepsTextOutOfNotes() async throws {
        let viewModel = AppViewModel()
        viewModel.suppressCelebrations = true
        viewModel.addProperty(name: "Oak St", address: "12 Oak St", type: .ltr)
        properties = viewModel.properties
        let store = makeStore()
        let sent = date(2026, 12, 12, 14)
        let s = try unwrapped(await makeIntake(store: store)
            .intake(request("2 hours fixing the gutter at Oak St", source: .shareSheet(appBundleId: "com.apple.mobilenotes"),
                            key: "share:k1", at: sent)))
        XCTAssertEqual(s.kind, .share)
        let confirmedAt = date(2026, 12, 12, 16)
        let entryId = try XCTUnwrap(viewModel.confirm(s, store: store, spouseTracking: true, now: confirmedAt).entryId)
        let entry = try XCTUnwrap(viewModel.timeEntries.first { $0.id == entryId })
        XCTAssertEqual(entry.importSource, "share")
        XCTAssertEqual(entry.source, .share)
        XCTAssertEqual(entry.sourceDetail, "com.apple.mobilenotes")
        XCTAssertEqual(entry.sourceKey, "share:k1")
        XCTAssertEqual(entry.detectedAt, sent)
        XCTAssertEqual(entry.confirmedAt, confirmedAt)
        XCTAssertEqual(entry.sourceText, "2 hours fixing the gutter at Oak St")
        XCTAssertEqual(entry.notes, "")
        XCTAssertEqual(entry.hours, 2)

        // sourceText rides iCloud (additive field) and the decoder.
        let record = CloudKitSyncService.record(for: entry, zoneID: .default, appUserId: nil)
        XCTAssertEqual(record[CloudKitSyncService.CaptureEntryField.sourceText] as? String, entry.sourceText)
        XCTAssertEqual(CloudKitSyncService.entry(from: record)?.sourceText, entry.sourceText)
        let data = try JSONEncoder().encode(entry)
        XCTAssertEqual(try JSONDecoder().decode(TimeEntry.self, from: data).sourceText, entry.sourceText)
    }

    func testMuteRulesNeverHideAUserSentItem() async throws {
        let store = makeStore()
        store.addMuteRule(CaptureMuteRule(match: .titleContains, value: "gutter"))
        let s = try unwrapped(await makeIntake(store: store).intake(request("2 hours fixing the gutter at Oak St")))
        XCTAssertTrue(s.isPending)
        XCTAssertNil(InboxLogic.muteRule(forTitleOf: s))
    }

    func testNoProfileAddsNothing() async {
        let outcome = await makeIntake(store: nil).submit(request("2 hours at Oak St"))
        XCTAssertEqual(outcome, .noProfile)
    }

    func testInboxRowAndConfirmLineNameTheSource() async throws {
        let store = makeStore()
        let siri = try unwrapped(await makeIntake(store: store).intake(request("2 hours at Oak St", at: date(2026, 12, 12, 14))))
        XCTAssertEqual(InboxFormat.sourceTagText(siri), "From Siri")
        XCTAssertEqual(InboxFormat.rowTitle(siri, propertyName: "Oak St"), "2 hours at Oak St")
        XCTAssertTrue(InboxFormat.sentFromLine(siri, calendar: calendar).hasPrefix("Sent from Siri · Dec 12, 2:00"))
        let shared = try unwrapped(await makeIntake(store: store)
            .intake(request("1 hour at Oak St", source: .shareSheet(appBundleId: nil))))
        XCTAssertEqual(InboxFormat.sourceTagText(shared), "Shared")
        XCTAssertTrue(InboxFormat.sentFromLine(shared, calendar: calendar).hasPrefix("Sent from another app · "))
        // A source with its own label (the connector's agent) shows it.
        var labelled = shared
        labelled.sourceLabel = "Claude"
        XCTAssertEqual(InboxFormat.sourceTagText(labelled), "From Claude")
        XCTAssertTrue(InboxFormat.sentFromLine(labelled, calendar: calendar).hasPrefix("Sent from Claude · "))
    }
}

// MARK: - The "Log rental work" App Intent

@MainActor
final class LogRentalWorkIntentTests: IntakeTestCase {
    private var savedMakeIntake: (() -> CaptureIntake)!

    override func setUp() async throws {
        try await super.setUp()
        savedMakeIntake = LogRentalWorkIntent.makeIntake
    }

    override func tearDown() async throws {
        LogRentalWorkIntent.makeIntake = savedMakeIntake
        try await super.tearDown()
    }

    func testIntentDoesNotOpenTheApp() {
        XCTAssertFalse(LogRentalWorkIntent.openAppWhenRun)
    }

    func testRunAddsOneIntentItemAndSaysItWaits() async throws {
        let store = makeStore()
        let id = UUID()
        let outcome = await LogRentalWorkIntent.run(text: "2 hours fixing the gutter at Oak St yesterday",
                                                    intake: makeIntake(store: store), id: id, now: now)
        let s = try XCTUnwrap(outcome.suggestion)
        XCTAssertEqual(s.sourceKey, "intent:\(id.uuidString.lowercased())")
        XCTAssertEqual(s.kind, .intent)
        XCTAssertEqual(store.pending.count, 1)
        XCTAssertEqual(LogRentalWorkCopy.dialog(for: outcome), "It’s waiting in your Inbox. It counts after you confirm it.")
    }

    func testEachRunIsItsOwnItem() async {
        let store = makeStore()
        let intake = makeIntake(store: store)
        _ = await LogRentalWorkIntent.run(text: "2 hours at Oak St", intake: intake)
        _ = await LogRentalWorkIntent.run(text: "2 hours at Oak St", intake: intake)
        XCTAssertEqual(store.pending.count, 2)
    }

    func testDialogsForNothingAdded() async {
        let empty = await LogRentalWorkIntent.run(text: " \n ", intake: makeIntake(store: makeStore()))
        let noProfile = await LogRentalWorkIntent.run(text: "2 hours", intake: makeIntake(store: nil))
        XCTAssertEqual(LogRentalWorkCopy.dialog(for: empty),
                       "Nothing was sent. Say what you did, then try again.")
        XCTAssertEqual(LogRentalWorkCopy.dialog(for: noProfile),
                       "Open Dormer once, then try again.")
        XCTAssertEqual(LogRentalWorkCopy.dialog(for: .duplicate), "That’s already in your Inbox.")
        for outcome in [IntakeOutcome.duplicate, .emptyText, .noProfile] {
            let line = LogRentalWorkCopy.dialog(for: outcome).lowercased()
            for banned in ["qualif", "audit-ready", "evidence", "proof", "compliance"] { XCTAssertFalse(line.contains(banned)) }
        }
    }

    func testPerformWritesToTheInboxOnly() async throws {
        let (viewModel, _) = makeViewModel()
        let store = makeStore()
        properties = viewModel.properties
        LogRentalWorkIntent.makeIntake = { [unowned self] in self.makeIntake(store: store) }
        let intent = LogRentalWorkIntent(text: "2 hours fixing the gutter at Oak St yesterday")
        _ = try await intent.perform()
        XCTAssertEqual(store.pending.count, 1)
        XCTAssertEqual(store.pending.first?.kind, .intent)
        XCTAssertTrue(store.pending.first?.sourceKey.hasPrefix("intent:") ?? false)
        XCTAssertTrue(viewModel.timeEntries.isEmpty)
    }
}

// MARK: - The share-sheet outbox

@MainActor
final class IntakeOutboxDrainTests: IntakeTestCase {
    var container: URL!

    override func setUp() async throws {
        try await super.setUp()
        container = baseDir.appendingPathComponent("group", isDirectory: true)
    }

    private var outbox: AppGroupDropBox { IntakeOutbox.box(in: container) }

    @discardableResult
    private func share(_ text: String, id: UUID = UUID()) throws -> (UUID, URL) {
        let url = try outbox.drop(PendingIntake(text: IntakeText.clean(text), source: PendingIntake.shareSource, receivedAt: now),
                                  profileId: nil, id: id, now: now)
        return (id, url)
    }

    func testDrainIngestsThenDeletesTheFile() async throws {
        let store = makeStore()
        let (id, url) = try share("2 hours fixing the gutter at Oak St yesterday")
        let result = await IntakeOutboxDrainer(outbox: outbox, intake: makeIntake(store: store)).drain()
        XCTAssertEqual(result.added, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertTrue(outbox.pendingFiles().isEmpty)
        let s = try XCTUnwrap(store.suggestion(forKey: IntakeOutbox.sourceKey(for: id)))
        XCTAssertEqual(s.kind, .share)
        XCTAssertEqual(s.proposedPropertyId, oak.id)
        XCTAssertEqual(s.proposedHours, 2)
        XCTAssertEqual(s.detectedAt, now)
    }

    func testCrashBeforeDeleteNeverDoublesTheItem() async throws {
        let store = makeStore()
        let (_, url) = try share("2 hours at Oak St")
        let saved = try Data(contentsOf: url)
        let drainer = IntakeOutboxDrainer(outbox: outbox, intake: makeIntake(store: store))
        _ = await drainer.drain()
        // As if the process died after ingest but before the delete: the file is still there.
        try saved.write(to: url)
        let again = await drainer.drain()
        XCTAssertEqual(again.added, 0)
        XCTAssertEqual(again.duplicates, 1)
        XCTAssertEqual(store.suggestions.count, 1)
        XCTAssertTrue(outbox.pendingFiles().isEmpty)
    }

    func testNoProfileKeepsTheFileForLater() async throws {
        let (_, url) = try share("2 hours at Oak St")
        let result = await IntakeOutboxDrainer(outbox: outbox, intake: makeIntake(store: nil)).drain()
        XCTAssertEqual(result.waiting, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        // A profile appears: it goes in.
        let store = makeStore()
        let later = await IntakeOutboxDrainer(outbox: outbox, intake: makeIntake(store: store)).drain()
        XCTAssertEqual(later.added, 1)
        XCTAssertTrue(outbox.pendingFiles().isEmpty)
    }

    func testUnreadableAndEmptyFilesAreDiscarded() async throws {
        try FileManager.default.createDirectory(at: outbox.directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: outbox.directory.appendingPathComponent("0-bad.json"))
        try share("   ")
        let store = makeStore()
        let result = await IntakeOutboxDrainer(outbox: outbox, intake: makeIntake(store: store)).drain()
        XCTAssertEqual(result.discarded, 2)
        XCTAssertTrue(outbox.pendingFiles().isEmpty)
        XCTAssertTrue(store.suggestions.isEmpty)
    }

    func testSeveralSharesDrainOldestFirst() async throws {
        let store = makeStore()
        try share("1 hour at Oak St")
        try share("2 hours at Pine Cabin")
        let result = await IntakeOutboxDrainer(outbox: outbox, intake: makeIntake(store: store)).drain()
        XCTAssertEqual(result.added, 2)
        XCTAssertEqual(store.pending.count, 2)
    }
}
