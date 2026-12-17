import XCTest
@testable import LandlordHours

// MARK: - AI assistants: what an assistant sends becomes an Inbox item (spec §6.2)

@MainActor
final class AgentIntakeTests: IntakeTestCase {
    private func agentRequest(_ text: String, fields: IntakeFields = IntakeFields(), id: UUID = UUID()) -> IntakeRequest {
        request(text, fields: fields, source: .agent(label: "Claude", entryId: id), key: IntakeSource.agentKey(id))
    }

    func testAgentKeyRoundTrips() {
        let id = UUID()
        let key = IntakeSource.agentKey(id)
        XCTAssertEqual(key, "agent:\(id.uuidString.lowercased())")
        XCTAssertEqual(IntakeSource.agentEntryId(fromKey: key), id)
        XCTAssertNil(IntakeSource.agentEntryId(fromKey: "intent:\(id.uuidString.lowercased())"))
        XCTAssertNil(IntakeSource.agentEntryId(fromKey: "agent:not-a-uuid"))
    }

    func testCompleteItemIsAgentKindWithNoGuesses() async throws {
        let store = makeStore()
        let s = try unwrapped(await makeIntake(store: store).intake(agentRequest(
            "2 hours of repairs at Oak St today",
            fields: IntakeFields(date: now, hours: 2, propertyName: "Oak St", category: .repairs))))
        XCTAssertEqual(s.kind, .agent)
        XCTAssertEqual(s.kind.entrySource, .agent)
        XCTAssertEqual(s.proposedPropertyId, oak.id)
        XCTAssertEqual(s.proposedCategory, .repairs)
        XCTAssertEqual(s.proposedHours, 2)
        XCTAssertNil(s.guessedFields, "nothing was guessed, so nothing is outlined")
        XCTAssertTrue(s.kind.isUserSent)
    }

    func testUnknownRentalAndKindAreGuessedAndMarked() async throws {
        let store = makeStore()
        let s = try unwrapped(await makeIntake(store: store).intake(agentRequest(
            "Spent the afternoon at my place up north",
            fields: IntakeFields(hours: 1.5, propertyName: "my place up north"))))
        XCTAssertNotNil(s.proposedPropertyId, "an assistant's item always arrives with a rental")
        XCTAssertNotNil(s.proposedCategory, "and with a kind of work")
        XCTAssertEqual(s.guessedFields, [.property, .category])
    }

    func testGuessUsesTheMostLoggedRental() async throws {
        let pine = properties[1]
        let entries = (0..<3).map { i in
            TimeEntry(propertyId: pine.id, participant: .selfParticipant, category: .leasing, hours: 1,
                      date: now.addingTimeInterval(Double(-i) * 86_400))
        }
        let s = try unwrapped(await makeIntake(store: makeStore(), entries: entries).intake(agentRequest(
            "Spent the afternoon at my place up north", fields: IntakeFields(hours: 1))))
        XCTAssertEqual(s.proposedPropertyId, pine.id)
        XCTAssertEqual(s.proposedCategory, .leasing, "the kind the user logs most at that rental")
        XCTAssertEqual(s.guessedFields, [.property, .category])
    }

    func testNamedRentalIsNotAGuessEvenWhenTheFieldIsLoose() async throws {
        let s = try unwrapped(await makeIntake(store: makeStore()).intake(agentRequest(
            "Fixed the sink", fields: IntakeFields(hours: 1, propertyName: "the Oak St unit", category: .repairs))))
        XCTAssertEqual(s.proposedPropertyId, oak.id)
        XCTAssertFalse(s.guessedFields?.contains(.property) ?? false)
    }

    func testSameItemTwiceIsOneSuggestion() async throws {
        let store = makeStore()
        let intake = makeIntake(store: store)
        let id = UUID()
        _ = await intake.intake(agentRequest("2 hours at Oak St", fields: IntakeFields(hours: 2), id: id))
        _ = await intake.intake(agentRequest("2 hours at Oak St", fields: IntakeFields(hours: 2), id: id))
        XCTAssertEqual(store.pending.count, 1)
    }

    func testLabelIsCleaned() {
        XCTAssertEqual(IntakeSource.cleanLabel(""), "AI assistant")
        XCTAssertEqual(IntakeSource.cleanLabel("  Claude  "), "Claude")
        XCTAssertLessThanOrEqual(IntakeSource.cleanLabel(String(repeating: "x", count: 200)).count, 40)
    }
}

// MARK: - AgentGuess

final class AgentGuessTests: XCTestCase {
    let oak = RentalProperty(name: "Oak St", address: "12 Oak St", propertyType: .ltr)
    let pine = RentalProperty(name: "Pine Cabin", address: "4 Pine Rd", propertyType: .str)
    let now = Date(timeIntervalSince1970: 1_797_000_000)

    func entry(_ p: RentalProperty, _ c: ActivityCategory = .repairs, daysAgo: Double = 1) -> TimeEntry {
        TimeEntry(propertyId: p.id, participant: .selfParticipant, category: c, hours: 1, date: now.addingTimeInterval(-daysAgo * 86_400))
    }

    func testNoRentalsNoGuess() {
        XCTAssertNil(AgentGuess.property(named: "Oak", text: "", properties: [], entries: [], now: now))
    }

    func testWordOverlapWins() {
        XCTAssertEqual(AgentGuess.property(named: "the cabin", text: "", properties: [oak, pine], entries: [], now: now), pine.id)
        XCTAssertEqual(AgentGuess.property(named: nil, text: "painted at oak", properties: [oak, pine], entries: [], now: now), oak.id)
    }

    func testNoiseWordsDoNotMatch() {
        // "St" is in Oak St, but it says nothing about which rental.
        let guess = AgentGuess.property(named: "Main St", text: "", properties: [oak, pine], entries: [entry(pine)], now: now)
        XCTAssertEqual(guess, pine.id)
    }

    func testOnlyRental() {
        XCTAssertEqual(AgentGuess.property(named: "somewhere", text: "", properties: [pine], entries: [], now: now), pine.id)
    }

    func testRecentBeatsOlder() {
        let entries = [entry(oak, daysAgo: 200), entry(oak, daysAgo: 201), entry(pine, daysAgo: 3)]
        XCTAssertEqual(AgentGuess.property(named: nil, text: "", properties: [oak, pine], entries: entries, now: now), pine.id)
    }

    func testOlderHistoryThenFirstInList() {
        XCTAssertEqual(AgentGuess.property(named: nil, text: "", properties: [oak, pine], entries: [entry(pine, daysAgo: 300)], now: now), pine.id)
        XCTAssertEqual(AgentGuess.property(named: nil, text: "", properties: [oak, pine], entries: [], now: now), oak.id)
    }

