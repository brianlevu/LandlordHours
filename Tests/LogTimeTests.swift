import XCTest
@testable import LandlordHours

// MARK: - Log time (2.0): parse → fill → Undo, the participant rule, non-countable logging,
// the timer (start / stop / discard / review) and a surfaced save failure. Written before the view.

@MainActor
final class LogFormFillTests: XCTestCase {
    private let pine = RentalProperty(name: "Pine Cabin", address: "88 Ridge Rd", propertyType: .str)
    private let oak = RentalProperty(name: "Oak Street Duplex", address: "214 Oak St", propertyType: .ltr)

    private func parse(_ text: String) async -> ParsedTimeEntry {
        let parsed = await AITimeEntryService.shared.parseTimeEntry(from: text, properties: [pine, oak])
        return try! XCTUnwrap(parsed)
    }

    func testNoteFillsPropertyCategoryAndSpokenHours() async {
        var form = LogForm.starting(properties: [pine, oak], entries: [])
        form.note = "Fixed the sink at Pine Cabin, 1 hour"
        let wrote = form.apply(await parse(form.note), source: .note, spouseTracking: false)
        XCTAssertEqual(form.propertyId, pine.id)
        XCTAssertEqual(form.category, .repairs)
        XCTAssertEqual(form.hours, 1)
        XCTAssertTrue(wrote.contains(.property))
        XCTAssertTrue(wrote.contains(.category))
        XCTAssertEqual(form.fillSource?.caption, "Filled from your note")
        XCTAssertTrue(form.canLog(properties: [pine, oak]))
    }

    func testCaptionNeverEndsInADanglingMiddot() {
        for source in [LogFillSource.note, .voice, .receipt, .visit("Mike's visit")] {
            XCTAssertFalse(source.caption.hasSuffix("·"), source.caption)
            XCTAssertFalse(source.caption.contains("·"), source.caption)
        }
        XCTAssertEqual(LogFillSource.visit("Mike's visit").caption, "Filled from Mike's visit")
    }

    func testFillNeverOverwritesWhatTheUserSet() async {
        var form = LogForm.starting(properties: [pine, oak], entries: [])
        form.setProperty(oak.id)
        form.setHours(2.5)
        form.setCategory(.leasing)
        form.note = "Fixed the sink at Pine Cabin, 1 hour"
        let wrote = form.apply(await parse(form.note), source: .note, spouseTracking: false)
        XCTAssertEqual(form.propertyId, oak.id)
        XCTAssertEqual(form.hours, 2.5)
        XCTAssertEqual(form.category, .leasing)
        XCTAssertTrue(wrote.isEmpty)
        XCTAssertNil(form.fillSource, "nothing filled, so no caption")
    }

    func testGuessedHoursAndFallbackCategoryAreNeverWritten() async {
        var form = LogForm.starting(properties: [pine, oak], entries: [])
        form.note = "Spent the afternoon on it"     // no hours said, no keyword
        let parsed = await parse(form.note)
        XCTAssertFalse(parsed.hoursAreExplicit)
        XCTAssertFalse(parsed.categoryMatched)
        form.apply(parsed, source: .note, spouseTracking: false)
        XCTAssertEqual(form.hours, 0, "no hours are assumed (Beam D1); an estimate is a guess")
        XCTAssertNil(form.category, "no fake Management fill")
    }

    func testUndoPutsBackExactlyWhatWasThere() async {
        var form = LogForm.starting(properties: [pine, oak], entries: [])
        let before = (form.propertyId, form.category, form.hours, form.participant)
        form.note = "Showing at Oak Street Duplex for 2 hours"
        form.apply(await parse(form.note), source: .note, spouseTracking: false)
        XCTAssertEqual(form.propertyId, oak.id)
        XCTAssertEqual(form.hours, 2)
        XCTAssertTrue(form.canUndoFill)
        form.undoFill()
        XCTAssertEqual(form.propertyId, before.0)
        XCTAssertEqual(form.category, before.1)
        XCTAssertEqual(form.hours, before.2)
        XCTAssertEqual(form.participant, before.3)
        XCTAssertNil(form.fillSource)
        XCTAssertFalse(form.canUndoFill)
        XCTAssertEqual(form.note, "Showing at Oak Street Duplex for 2 hours", "Undo never touches the note")
    }