    func testCategory() {
        let entries = [entry(oak, .leasing), entry(oak, .leasing), entry(pine, .repairs), entry(pine, .repairs), entry(pine, .repairs)]
        XCTAssertEqual(AgentGuess.category(propertyId: oak.id, entries: entries), .leasing)
        XCTAssertEqual(AgentGuess.category(propertyId: UUID(), entries: entries), .repairs)
        XCTAssertEqual(AgentGuess.category(propertyId: nil, entries: []), .management)
    }
}

// MARK: - Collector: server fields → intake fields

@MainActor
final class AgentCollectorMappingTests: XCTestCase {
    func testDayIsNoonInTheDeviceCalendar() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Pacific/Honolulu")!
        let date = try XCTUnwrap(AgentInboxCollector.day("2026-12-15", calendar: calendar))
        let parts = calendar.dateComponents([.year, .month, .day, .hour], from: date)
        XCTAssertEqual([parts.year, parts.month, parts.day, parts.hour], [2026, 12, 15, 12])
        XCTAssertNil(AgentInboxCollector.day("15/12/2026", calendar: calendar))
        XCTAssertNil(AgentInboxCollector.day("", calendar: calendar))
    }

    func testEveryCategoryKeyMaps() {
        let keys = ["repairs", "management", "leasing", "bookkeeping", "legal", "insurance", "travel", "renovations",
                    "investing", "financing", "contract_negotiation"]
        XCTAssertEqual(Set(keys.compactMap(AgentInboxCollector.category)).count, keys.count)
        XCTAssertEqual(AgentInboxCollector.category("contract_negotiation"), .contractNegotiation)
        XCTAssertNil(AgentInboxCollector.category("gardening"))
    }

    func testFields() {
        let collector = AgentInboxCollector(defaults: UserDefaults(suiteName: "agent-mapping-\(UUID())")!)
        let entry = ConnectEntry(id: UUID(), state: "pending", text: "x",
                                 fields: .init(date: "2026-12-15", hours: 2, property: "Maple St", category: "repairs"),
                                 person: "spouse", sourceLabel: "Claude", receivedAt: nil, expiresAt: nil)
        let fields = collector.fields(entry)
        XCTAssertEqual(fields.hours, 2)
        XCTAssertEqual(fields.propertyName, "Maple St")
        XCTAssertEqual(fields.category, .repairs)
        XCTAssertEqual(fields.person, .spouse)
        XCTAssertNotNil(fields.date)

        var me = entry
        me.person = "self"
        me.fields = nil
        let bare = collector.fields(me)
        XCTAssertNil(bare.person)
        XCTAssertNil(bare.date)
        XCTAssertNil(bare.category)
    }

    func testEntryWireFormatDecodes() throws {
        let json = """
        {"id":"0000c001-0000-4000-8000-000000000001","state":"pending","text":"2 hours of repairs at Maple St",
         "fields":{"date":"2026-12-15","hours":2,"property":"Maple St","category":"repairs"},"person":"self",
         "source_label":"Claude","received_at":"2026-12-15T14:03:11.123Z","first_collected_at":null,
         "expires_at":"2027-03-15T14:03:11Z"}
        """
        let entry = try ConnectAPI.decoder.decode(ConnectEntry.self, from: Data(json.utf8))
        XCTAssertTrue(entry.isOpen)
        XCTAssertEqual(entry.sourceLabel, "Claude")
        XCTAssertNotNil(entry.receivedAt)
        XCTAssertNotNil(entry.expiresAt)
        let resolved = try ConnectAPI.decoder.decode(ConnectEntry.self, from: Data(#"{"id":"0000c001-0000-4000-8000-000000000001","state":"dismissed"}"#.utf8))
        XCTAssertFalse(resolved.isOpen)
    }
}

@MainActor
final class AgentCollectorApplyTests: IntakeTestCase {
    func testOpenEntryAddsThenResolvedDismissalRemovesIt() async throws {
        let store = makeStore()
        let collector = AgentInboxCollector(defaults: UserDefaults(suiteName: "agent-apply-\(UUID())")!)
        collector.intake = { [unowned self] in self.makeIntake(store: store) }
        collector.store = { store }
        let id = UUID()
        let open = ConnectEntry(id: id, state: "pending", text: "2 hours of repairs at Oak St",
                                fields: .init(date: "2026-12-12", hours: 2, property: "Oak St", category: "repairs"),
                                person: "self", sourceLabel: "Claude", receivedAt: now, expiresAt: nil)
        guard case .added(let s) = await collector.apply(open) else { return XCTFail("expected an Inbox item") }
        XCTAssertEqual(s.sourceKey, IntakeSource.agentKey(id))
        XCTAssertEqual(s.proposedPropertyId, oak.id)
        guard case .known = await collector.apply(open) else { return XCTFail("the second collect is a duplicate") }

        let gone = ConnectEntry(id: id, state: "dismissed", text: nil, fields: nil, person: nil, sourceLabel: nil,
                                receivedAt: nil, expiresAt: nil)
        _ = await collector.apply(gone)
        XCTAssertFalse(store.suggestion(forKey: IntakeSource.agentKey(id))?.isPending ?? true)
    }
}

// MARK: - Resolve outbox

@MainActor
final class AgentResolveOutboxTests: XCTestCase {
    func testConfirmedWinsAndRestoreClears() {
        let outbox = AgentResolveOutbox(defaults: UserDefaults(suiteName: "agent-outbox-\(UUID())")!)
        let id = UUID()
        let key = IntakeSource.agentKey(id)
        outbox.record(key: key, resolution: .confirmed)
        outbox.record(key: key, resolution: .dismissed)
        XCTAssertEqual(outbox.pending[id.uuidString.lowercased()], "confirmed")

        let other = UUID()
        outbox.record(key: IntakeSource.agentKey(other), resolution: .dismissed)
        XCTAssertEqual(outbox.pending[other.uuidString.lowercased()], "dismissed")
        outbox.record(key: IntakeSource.agentKey(other), resolution: .restored)
        XCTAssertNil(outbox.pending[other.uuidString.lowercased()])

        outbox.record(key: "cal:not-an-agent-item", resolution: .confirmed)
        XCTAssertEqual(outbox.pending.count, 1)
    }
}

@MainActor
final class AgentResolveDelayTests: XCTestCase {
    func testNothingIsSentInsideTheUndoWindow() {
        let outbox = AgentResolveOutbox(defaults: UserDefaults(suiteName: "agent-delay-\(UUID())")!)
        var clock = Date(timeIntervalSince1970: 1_000_000)
        outbox.now = { clock }
        let id = UUID()
        outbox.record(key: IntakeSource.agentKey(id), resolution: .dismissed)
        XCTAssertTrue(outbox.due().isEmpty, "a collect right after a dismissal must not send it (Undo is still open)")
        clock = clock.addingTimeInterval(3)
        XCTAssertTrue(outbox.due().isEmpty)
        clock = clock.addingTimeInterval(4)
        XCTAssertEqual(outbox.due().map(\.id), [id.uuidString.lowercased()])
        outbox.record(key: IntakeSource.agentKey(id), resolution: .restored)
        XCTAssertTrue(outbox.due().isEmpty, "Undo removes the report")
    }
}

final class ConnectKeyAdoptionTests: XCTestCase {
    func testAdoptsADifferentICloudKeyOnly() {
        let defaults = UserDefaults(suiteName: "agent-adopt-\(UUID())")!
        let shared = ConnectIdentity.newRecordSetKey()
        XCTAssertFalse(ConnectIdentity.adoptICloudKey(sent: shared, defaults: defaults, iCloudKey: { shared }))
        XCTAssertFalse(ConnectIdentity.adoptICloudKey(sent: shared, defaults: defaults, iCloudKey: { nil }))
        XCTAssertFalse(ConnectIdentity.adoptICloudKey(sent: shared, defaults: defaults, iCloudKey: { "junk" }))
        XCTAssertTrue(ConnectIdentity.adoptICloudKey(sent: ConnectIdentity.newRecordSetKey(), defaults: defaults, iCloudKey: { shared }))
        XCTAssertEqual(defaults.string(forKey: ConnectIdentity.recordSetKeyName), shared)
    }
}

// MARK: - Links, keys, nonces

@MainActor
final class AgentLinkAndIdentityTests: XCTestCase {
    func testInboxItemLink() throws {
        let key = "agent:0000c001-0000-4000-8000-000000000001"
        XCTAssertEqual(InboxItemLink.key(in: try XCTUnwrap(URL(string: "dormer://inbox?item=\(key)"))), key)
        XCTAssertEqual(InboxItemLink.key(in: try XCTUnwrap(URL(string: "landlordhours://inbox?item=\(key)"))), key)
        XCTAssertNil(InboxItemLink.key(in: try XCTUnwrap(URL(string: "dormer://inbox"))))
        XCTAssertNil(InboxItemLink.key(in: try XCTUnwrap(URL(string: "https://example.com/inbox?item=\(key)"))))
    }

    private func agentSuggestion(_ key: String) -> Suggestion {
        let now = Date()
        return Suggestion(sourceKey: key, kind: .agent, detectedAt: now, start: now, end: now.addingTimeInterval(3600),
                          title: "x", externalId: nil, containerId: nil, proposedPropertyId: nil, proposedCategory: nil,
                          proposedHours: 1, hoursBasis: .stated, confidence: 0.9, tier: .rules, isBackfill: false)
    }

    func testNotificationLinkNamesTheItemOnlyWhenThereIsOne() {
        let one = agentSuggestion("agent:a")
        XCTAssertEqual(AgentNotificationCopy.link(for: [one]).absoluteString, "dormer://inbox?item=agent:a")
        XCTAssertEqual(InboxItemLink.key(in: AgentNotificationCopy.link(for: [one, agentSuggestion("agent:b")])), nil)
    }

    func testRecordSetKeyShape() {
        let key = ConnectIdentity.newRecordSetKey()
        XCTAssertEqual(key.count, 43)
        XCTAssertTrue(ConnectIdentity.isValidKey(key))
        XCTAssertEqual(ConnectIdentity.decodeBase64url(key)?.count, 32)
        XCTAssertFalse(ConnectIdentity.isValidKey("short"))
        XCTAssertFalse(ConnectIdentity.isValidKey(String(repeating: "+", count: 43)))
        XCTAssertNotEqual(key, ConnectIdentity.newRecordSetKey())
    }

    func testRecordSetKeyIsStableAndSharedThroughICloud() {
        let defaults = UserDefaults(suiteName: "agent-key-\(UUID())")!
        let kvs = NSUbiquitousKeyValueStore.default
        let saved = kvs.string(forKey: ConnectIdentity.recordSetKeyName)
        defer { kvs.set(saved, forKey: ConnectIdentity.recordSetKeyName) }
        kvs.removeObject(forKey: ConnectIdentity.recordSetKeyName)
        let first = ConnectIdentity.recordSetKey(store: kvs, defaults: defaults)
        XCTAssertEqual(ConnectIdentity.recordSetKey(store: kvs, defaults: defaults), first)
        XCTAssertTrue(ConnectIdentity.isValidKey(first))
    }

    func testAppleNonceHashIsLowercaseSHA256Hex() {
        // SHA-256("abc")
        XCTAssertEqual(ConnectIdentity.appleNonceHash("abc"),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let nonce = ConnectIdentity.newNonce()
        XCTAssertGreaterThanOrEqual(nonce.count, 32)
        XCTAssertNotEqual(nonce, ConnectIdentity.newNonce())
    }
}

// MARK: - Summary: the app's numbers, as the engine computes them (spec §4.4)

final class ConnectSummaryTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return c
    }()
    lazy var now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 9))!
    let ltr = RentalProperty(name: "Maple St", address: "18 Maple St", propertyType: .ltr)
    let str = RentalProperty(name: "Pine Cabin", address: "4 Pine Rd", propertyType: .str)

    func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }

    func entries(_ p: RentalProperty, _ who: Participant, total: Double, year: Int = 2026) -> [TimeEntry] {
        // Spread over days so no single entry is unusual; 10h each, remainder last.
        var left = total
        var out: [TimeEntry] = []
        var d = 1
        while left > 0 {
            let h = min(10, left)
            out.append(TimeEntry(propertyId: p.id, participant: who, category: .repairs, hours: h,
                                 date: day(year, 1 + (d / 28) % 12, 1 + d % 28)))
            left -= h
            d += 1
        }
        return out
    }

    func input(_ entries: [TimeEntry], properties: [RentalProperty]? = nil, spouse: Bool = true, grouping: Bool = false,
               other: Double = 0, reps: Participant = .selfParticipant, test3: Bool? = nil) -> ConnectSummaryInput {
        ConnectSummaryInput(entries: entries, properties: properties ?? [ltr, str], spouseTracking: spouse,
                            groupingElection: grouping, nonREWorkHours: other, repsParticipant: reps,
                            noOneParticipatedMore: { _ in test3 }, inboxWaiting: 2, now: now, calendar: calendar)
    }

    func testShapeAndYears() throws {
        let s = ConnectSummaryBuilder.build(input([]))
        XCTAssertEqual(s.currentTaxYear, 2026)
        XCTAssertEqual(s.years.map(\.taxYear), [2026, 2025])
        XCTAssertEqual(s.years[0].people.map(\.person), ["self", "spouse"])
        XCTAssertEqual(s.timeZone, "America/Los_Angeles")
        XCTAssertEqual(s.inboxWaiting, 2)
        XCTAssertEqual(ConnectSummaryBuilder.build(input([], spouse: false)).years[0].people.map(\.person), ["self"])
    }

    func testREPSEdgeIsMoreThan750AndSpousesNeverCombine() {
        let at = entries(ltr, .selfParticipant, total: 750) + entries(ltr, .spouse, total: 700)
        let s1 = ConnectSummaryBuilder.build(input(at))
        XCTAssertEqual(s1.years[0].people[0].repsHours, 750)
        XCTAssertFalse(s1.years[0].people[0].meets750, "750 exactly is not more than 750")
        XCTAssertFalse(s1.years[0].people[1].meets750)

        let over = entries(ltr, .selfParticipant, total: 750.5)
        XCTAssertTrue(ConnectSummaryBuilder.build(input(over)).years[0].people[0].meets750)
    }

    func testMoreThanHalfOnlyForTheREPSPersonThisYear() {
        let e = entries(ltr, .selfParticipant, total: 800)
        let none = ConnectSummaryBuilder.build(input(e, other: 0))
        XCTAssertEqual(none.years[0].people[0].moreThanHalf,
                       Self.halfString(TaxQualificationEngine.repsStatus(entries: e, participant: .selfParticipant,
                                                                         year: 2026, nonRealEstateHours: 0).moreThanHalfStatus))
        let s = ConnectSummaryBuilder.build(input(e, other: 2000))
        XCTAssertEqual(s.years[0].people[0].moreThanHalf, "not_met")
        XCTAssertEqual(s.years[0].people[1].moreThanHalf, "not_entered", "spouse is not the REPS person")
        XCTAssertEqual(s.years[1].people[0].moreThanHalf, "not_entered", "last year has no other-work number")
        let met = ConnectSummaryBuilder.build(input(e, other: 100))
        XCTAssertEqual(met.years[0].people[0].moreThanHalf, "met")
    }

    static func halfString(_ status: TaxQualificationEngine.MoreThanHalfStatus) -> String {
        switch status {
        case .met: return "met"
        case .notMet: return "not_met"
        case .notEntered: return "not_entered"
        }
    }

    func testMaterialParticipationMatchesTheEngine() {
        let e = entries(str, .selfParticipant, total: 300) + entries(str, .spouse, total: 250) + entries(ltr, .selfParticipant, total: 40)
        let s = ConnectSummaryBuilder.build(input(e))
        let overview = TaxQualificationEngine.materialParticipationOverview(entries: e, properties: [ltr, str], year: 2026,
                                                                            groupingElection: false, noOneParticipatedMore: nil)
        let mp = s.years[0].materialParticipation
        XCTAssertEqual(mp.counted.scope, "property")
        XCTAssertEqual(mp.counted.name, "Pine Cabin")
        XCTAssertEqual(mp.counted.type, "str")
        XCTAssertEqual(mp.counted.hours, ConnectSummaryBuilder.round2(overview.ownerAndSpouseHours))
        XCTAssertEqual(mp.meets500, overview.meets500HourTest)
        XCTAssertTrue(mp.meets500, "550 owner-and-spouse hours at the cabin")
        XCTAssertFalse(mp.meets100, "test 3 needs the other-person answer")
        // A mix of short and long stays: only the short stays count (the engine's rule).
        XCTAssertEqual(mp.properties.first { $0.name == "Pine Cabin" }?.counted, true)
        XCTAssertEqual(mp.properties.first { $0.name == "Maple St" }?.counted, false)
        XCTAssertEqual(mp.properties.first { $0.name == "Maple St" }?.hours, 40)
    }

    func testTest3NeedsTheAnswerAndMoreThan100() {
        let e = entries(ltr, .selfParticipant, total: 100.5)
        XCTAssertTrue(ConnectSummaryBuilder.build(input(e, properties: [ltr], test3: true)).years[0].materialParticipation.meets100)
        XCTAssertFalse(ConnectSummaryBuilder.build(input(e, properties: [ltr], test3: false)).years[0].materialParticipation.meets100)
        let at100 = entries(ltr, .selfParticipant, total: 100)
        XCTAssertFalse(ConnectSummaryBuilder.build(input(at100, properties: [ltr], test3: true)).years[0].materialParticipation.meets100)
    }

    func testGroupingCountsAllRentals() {
        let e = entries(ltr, .selfParticipant, total: 300) + entries(str, .selfParticipant, total: 250)
        let mp = ConnectSummaryBuilder.build(input(e, grouping: true)).years[0].materialParticipation
        XCTAssertEqual(mp.counted.scope, "all_rentals")
        XCTAssertNil(mp.counted.name)
        XCTAssertEqual(mp.counted.hours, 550)
        XCTAssertTrue(mp.meets500)
        XCTAssertTrue(mp.properties.allSatisfy(\.counted))
    }

    func testLastYearIsItsOwn() {
        let e = entries(ltr, .selfParticipant, total: 800, year: 2025)
        let s = ConnectSummaryBuilder.build(input(e))
        XCTAssertEqual(s.years[0].people[0].repsHours, 0)
        XCTAssertEqual(s.years[1].people[0].repsHours, 800)
        XCTAssertTrue(s.years[1].people[0].meets750)
    }

    func testLongNamesFitTheServerLimitInUTF16() {
        let long = RentalProperty(name: String(repeating: "🏠", count: 100), address: "x", propertyType: .ltr)
        let s = ConnectSummaryBuilder.build(input([], properties: [long]))
        let name = s.years[0].materialParticipation.properties[0].name
        XCTAssertLessThanOrEqual(name.utf16.count, 120)
        XCTAssertEqual(name, String(repeating: "🏠", count: 60))
    }

    func testWireKeys() throws {
        let data = try ConnectAPI.encoder.encode(ConnectSummaryBuilder.build(input(entries(ltr, .selfParticipant, total: 12.345))))
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        for key in ["\"schema\":1", "\"computed_at\"", "\"time_zone\"", "\"current_tax_year\":2026", "\"spouse_tracking\"",
                    "\"reps_person\":\"self\"", "\"inbox_waiting\":2", "\"tax_year\"", "\"reps_hours\"", "\"meets_750\"",
                    "\"more_than_half\"", "\"material_participation\"", "\"grouping_election\"", "\"meets_500\"",
                    "\"meets_100\"", "\"test3_other_person_answer\":null", "\"counted\""] {
            XCTAssertTrue(json.contains(key), "missing \(key)")
        }
        XCTAssertFalse(json.contains("meets750"))
        XCTAssertTrue(json.contains("12.35") || json.contains("12.34"), "hours are rounded to 0.01")
    }
}

// MARK: - Retry paths on a stubbed server

/// A fake dormer-connect: each request gets the response the test's handler returns.
final class ConnectStubProtocol: URLProtocol {
    struct Call { var method: String; var path: String; var body: [String: Any] }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var _handler: ((Call) -> (Int, Any))?
    nonisolated(unsafe) private static var _calls: [Call] = []

    static func reset(_ handler: @escaping (Call) -> (Int, Any)) {
        lock.lock(); _handler = handler; _calls = []; lock.unlock()
    }
    static var calls: [Call] { lock.lock(); defer { lock.unlock() }; return _calls }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var bytes = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buffer, maxLength: buffer.count)
                if n <= 0 { break }
                bytes.append(buffer, count: n)
            }
            data = bytes
        }
        let body = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
        let call = Call(method: request.httpMethod ?? "GET", path: request.url?.path ?? "", body: body)
        Self.lock.lock(); Self._calls.append(call); let handler = Self._handler; Self.lock.unlock()
        let (status, json) = handler?(call) ?? (500, ["data": NSNull(), "error": ["code": "x", "message": ""]])
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: (try? JSONSerialization.data(withJSONObject: json)) ?? Data())
        client?.urlProtocolDidFinishLoading(self)
    }

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ConnectStubProtocol.self]
        return URLSession(configuration: config)
    }
}