    func testRememberedCategoryCanBeReplacedByTheNote() async {
        let entry = TimeEntry(propertyId: pine.id, participant: .selfParticipant, category: .bookkeeping,
                              hours: 1, date: Date(), notes: "", attachments: [], importSource: nil)
        var form = LogForm.starting(properties: [pine], entries: [entry])
        XCTAssertEqual(form.category, .bookkeeping)
        XCTAssertTrue(form.categoryIsRemembered)
        XCTAssertEqual(form.propertyId, pine.id, "the only rental is preselected")
        form.note = "Fixed the leak"
        form.apply(await parse(form.note), source: .voice, spouseTracking: false)
        XCTAssertEqual(form.category, .repairs)
        XCTAssertEqual(form.fillSource, .voice)
    }

    func testValidationSaysWhatsMissingInPlainWords() {
        var form = LogForm.starting(properties: [pine, oak], entries: [])
        XCTAssertEqual(form.missingMessage(properties: [pine, oak]), "Pick a rental to log this.")
        form.setProperty(pine.id)
        form.setHours(0)
        XCTAssertEqual(form.missingMessage(properties: [pine, oak]), "Pick the kind of work to log this.", "rental, then kind, then hours")
        form.setCategory(.management)
        XCTAssertEqual(form.missingMessage(properties: [pine, oak]), "Add how long it took to log this.")
        form.setHours(0.5)
        XCTAssertNil(form.missingMessage(properties: [pine, oak]))
        XCTAssertEqual(LogForm.starting(properties: [], entries: []).missingMessage(properties: []), "Name your rental to log this.")
        XCTAssertEqual(LogForm.starting(properties: [], entries: []).missingMessage(properties: [], firstRunName: "Pine Cabin"), "Pick the kind of work to log this.")
    }

    func testHoursStepInQuarterHoursAndClampToADay() {
        var form = LogForm()
        form.setHours(0)
        form.stepHours(up: false)
        XCTAssertEqual(form.hours, 0)
        form.stepHours(up: true)
        XCTAssertEqual(form.hours, 0.25)
        form.setHours(30)
        XCTAssertEqual(form.hours, 24)
        form.setHours(1.1)
        XCTAssertEqual(form.hours, 1.0)
    }

    func testFormatting() {
        XCTAssertEqual(LogTimeFormat.logButton(1.5), "Log 1h 30m")
        XCTAssertEqual(LogTimeFormat.logButton(0), "Log time")
        XCTAssertEqual(LogTimeFormat.loggedToast(hours: 1.5, propertyName: "Pine Cabin"), "Logged 1h 30m at Pine Cabin")
        XCTAssertEqual(LogTimeFormat.clock(4447), "1:14:07")
        XCTAssertEqual(LogTimeFormat.clock(42), "0:42")
        // No line starts with a middot: the "·" is glued to the word before it with a no-break space.
        let eyebrow = LogTimeFormat.eyebrow(Date())
        XCTAssertTrue(eyebrow.hasPrefix("Today\u{00A0}\u{00B7} "), eyebrow)
        XCTAssertFalse(eyebrow.contains(" \u{00B7}"), eyebrow)
    }
}

// MARK: - Who

@MainActor
final class LogParticipantRuleTests: XCTestCase {
    private let pine = RentalProperty(name: "Pine Cabin", address: "88 Ridge Rd", propertyType: .str)

    func testWithoutSpouseTrackingEveryEntryIsYourOwn() async {
        var form = LogForm.starting(properties: [pine], entries: [])
        form.note = "My wife fixed the sink at Pine Cabin, 1 hour"
        let parsed = await AITimeEntryService.shared.parseTimeEntry(from: form.note, properties: [pine])!
        XCTAssertEqual(parsed.participant, .spouse)
        form.apply(parsed, source: .note, spouseTracking: false)
        XCTAssertEqual(form.participant, .selfParticipant)
        form.participant = .spouse     // even a stale value is saved as your own
        XCTAssertEqual(form.participantToSave(spouseTracking: false), .selfParticipant)
        XCTAssertFalse(LogParticipantRule.showsPicker(spouseTracking: false))
    }

    func testWithSpouseTrackingTheNoteCanFillSpouse() async {
        var form = LogForm.starting(properties: [pine], entries: [])
        form.note = "My wife fixed the sink at Pine Cabin, 1 hour"
        let parsed = await AITimeEntryService.shared.parseTimeEntry(from: form.note, properties: [pine])!
        let wrote = form.apply(parsed, source: .note, spouseTracking: true)
        XCTAssertTrue(wrote.contains(.participant))
        XCTAssertEqual(form.participantToSave(spouseTracking: true), .spouse)
        XCTAssertTrue(LogParticipantRule.showsPicker(spouseTracking: true))
    }