private func ok(_ data: Any) -> (Int, Any) { (200, ["data": data, "error": NSNull()]) }
private func fail(_ status: Int, _ code: String) -> (Int, Any) { (status, ["data": NSNull(), "error": ["code": code, "message": ""]]) }

private struct SilentNotifier: AgentItemNotifying {
    @MainActor func notify(_ added: [Suggestion]) async {}
}

@MainActor
final class AgentRetryTests: IntakeTestCase {
    private func signedIn(fresh: Bool = true) -> ConnectAccountStore {
        let session = ConnectSession(accessToken: "dca_a", refreshToken: "dcr_a",
                                     accessExpiresAt: fresh ? .distantFuture : .distantPast,
                                     signedInAt: Date(), provider: .google)
        return ConnectAccountStore(testing: .staging, defaults: UserDefaults(suiteName: "agent-retry-\(UUID())")!,
                                   urlSession: ConnectStubProtocol.session(), session: session)
    }

    private func collector(_ account: ConnectAccountStore, store: SuggestionStore) -> AgentInboxCollector {
        let c = AgentInboxCollector(defaults: UserDefaults(suiteName: "agent-retry-c-\(UUID())")!)
        c.account = { account }
        c.intake = { [unowned self] in self.makeIntake(store: store) }
        c.store = { store }
        c.notifier = SilentNotifier()
        return c
    }