    func testAHandPickedParticipantWins() async {
        var form = LogForm.starting(properties: [pine], entries: [])
        form.setParticipant(.selfParticipant)
        form.note = "Spouse showed Pine Cabin, 1 hour"
        let parsed = await AITimeEntryService.shared.parseTimeEntry(from: form.note, properties: [pine])!
        form.apply(parsed, source: .note, spouseTracking: true)
        XCTAssertEqual(form.participant, .selfParticipant)
    }
}

// MARK: - Saving (house, REPS, failure)

@MainActor
final class LogTimeSaveTests: CaptureTestCase {
    private var savedSpouse = false
    private var savedGoal: HourGoalType = .reps

    override func setUp() async throws {
        try await super.setUp()
        savedSpouse = TaxProfileManager.shared.spouseTracking
        savedGoal = GoalManager.shared.globalGoalType
        GoalManager.shared.globalGoalType = .reps
    }

    override func tearDown() async throws {
        TaxProfileManager.shared.spouseTracking = savedSpouse
        GoalManager.shared.globalGoalType = savedGoal
        AppViewModel.debugFailNextWrite = false
        TodayHouseEvents.shared.takeConfirm()
        try await super.tearDown()
    }

    private var year: Int { Calendar.current.component(.year, from: Date()) }

    func testNonCountableWorkIsLoggedButNeverFeedsTheHouseOrREPS() {
        let (vm, oak) = makeViewModel()
        for category in LogCategoryGroups.notCounted {
            let houseBefore = vm.houseCountableHours(goal: .reps750)
            let repsBefore = vm.repsStatus(participant: .selfParticipant, year: year).realEstateHours
            let mpBefore = vm.houseCountableHours(goal: .mp500)
            let result = vm.logTimeEntry(propertyId: oak, participant: .selfParticipant, category: category,
                                         hours: 3, date: Date(), notes: "Lender call")
            XCTAssertNotNil(result.entryId, "\(category) can be logged")
            XCTAssertTrue(vm.timeEntries.contains { $0.id == result.entryId }, "kept in the record")
            XCTAssertEqual(vm.houseCountableHours(goal: .reps750), houseBefore, accuracy: 0.001, "\(category) never builds the house")
            XCTAssertEqual(vm.repsStatus(participant: .selfParticipant, year: year).realEstateHours, repsBefore, accuracy: 0.001)
            XCTAssertEqual(vm.houseCountableHours(goal: .mp500), mpBefore, accuracy: 0.001)
        }
        XCTAssertEqual(Set(LogCategoryGroups.notCounted), [.investing, .financing, .contractNegotiation])
        XCTAssertTrue(Set(LogCategoryGroups.counted).isDisjoint(with: LogCategoryGroups.notCounted))
        XCTAssertEqual(Set(LogCategoryGroups.counted + LogCategoryGroups.notCounted), Set(ActivityCategory.allCases))
    }

    func testCountableWorkBuildsTheHouse() {
        let (vm, oak) = makeViewModel()
        let before = vm.houseCountableHours(goal: .reps750)
        _ = vm.logTimeEntry(propertyId: oak, participant: .selfParticipant, category: .repairs, hours: 1.5, date: Date(), notes: "")
        XCTAssertEqual(vm.houseCountableHours(goal: .reps750), before + 1.5, accuracy: 0.001)
    }

    func testSpouseEntryNeverFillsYourREPS() {
        let (vm, oak) = makeViewModel()
        TaxProfileManager.shared.spouseTracking = true
        let before = vm.houseCountableHours(goal: .reps750)
        _ = vm.logTimeEntry(propertyId: oak, participant: .spouse, category: .repairs, hours: 2, date: Date(), notes: "")
        XCTAssertEqual(vm.houseCountableHours(goal: .reps750), before, accuracy: 0.001)
    }

    func testAFailedWriteIsSurfacedAndNothingIsHalfSaved() {
        let (vm, oak) = makeViewModel()
        let count = vm.timeEntries.count
        AppViewModel.debugFailNextWrite = true
        let result = vm.logTimeEntry(propertyId: oak, participant: .selfParticipant, category: .repairs,
                                     hours: 1, date: Date(), notes: "Sink")
        XCTAssertEqual(result, .failed(LogSaveResult.writeFailedMessage))
        XCTAssertEqual(vm.timeEntries.count, count, "the entry was taken back out")
        XCTAssertNotNil(vm.persistenceError)
        // The next try works.
        let retry = vm.logTimeEntry(propertyId: oak, participant: .selfParticipant, category: .repairs,
                                    hours: 1, date: Date(), notes: "Sink")
        XCTAssertNotNil(retry.entryId)
        XCTAssertNil(vm.persistenceError)
    }