    private func openEntry(_ id: UUID) -> [String: Any] {
        ["id": id.uuidString.lowercased(), "state": "pending", "text": "2 hours of repairs at Oak St",
         "fields": ["date": "2026-12-12", "hours": 2, "property": "Oak St", "category": "repairs"],
         "person": "self", "source_label": "Claude", "received_at": "2026-12-12T20:00:00Z",
         "first_collected_at": NSNull(), "expires_at": "2027-02-10T20:00:00Z"]
    }

    func testFailedAckIsSentOnTheNextCollect() async {
        let account = signedIn()
        let store = makeStore()
        let c = collector(account, store: store)
        let id = UUID()
        var ackFails = true
        ConnectStubProtocol.reset { call in
            if call.path.hasSuffix("/entries") {
                return ok(["entries": c.cursor == 0 ? [self.openEntry(id)] : [], "cursor": 7, "more": false])
            }
            if call.path.hasSuffix("/ack") { return ackFails ? fail(503, "unavailable") : ok(["collected": 1]) }
            return ok([:])
        }
        let added = await c.collect(reason: "test")
        XCTAssertEqual(added.count, 1)
        XCTAssertEqual(c.cursor, 7, "the cursor moves on")
        XCTAssertEqual(c.unacked, [id.uuidString.lowercased()], "but the failed ack is kept")

        ackFails = false
        _ = await c.collect(reason: "test")
        XCTAssertEqual(c.unacked, [])
        let acks = ConnectStubProtocol.calls.filter { $0.path.hasSuffix("/ack") }
        XCTAssertEqual(acks.last?.body["ids"] as? [String], [id.uuidString.lowercased()])
    }

    func testAcksGoInChunksOf500() async {
        let account = signedIn()
        let c = collector(account, store: makeStore())
        c.unacked = (0..<1001).map { _ in UUID().uuidString.lowercased() }
        ConnectStubProtocol.reset { call in
            call.path.hasSuffix("/entries") ? ok(["entries": [], "cursor": 0, "more": false]) : ok(["collected": 0])
        }
        _ = await c.collect(reason: "test")
        let sizes = ConnectStubProtocol.calls.filter { $0.path.hasSuffix("/ack") }.map { ($0.body["ids"] as? [Any])?.count ?? 0 }
        XCTAssertEqual(sizes, [500, 500, 1])
        XCTAssertEqual(c.unacked, [])
    }

    func testARefusedResolveChunkDropsOnlyItself() async {
        let account = signedIn()
        let outbox = AgentResolveOutbox(defaults: UserDefaults(suiteName: "agent-retry-o-\(UUID())")!)
        outbox.account = { account }
        var clock = Date(timeIntervalSince1970: 2_000_000)
        outbox.now = { clock }
        let ids = (0..<501).map { _ in UUID() }
        for id in ids { outbox.record(key: IntakeSource.agentKey(id), resolution: .confirmed) }
        clock = clock.addingTimeInterval(60)
        var first = true
        ConnectStubProtocol.reset { call in
            guard call.path.hasSuffix("/resolve") else { return ok([:]) }
            defer { first = false }
            return first ? fail(400, "invalid_request") : fail(503, "unavailable")
        }
        await outbox.flush()
        XCTAssertEqual(outbox.pending.count, 1, "the refused 500 are dropped; the one the network failed on waits")
        XCTAssertEqual(outbox.pending.values.first, "confirmed")
    }

    func testRefusedRefreshSignsOut() async throws {
        let account = signedIn(fresh: false)
        ConnectStubProtocol.reset { call in
            call.path.hasSuffix("/auth/refresh") ? fail(401, "invalid_token") : ok([:])
        }
        do {
            let _: ConnectIgnored = try await account.authorized("GET", "/v1/app/connections")
            XCTFail("expected sign-out")
        } catch let error as ConnectAPIError {
            XCTAssertEqual(error, .signedOut)
        }
        XCTAssertFalse(account.isSignedIn)
        XCTAssertEqual(ConnectStubProtocol.calls.filter { $0.path.hasSuffix("/auth/refresh") }.count, 1)
    }