    func testMissingPropertyOrHoursIsRefused() {
        let (vm, oak) = makeViewModel()
        XCTAssertEqual(vm.logTimeEntry(propertyId: UUID(), participant: .selfParticipant, category: .repairs, hours: 1, date: Date(), notes: ""),
                       .failed(LogSaveResult.missingPropertyMessage))
        XCTAssertEqual(vm.logTimeEntry(propertyId: oak, participant: .selfParticipant, category: .repairs, hours: 0, date: Date(), notes: ""),
                       .failed(LogSaveResult.missingHoursMessage))
    }

    func testVoiceAndTimerSourcesAreRecorded() {
        let (vm, oak) = makeViewModel()
        let voice = vm.logTimeEntry(propertyId: oak, participant: .selfParticipant, category: .repairs, hours: 1, date: Date(), notes: "", source: .voice)
        let timer = vm.logTimeEntry(propertyId: oak, participant: .selfParticipant, category: .repairs, hours: 1, date: Date(), notes: "", source: .timer)
        XCTAssertEqual(vm.timeEntries.first { $0.id == voice.entryId }?.source, .voice)
        XCTAssertEqual(vm.timeEntries.first { $0.id == timer.entryId }?.source, .timer)
        XCTAssertEqual(RecordSourceBadge.voice.title, EntrySource.voice.displayName, "one source vocabulary")
        XCTAssertEqual(RecordSourceBadge.calendarImport.title, EntrySource.calendar.displayName)
    }
}

// MARK: - Timer

@MainActor
final class LogTimerTests: CaptureTestCase {
    override func tearDown() async throws {
        StoppedTimerDraftStore.clear()
        try await super.tearDown()
    }

    func testStartStopToReviewKeepsTheDraftUntilLogged() {
        let (vm, oak) = makeViewModel()
        vm.startTimer(propertyId: oak, category: .repairs)
        XCTAssertTrue(vm.isTimerRunning)
        let start = vm.timerStartTime!
        // Stop: the draft is stored before the running timer ends.
        let draft = StoppedTimerDraft(elapsed: 4447, propertyId: oak, category: .repairs, startDate: start, participant: .selfParticipant, notes: "")
        StoppedTimerDraftStore.save(draft)
        vm.cancelTimer()
        XCTAssertFalse(vm.isTimerRunning)
        XCTAssertEqual(StoppedTimerDraftStore.load(), draft, "survives closing the sheet")
        XCTAssertEqual(draft.reviewHours, 1.25, accuracy: 0.0001, "1:14:07 → 1h 15m")
        XCTAssertEqual(TimerReviewMath.ranCaption(elapsed: 4447), "Timer ran 1h 14m")

        let result = vm.logTimeEntry(propertyId: oak, participant: .selfParticipant, category: draft.category,
                                     hours: draft.reviewHours, date: draft.startDate, notes: "Sink", source: .timer)
        XCTAssertNotNil(result.entryId)
        StoppedTimerDraftStore.clear()
        XCTAssertNil(StoppedTimerDraftStore.load())
        XCTAssertEqual(vm.timeEntries.last?.date, start, "the entry is dated when the timer started")
    }

    func testDiscardThenUndoRestoresTheSameRunningTimer() {
        let (vm, oak) = makeViewModel()
        vm.startTimer(propertyId: oak, category: .leasing)
        let start = vm.timerStartTime!
        vm.cancelTimer()
        XCTAssertFalse(vm.isTimerRunning)
        XCTAssertEqual(vm.timeEntries.count, 0, "discard saves nothing")
        vm.restoreTimer(propertyId: oak, category: .leasing, startTime: start)
        XCTAssertTrue(vm.isTimerRunning)
        XCTAssertEqual(vm.timerStartTime, start, "Undo keeps the original start")
        XCTAssertEqual(vm.timerCategory, .leasing)
        vm.cancelTimer()
    }