    func testConcurrentCallersShareOneRefresh() async throws {
        let account = signedIn(fresh: false)
        ConnectStubProtocol.reset { call in
            if call.path.hasSuffix("/auth/refresh") {
                return ok(["access_token": "dca_b", "refresh_token": "dcr_b", "expires_in": 3600])
            }
            return ok(["connections": []])
        }
        async let a: ConnectIgnored = account.authorized("GET", "/v1/app/connections")
        async let b: ConnectIgnored = account.authorized("GET", "/v1/app/connections")
        _ = try await (a, b)
        XCTAssertEqual(ConnectStubProtocol.calls.filter { $0.path.hasSuffix("/auth/refresh") }.count, 1,
                       "a refresh token used twice ends the session on the server")
        XCTAssertTrue(account.isSignedIn)
    }
}

// MARK: - Refresh races (a sign-out or a new sign-in while a refresh is on the wire)

@MainActor
final class ConnectRefreshRaceTests: XCTestCase {
    private func account() -> ConnectAccountStore {
        let session = ConnectSession(accessToken: "dca_old", refreshToken: "dcr_old", accessExpiresAt: .distantPast,
                                     signedInAt: Date(), provider: .google)
        return ConnectAccountStore(testing: .staging, defaults: UserDefaults(suiteName: "refresh-race-\(UUID())")!,
                                   urlSession: ConnectStubProtocol.session(), session: session)
    }

    private let newer = ConnectSession(accessToken: "dca_new", refreshToken: "dcr_new", accessExpiresAt: .distantFuture,
                                       signedInAt: Date(), provider: .apple)

    /// Holds the refresh response until the test has changed the session.
    private func holdRefresh(_ gate: DispatchSemaphore, refused: Bool) {
        ConnectStubProtocol.reset { call in
            if call.path.hasSuffix("/auth/refresh") {
                gate.wait()
                return refused ? fail(401, "invalid_token")
                               : ok(["access_token": "dca_rot", "refresh_token": "dcr_rot", "expires_in": 3600])
            }
            return ok(["connections": []])
        }
    }

    private func waitForRefreshCall() async {
        for _ in 0..<200 where !ConnectStubProtocol.calls.contains(where: { $0.path.hasSuffix("/auth/refresh") }) {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    func testSignOutDuringRefreshSignsTheCallerOut() async {
        let account = account()
        let gate = DispatchSemaphore(value: 0)
        holdRefresh(gate, refused: false)
        let call = Task { () -> ConnectAPIError? in
            do { let _: ConnectIgnored = try await account.authorized("GET", "/v1/app/connections"); return nil }
            catch { return error as? ConnectAPIError }
        }
        await waitForRefreshCall()
        account.replaceSessionForTesting(nil)
        gate.signal()
        let error = await call.value
        XCTAssertEqual(error, .signedOut)
        XCTAssertNil(account.refreshTokenForTesting, "the rotated tokens are never stored over a sign-out")
        XCTAssertFalse(account.isSignedIn)
    }

    func testNewSignInDuringRefreshIsKept() async throws {
        let account = account()
        let gate = DispatchSemaphore(value: 0)
        holdRefresh(gate, refused: false)
        let call = Task { () throws -> ConnectIgnored in try await account.authorized("GET", "/v1/app/connections") }
        await waitForRefreshCall()
        account.replaceSessionForTesting(newer)
        gate.signal()
        _ = try await call.value
        XCTAssertEqual(account.refreshTokenForTesting, "dcr_new", "the old session's rotated tokens never replace a new sign-in")
        XCTAssertTrue(account.isSignedIn)
    }

    func testRefusedOldRefreshLeavesANewSignInSignedIn() async throws {
        let account = account()
        let gate = DispatchSemaphore(value: 0)
        holdRefresh(gate, refused: true)
        let call = Task { () throws -> ConnectIgnored in try await account.authorized("GET", "/v1/app/connections") }
        await waitForRefreshCall()
        account.replaceSessionForTesting(newer)
        gate.signal()
        _ = try? await call.value
        XCTAssertTrue(account.isSignedIn, "a refused refresh of the old session never signs out the new one")
        XCTAssertEqual(account.refreshTokenForTesting, "dcr_new")
    }
}

/// The AI assistants list (redesign 2026-12-16): one row per assistant in a fixed order, a connection
/// tied to its assistant by label, and a connection no assistant owns kept under its own label.
@MainActor
final class AssistantListTests: XCTestCase {
    private func connection(_ label: String, used: Date? = nil) -> ConnectConnection {
        ConnectConnection(id: UUID().uuidString, label: label, defaultPerson: "self",
                          connectedAt: Date(timeIntervalSince1970: 0), lastUsedAt: used)
    }

    func testThreeRowsInOrderWithNoConnections() {
        XCTAssertEqual(AssistantEntry.entries(for: []).map(\.kind.id), ["claude", "chatgpt", "grok"])
        XCTAssertTrue(AssistantEntry.entries(for: []).allSatisfy { $0.connection == nil })
    }

    func testConnectionsMatchByLabelAndUnknownOnesAreKept() {
        let rows = AssistantEntry.entries(for: [connection("Claude Desktop"), connection("ChatGPT"), connection("Perplexity")])
        XCTAssertEqual(rows.map(\.kind.name), ["Claude", "ChatGPT", "Grok", "Perplexity"])
        XCTAssertEqual(rows[0].connection?.label, "Claude Desktop")
        XCTAssertNotNil(rows[1].connection)
        XCTAssertNil(rows[2].connection)
        XCTAssertEqual(rows[3].connection?.label, "Perplexity")
    }

    /// Muse is parked ("Drop Muse for now", 2026-12-16): the page lists exactly the three MCP
    /// assistants, and a grant labelled "Muse" is an unknown connection like any other.
    func testMuseIsParkedOutOfTheList() {
        XCTAssertEqual(AssistantKind.all.map(\.id), ["claude", "chatgpt", "grok"])
        XCTAssertFalse(AssistantKind.all.contains(.muse))
        XCTAssertTrue(AssistantKind.all.allSatisfy { $0.method == .link })
        XCTAssertEqual(AssistantKind.muse.method, .accountKey, "the parked code keeps its key flow")
        let rows = AssistantEntry.entries(for: [connection("Muse")])
        XCTAssertEqual(rows.map(\.title), ["Claude", "ChatGPT", "Grok", "Muse"])
        XCTAssertEqual(rows[3].kind.id, "other.muse")
        XCTAssertFalse(rows.contains { $0.accessibilityID == "assistants.row.muse" })
    }

    func testMuseStepsUseTheAccountPage() {
        let steps = AssistantKind.muse.steps
        XCTAssertEqual(steps.count, 3)
        XCTAssertFalse(steps.joined().localizedCaseInsensitiveContains("link"), "Muse pastes a key, not the link")
        XCTAssertTrue(steps[2].contains("Muse"))
    }

    func testConnectedLine() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(AssistantRow.connectedLine(nil, now: now), "Connected · not used yet")
        let line = AssistantRow.connectedLine(now.addingTimeInterval(-7_200), now: now)
        XCTAssertTrue(line.hasPrefix("Connected · used "), line)
        XCTAssertTrue(line.contains("2"), line)
    }

    func testTwoConnectionsOfOneAssistantEachGetARow() {
        let first = connection("Claude", used: Date()), second = connection("Claude")
        let rows = AssistantEntry.entries(for: [first, second])
        XCTAssertEqual(rows.map(\.title), ["Claude", "Claude · 2", "ChatGPT", "Grok"])
        XCTAssertEqual(rows[0].connection, first)
        XCTAssertEqual(rows[1].connection, second, "the second connection is not dropped")
        XCTAssertEqual(rows.map(\.accessibilityID),
                       ["assistants.row.claude", "assistants.row.claude.2", "assistants.row.chatgpt", "assistants.row.grok"])
        XCTAssertFalse(rows.contains { $0.kind.id == "claude" && $0.connection == nil }, "no Connect row once Claude has a connection")
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count, "row ids are unique")
    }