    func testReviewHoursRules() {
        XCTAssertEqual(TimerReviewMath.reviewHours(elapsed: 30), 0, "under a minute isn't logged")
        XCTAssertEqual(TimerReviewMath.reviewHours(elapsed: 90), 0.25, accuracy: 0.0001, "at least 15 minutes once it ran a minute")
        XCTAssertEqual(TimerReviewMath.reviewHours(elapsed: 3600 + 12 * 60), 1.25, accuracy: 0.0001, "1h 12m → 1h 15m")
        XCTAssertEqual(TimerReviewMath.reviewHours(elapsed: 30 * 3600), 24, "capped at a day")
        XCTAssertTrue(TimerReviewMath.wasCapped(elapsed: 30 * 3600))
        XCTAssertEqual(TimerReviewMath.ranCaption(elapsed: 20), "Timer ran under a minute")
    }

    /// Owner decision 2026-12-14: the timer logs its run to the nearest 15 minutes, a tie rounding
    /// up; a run of a minute or more logs at least 15m; under a minute stays 0 (not logged).
    func testReviewHoursRoundToTheNearestFifteenMinutes() {
        func logs(_ elapsed: TimeInterval) -> String { LogTimeFormat.hours(TimerReviewMath.reviewHours(elapsed: elapsed)) }
        XCTAssertEqual(logs(3600 + 14 * 60), "1h 15m", "1h 14m → 1h 15m")
        XCTAssertEqual(logs(3600 + 7 * 60), "1h", "1h 7m → 1h 0m")
        XCTAssertEqual(logs(3600 + 8 * 60), "1h 15m", "1h 8m → 1h 15m")
        XCTAssertEqual(logs(52 * 60 + 30), "1h", "52m 30s is a tie: it rounds up to 1h 0m")
        XCTAssertEqual(logs(52 * 60 + 29), "45m", "just under the tie rounds down")
        XCTAssertEqual(logs(7 * 60 + 29), "15m", "7m 29s never rounds to zero")
        XCTAssertEqual(logs(7 * 60 + 30), "15m", "7m 30s is a tie: up to 15m")
        XCTAssertEqual(logs(60), "15m", "exactly a minute logs the 15m floor")
        XCTAssertEqual(TimerReviewMath.reviewHours(elapsed: 59), 0, "under a minute stays 0: the review asks for the time")
        XCTAssertEqual(TimerReviewMath.reviewHours(elapsed: 0), 0)
        // 23:59:59 rounds to 96 blocks: stored as exactly 24.0 hours and shown "24h" (LHFormat drops "0m").
        XCTAssertEqual(TimerReviewMath.reviewHours(elapsed: 86_399), 24.0)
        XCTAssertEqual(logs(86_399), "24h")
        XCTAssertFalse(TimerReviewMath.wasCapped(elapsed: 86_399))
        // Every value is a whole number of 15-minute blocks.
        for seconds in stride(from: 60.0, through: 86_400, by: 97) {
            let minutes = TimerReviewMath.reviewHours(elapsed: seconds) * 60
            XCTAssertEqual(minutes.truncatingRemainder(dividingBy: 15), 0, accuracy: 0.0001, "\(seconds)s")
            XCTAssertLessThanOrEqual(abs(minutes - max(15, seconds / 60)), 7.5 + 0.0001, "within half a block of the run")
        }
    }

    /// The review caption names the same hours the Log button saves, beside the exact run; an edit
    /// (the hours passed in) replaces the rounded value in both.
    func testReviewCaptionAndLogButtonShowTheSameHours() {
        for elapsed: TimeInterval in [60, 449, 450, 3149, 3150, 4020, 4080, 4447, 86_399] {
            let hours = TimerReviewMath.reviewHours(elapsed: elapsed)
            let caption = TimerReviewMath.ranCaption(elapsed: elapsed, logging: hours)
            let button = LogTimeFormat.logButton(hours)
            XCTAssertTrue(button.hasPrefix("Log "), button)
            let logged = String(button.dropFirst("Log ".count))
            XCTAssertTrue(caption.hasSuffix("\u{00A0}\u{00B7} logging \(logged)"), "\(caption) vs \(button)")
            XCTAssertTrue(caption.hasPrefix(TimerReviewMath.ranCaption(elapsed: elapsed)), "the exact run stays first")
        }
        XCTAssertEqual(TimerReviewMath.ranCaption(elapsed: 4447, logging: 1.25), "Timer ran 1h 14m\u{00A0}\u{00B7} logging 1h 15m")
        XCTAssertEqual(TimerReviewMath.ranCaption(elapsed: 4447, logging: 2), "Timer ran 1h 14m\u{00A0}\u{00B7} logging 2h", "an edit overrides")
        XCTAssertEqual(LogTimeFormat.logButton(2), "Log 2h")
        XCTAssertEqual(TimerReviewMath.ranCaption(elapsed: 30, logging: 0), "Timer ran under a minute", "nothing to log: no suffix")
        XCTAssertEqual(TimerReviewMath.ranCaption(elapsed: 30, logging: 0.5), "Timer ran under a minute", "under a minute keeps today's caption")
    }