    func testASecondConnectionShowsItsOwnLabelWhenItDiffers() {
        let rows = AssistantEntry.entries(for: [connection("Claude"), connection("Claude Code")])
        XCTAssertEqual(rows.prefix(2).map(\.title), ["Claude", "Claude Code"])
    }

    func testUnknownConnectionsSharingALabelKeepTheirOwnIds() {
        let a = connection("Perplexity"), b = connection("Perplexity")
        let rows = AssistantEntry.entries(for: [a, b])
        XCTAssertEqual(rows.suffix(2).map(\.title), ["Perplexity", "Perplexity · 2"])
        XCTAssertEqual(rows.suffix(2).map(\.id), [a.id, b.id])
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count)
    }

    func testTileInitialsStayReadableForMonogramTiles() {
        // Connections no listed assistant owns keep the drafting tile's capitals.
        let marks = (AssistantKind.all + [.muse, .other("Perplexity"), .other("Le Chat")]).filter { $0.logo == nil }
            .map { AssistantLogoTile.initials($0.name) }
        XCTAssertEqual(marks, ["MU", "PE", "LE"])
        // No letter that reads as another at tile size (l/I/1, O/0): Vision read "Cl" as "CI".
        XCTAssertFalse(marks.joined().contains { "lI1O0".contains($0) }, marks.joined())
    }

    // MARK: - Official marks (owner decision 2026-12-16)

    /// Every listed assistant carries its official mark (docs/design/third-party-marks.md).
    func testEveryListedAssistantShowsItsOfficialMark() {
        XCTAssertEqual(AssistantKind.claude.logo, .init(asset: "AssistantLogos/claude", plate: .own, edged: false))
        XCTAssertEqual(AssistantKind.chatGPT.logo, .init(asset: "AssistantLogos/chatgpt", plate: .mono, edged: true, markScale: 1.3))
        XCTAssertEqual(AssistantKind.grok.logo, .init(asset: "AssistantLogos/grok", plate: .own, edged: true))
        XCTAssertTrue(AssistantKind.all.allSatisfy { $0.logo != nil }, "a listed assistant has no mark")
        XCTAssertEqual(AssistantKind.all.compactMap { $0.logo?.edged }, [false, true, true])
        XCTAssertNil(AssistantKind.other("Perplexity").logo)
    }

    /// Every declared mark loads from the app's asset catalog, in light and in dark, as a square.
    /// Fails if an image set is renamed, deleted or left out of the build.
    func testEveryOfficialMarkLoadsInBothAppearances() {
        let kinds = AssistantKind.all
        XCTAssertEqual(kinds.compactMap(\.logo).count, 3)
        for kind in kinds {
            guard let asset = kind.logo?.asset else { XCTFail("\(kind.name) has no mark"); continue }
            for style in [UIUserInterfaceStyle.light, .dark] {
                let traits = UITraitCollection(userInterfaceStyle: style)
                guard let image = UIImage(named: asset, in: .main, compatibleWith: traits) else {
                    XCTFail("\(asset) is missing from Assets.xcassets (\(style == .dark ? "dark" : "light"))")
                    continue
                }
                XCTAssertEqual(image.size.width, image.size.height, accuracy: 0.5, "\(asset) should be square")
                XCTAssertGreaterThan(image.size.width, 0)
            }
        }
    }

    /// The Blossom is enlarged only as far as OpenAI's published clear-space box allows: the mark is
    /// 49.3% of the file and 65.3% of the box (OAI_Public_Guidelines_020), so the box must still fit
    /// inside the tile, and the mark must end up within 10 points of Claude's 72% spark.
    func testBlossomScaleKeepsOpenAIsClearSpace() throws {
        let scale = try XCTUnwrap(AssistantKind.chatGPT.logo?.markScale)
        let mark = 0.493 * scale, box = mark / 0.653
        XCTAssertLessThanOrEqual(box, 1.0, "the clear-space box would be cut by the tile")
        XCTAssertGreaterThanOrEqual(mark, 0.62, "the Blossom reads smaller than the other marks")
        XCTAssertEqual(AssistantKind.claude.logo?.markScale, 1)
        XCTAssertEqual(AssistantKind.grok.logo?.markScale, 1)
    }

    /// Parked Muse ships no file (its art stays in AgentScratch): no mark, so its tile is the monogram,
    /// and no "AssistantLogos/muse" set is left in the binary.
    func testParkedMuseFallsBackToTheMonogram() {
        XCTAssertNil(AssistantKind.muse.logo)
        XCTAssertNil(UIImage(named: "AssistantLogos/muse", in: .main, compatibleWith: nil))
    }

    /// Grok is its app icon drawn full-bleed (the sphere running off the edges is the icon's design),
    /// from the owner's hi-res file: at least 240px, so the 80pt cap at 3x never upsamples it.
    func testGrokIsAFullBleedIconWithEnoughPixels() throws {
        let logo = try XCTUnwrap(AssistantKind.grok.logo)
        XCTAssertEqual(logo.plate, .own)
        XCTAssertEqual(logo.markScale, 1)
        let image = try XCTUnwrap(UIImage(named: logo.asset, in: .main, compatibleWith: nil))
        XCTAssertGreaterThanOrEqual(image.size.width * image.scale, 240)
        XCTAssertGreaterThanOrEqual(image.size.width * image.scale, AssistantLogoTile.largeCap * 3)
    }

    /// The large tiles grow with Dynamic Type but stop at 80pt: 240px at 3x, the Grok file's own size.
    func testLargeTilesScaleButNeverPassTheFilesPixels() throws {
        let side = AssistantLogoTile.side
        XCTAssertEqual(side(false, false, false, 36, 48, 56), 36)
        XCTAssertEqual(side(true, true, true, 36, 48, 56), 56, "sheet header at default size")
        XCTAssertEqual(side(true, false, true, 36, 48, 56), 48, "detail row at default size")
        XCTAssertEqual(side(true, true, true, 36, 110, 130), AssistantLogoTile.largeCap, "capped at AX5")
        XCTAssertEqual(AssistantLogoTile.largeCap * 3, 240)
        let grok = try XCTUnwrap(UIImage(named: "AssistantLogos/grok", in: .main, compatibleWith: nil))
        XCTAssertGreaterThanOrEqual(grok.size.width * grok.scale, AssistantLogoTile.largeCap * 3,
                                    "the capped tile must not ask for more pixels than the file holds")
    }

    /// The loader the test above relies on does fail for a missing set, so the test cannot pass vacuously.
    func testAMissingMarkIsReported() {
        XCTAssertNil(UIImage(named: "AssistantLogos/not-a-real-mark", in: .main, compatibleWith: nil))
    }

    /// The Blossom ships black-on-white and white-on-black only: the dark appearance must resolve to
    /// a different (white) file, never a tinted copy of the black one.
    func testChatGPTMarkHasADarkVariant() throws {
        let asset = try XCTUnwrap(AssistantKind.chatGPT.logo?.asset)
        let light = try XCTUnwrap(UIImage(named: asset, in: .main, compatibleWith: UITraitCollection(userInterfaceStyle: .light)))
        let dark = try XCTUnwrap(UIImage(named: asset, in: .main, compatibleWith: UITraitCollection(userInterfaceStyle: .dark)))
        XCTAssertGreaterThan(inkLuminance(of: dark), inkLuminance(of: light) + 0.5,
                             "dark mode should draw the white Blossom")
    }

    /// The mean luminance of the image's opaque pixels (the Blossom's strokes; its plate is transparent).
    private func inkLuminance(of image: UIImage) -> Double {
        let side = 64
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        guard let cg = rendered.cgImage, let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return 0 }
        let row = cg.bytesPerRow, bpp = cg.bitsPerPixel / 8
        var total = 0.0, count = 0
        for y in 0..<side {
            for x in 0..<side {
                let p = bytes + y * row + x * bpp
                let alpha = Double(p[3]) / 255
                guard alpha > 0.5 else { continue }
                total += (Double(p[0]) + Double(p[1]) + Double(p[2])) / (3 * 255 * alpha)
                count += 1
            }
        }
        return count == 0 ? 0 : total / Double(count)
    }

    func testEveryAssistantHasThreeSteps() {
        for kind in AssistantKind.all + [.other("Perplexity")] {
            XCTAssertEqual(kind.steps.count, 3, kind.name)
        }
    }

    // MARK: - Tile ink ramp (ΔE76 against every colour token)

    /// Every hex literal in the two token files (BrandPalette.swift and LandlordHoursApp.swift),
    /// read from source so a token added later is covered too. The ramp's own lines are skipped.
    private func tokenHexes() throws -> Set<String> {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        var found = Set<String>()
        let pattern = try NSRegularExpression(pattern: "\"#?([0-9A-Fa-f]{6})\"")
        for path in ["Sources/Shared/BrandPalette.swift", "Sources/App/LandlordHoursApp.swift"] {
            guard let text = try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) else {
                throw XCTSkip("Token sources not readable from this test host (device run).")
            }
            for line in text.split(separator: "\n") where !line.contains("static let deep = (")
                && !line.contains("static let steel = (") && !line.contains("static let sky = (") {
                let s = String(line)
                for m in pattern.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                    if let r = Range(m.range(at: 1), in: s) { found.insert(s[r].uppercased()) }
                }
            }
        }
        return found
    }

    private func lab(_ hex: String) -> (Double, Double, Double) {
        let v = Int(hex, radix: 16) ?? 0
        func lin(_ c: Int) -> Double {
            let x = Double(c) / 255
            return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        let r = lin(v >> 16 & 0xFF), g = lin(v >> 8 & 0xFF), b = lin(v & 0xFF)
        let x = (r * 0.4124 + g * 0.3576 + b * 0.1805) / 0.95047
        let y = r * 0.2126 + g * 0.7152 + b * 0.0722
        let z = (r * 0.0193 + g * 0.1192 + b * 0.9505) / 1.08883
        func f(_ t: Double) -> Double { t > 0.008856 ? cbrt(t) : 7.787 * t + 16.0 / 116 }
        return (116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z)))
    }

    private func deltaE(_ a: String, _ b: String) -> Double {
        let p = lab(a), q = lab(b)
        return ((p.0 - q.0) * (p.0 - q.0) + (p.1 - q.1) * (p.1 - q.1) + (p.2 - q.2) * (p.2 - q.2)).squareRoot()
    }

    private func contrast(_ a: String, _ b: String) -> Double {
        func lum(_ hex: String) -> Double {
            let v = Int(hex, radix: 16) ?? 0
            func lin(_ c: Int) -> Double {
                let x = Double(c) / 255
                return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * lin(v >> 16 & 0xFF) + 0.7152 * lin(v >> 8 & 0xFF) + 0.0722 * lin(v & 0xFF)
        }
        let (hi, lo) = (max(lum(a), lum(b)), min(lum(a), lum(b)))
        return (hi + 0.05) / (lo + 0.05)
    }

    func testAssistantInksStayClearOfEveryToken() throws {
        let tokens = try tokenHexes()
        XCTAssertGreaterThanOrEqual(tokens.count, 120, "the token files should hold the full palette (124 today)")
        let inks = AssistantInkHex.all.flatMap { [$0.light, $0.dark] }
        for ink in inks {
            let nearest = tokens.min { deltaE(ink, $0) < deltaE(ink, $1) }!
            XCTAssertGreaterThanOrEqual(deltaE(ink, nearest), 15, "\(ink) is too close to token \(nearest)")
        }
    }

    func testAssistantInksAreDistinctAndReadable() {
        let ramp = AssistantInkHex.all
        for i in ramp.indices {
            for j in ramp.indices where j > i {
                XCTAssertGreaterThanOrEqual(deltaE(ramp[i].light, ramp[j].light), 20, "light \(i)-\(j)")
                XCTAssertGreaterThanOrEqual(deltaE(ramp[i].dark, ramp[j].dark), 20, "dark \(i)-\(j)")
            }
            // The capitals are onAction: white in light, blueprint paper #0B1230 in dark.
            XCTAssertGreaterThanOrEqual(contrast(ramp[i].light, "FFFFFF"), 4.5, ramp[i].light)
            XCTAssertGreaterThanOrEqual(contrast(ramp[i].dark, "0B1230"), 4.5, ramp[i].dark)
        }
    }
}