    func testDraftReadsTheOneXKey() {
        let (_, oak) = makeViewModel()
        // 1.x wrote the same shape under the same key: it still loads.
        let json = """
        {"elapsed":5400,"propertyId":"\(oak.uuidString)","category":"Repairs & Maintenance","startDate":0,"participant":"Self","notes":"old"}
        """
        UserDefaults.standard.set(Data(json.utf8), forKey: StoppedTimerDraftStore.key)
        XCTAssertEqual(StoppedTimerDraftStore.load()?.notes, "old")
        XCTAssertEqual(StoppedTimerDraftStore.load()?.reviewHours, 1.5)
    }
}

// MARK: - The "+" route (Review timer notification / widget → tab 2)

final class LogPlusRouteTests: XCTestCase {
    private let draft = StoppedTimerDraft(elapsed: 4447, propertyId: UUID(), category: .repairs,
                                          startDate: Date(timeIntervalSince1970: 1_790_000_000),
                                          participant: .selfParticipant, notes: "")

    func testARunningTimerOpensTheTimer() {
        XCTAssertEqual(LogSheetRoute.forPlusRoute(isTimerRunning: true, stoppedDraft: nil), .timer)
        XCTAssertEqual(LogSheetRoute.forPlusRoute(isTimerRunning: true, stoppedDraft: draft), .timer,
                       "a running timer wins over an older stopped draft")
    }

    func testAStoppedDraftOpensItsReviewNotABlankLog() {
        XCTAssertEqual(LogSheetRoute.forPlusRoute(isTimerRunning: false, stoppedDraft: draft), .timerReview)
    }

    func testNothingWaitingOpensANewLog() {
        XCTAssertEqual(LogSheetRoute.forPlusRoute(isTimerRunning: false, stoppedDraft: nil), .log)
    }
}

// MARK: - Header day follows the selected day (shot-bug 4, 2026-10-27)

final class LogTimeHeaderDayTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func date(_ m: Int, _ d: Int, _ h: Int = 12) -> Date { cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: h))! }
    private let nbsp = "\u{00A0}"

    func testHeaderNamesYesterdayWhenTheSelectedDayIsYesterday() {
        let now = date(10, 27, 9)
        XCTAssertEqual(LogTimeFormat.eyebrow(date(10, 26, 18), now: now, calendar: cal), "Yesterday\(nbsp)\u{00B7} Mon, Oct 26")
    }

    func testHeaderDayAgreesWithTheDateRowAndDetailsLineForEveryDay() {
        let now = date(10, 27, 9)
        for offset in [0, -1, -2, -9, 3] {
            let day = cal.date(byAdding: .day, value: offset, to: now)!
            let header = LogTimeFormat.eyebrow(day, now: now, calendar: cal)
            let row = LogTimeFormat.dateRow(day, now: now, calendar: cal)
            let word = LogTimeFormat.dayWord(day, now: now, calendar: cal)
            let short = LogTimeFormat.longDay(day, calendar: cal)
            // The header carries the same day-word as the row and the details line, and the date once.
            if offset == 0 || offset == -1 { XCTAssertTrue(header.hasPrefix(word), "\(offset): \(header) vs \(word)") }
            XCTAssertEqual(header.components(separatedBy: short).count - 1, 1, "date appears exactly once: \(header)")
            XCTAssertTrue(row.contains(word) || row.contains(short), row)
        }
    }

    func testTimerHeadersNameTheDayTheSameWay() {
        let now = date(10, 27, 9)
        XCTAssertEqual(LogTimeFormat.timerEyebrow(date(10, 26, 22), now: now, calendar: cal), "Timer\(nbsp)\u{00B7} Yesterday\(nbsp)\u{00B7} Mon, Oct 26")
        XCTAssertEqual(LogTimeFormat.timerEyebrow(date(10, 27, 8), now: now, calendar: cal), "Timer\(nbsp)\u{00B7} Today\(nbsp)\u{00B7} Tue, Oct 27")
        XCTAssertEqual(LogTimeFormat.timerEyebrow(date(10, 20), now: now, calendar: cal), "Timer\(nbsp)\u{00B7} Tue, Oct 20")
    }
}
