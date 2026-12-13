import XCTest
@testable import LandlordHours

// MARK: - Log time v2 "Beam": the pure rules under the record card and the moment after Log

final class LHDurationMathTests: XCTestCase {
    func testSnapsToQuarterHours() {
        XCTAssertEqual(LHDurationMath.snap(1.1), 1.0)
        XCTAssertEqual(LHDurationMath.snap(1.13), 1.25)
        XCTAssertEqual(LHDurationMath.snap(0.124), 0)
        XCTAssertEqual(LHDurationMath.snap(2.874), 2.75)
        XCTAssertEqual(LHDurationMath.snap(2.876), 3.0)
    }

    func testClampsToZeroAndADay() {
        XCTAssertEqual(LHDurationMath.snap(-3), 0)
        XCTAssertEqual(LHDurationMath.snap(30), 24)
        XCTAssertEqual(LHDurationMath.stepped(24, up: true), 24)
        XCTAssertEqual(LHDurationMath.stepped(0, up: false), 0)
        XCTAssertEqual(LHDurationMath.stepped(1, up: true), 1.25, "VoiceOver adjusts by 15 minutes")
        XCTAssertEqual(LHDurationMath.stepped(1, up: false), 0.75)
    }

    /// 24pt per 15 minutes: dragging the beam left by 96pt adds an hour; partial drags snap.
    func testDragMapsTwentyFourPointsToAQuarterHour() {
        XCTAssertEqual(LHDurationMath.pointsPerHour, 96)
        XCTAssertEqual(LHDurationMath.dragged(from: 1, translation: -96), 2)
        XCTAssertEqual(LHDurationMath.dragged(from: 1, translation: 24), 0.75)
        XCTAssertEqual(LHDurationMath.dragged(from: 1, translation: -30), 1.25, "30pt snaps to one quarter")
        XCTAssertEqual(LHDurationMath.dragged(from: 0, translation: 500), 0)
        XCTAssertEqual(LHDurationMath.dragged(from: 23, translation: -500), 24)
    }
}

final class LogReadBackTests: XCTestCase {
    private func read(_ note: String) -> String { LogReadBack.sentence(note: note, fallback: "Your details.") }

    func testDropsTheDurationPhrase() {
        XCTAssertEqual(read("fixed the sink at Pine Cabin, 1 hour"), "Fixed the sink at Pine Cabin.")
        XCTAssertEqual(read("showing at Oak Street Duplex for 2 hours"), "Showing at Oak Street Duplex.")
        XCTAssertEqual(read("Tenant call about 45 minutes"), "Tenant call.")
        XCTAssertEqual(read("painted the hallway 1.5h"), "Painted the hallway.")
        XCTAssertEqual(read("an hour and a half on the lease renewal"), "On the lease renewal.")
    }

    func testKeepsANoteWithoutADuration() {
        XCTAssertEqual(read("replaced the smoke detector batteries"), "Replaced the smoke detector batteries.")
        XCTAssertEqual(read("Met the plumber at Oak St."), "Met the plumber at Oak St.")
    }

    func testFallsBackWhenOnlyADurationWasSaid() {
        XCTAssertEqual(read("2 hours"), "Your details.")
        XCTAssertEqual(read("   "), "Your details.")
    }
}

final class LogHouseProgressTests: XCTestCase {
    func testCrossesStageOnlyAtAThreshold() {
        // 100h goal: stages break at 20, 47, 60 and 100.
        XCTAssertTrue(LogHouseProgress(before: 46, after: 47, goal: 100).crossesStage)
        XCTAssertFalse(LogHouseProgress(before: 57, after: 58, goal: 100).crossesStage)
        XCTAssertTrue(LogHouseProgress(before: 99.5, after: 100, goal: 100).crossesStage)
        XCTAssertFalse(LogHouseProgress(before: 120, after: 121, goal: 100).crossesStage, "a finished house stays finished")
    }

    func testWholeHoursNeverRoundUp() {
        let p = LogHouseProgress(before: 58.75, after: 59.75, goal: 100)
        XCTAssertEqual(p.beforeWhole, 58)
        XCTAssertEqual(p.afterWhole, 59)
        XCTAssertEqual(p.goalWhole, 100)
    }

    func testOnlyCountedWorkMovesTheHouse() {
        let year = Calendar.current.component(.year, from: Date())
        func counted(_ category: ActivityCategory?, _ who: Participant = .selfParticipant, goal: HouseGoal = .mp100,
                     reps: Participant = .selfParticipant, jointly: Bool = false, date: Date = Date()) -> Double {
            LogHouseProgress.countedHours(hours: 2, category: category, participant: who, date: date, goal: goal,
                                          repsParticipant: reps, spouseJointly: jointly, year: year)
        }
        XCTAssertEqual(counted(.repairs), 2)
        let notCounted = ActivityCategory.allCases.first { !$0.countsForREPS }
        if let notCounted { XCTAssertEqual(counted(notCounted), 0, "investor work never counts") }
        XCTAssertEqual(counted(.repairs, .spouse), 0, "material participation counts the spouse only when joint")
        XCTAssertEqual(counted(.repairs, .spouse, jointly: true), 2)
        XCTAssertEqual(counted(.repairs, .spouse, goal: .reps750, reps: .selfParticipant), 0, "REPS counts one person")
        XCTAssertEqual(counted(.repairs, .spouse, goal: .reps750, reps: .spouse), 2)
        let lastYear = Calendar.current.date(byAdding: .year, value: -1, to: Date())!
        XCTAssertEqual(counted(.repairs, date: lastYear), 0, "the house measures this year")
    }

    func testStageLines() {
        XCTAssertNil(LogHouseProgress.stageLine(.started))
        XCTAssertEqual(LogHouseProgress.stageLine(.half), "The roof goes on.")
        XCTAssertEqual(LogHouseProgress.stageLine(.complete), "The house is finished.")
    }
}

final class LogMomentTests: XCTestCase {
    func testAStageCrossingGetsTheHouseMoment() {
        XCTAssertEqual(LogMoment.choose(progress: LogHouseProgress(before: 46, after: 47, goal: 100)), .houseMoment)
    }

    func testAnyOtherCountedLogGetsTheSmallWin() {
        XCTAssertEqual(LogMoment.choose(progress: LogHouseProgress(before: 57, after: 58, goal: 100)), .smallWin)
    }

    func testNothingCountedPlaysNothing() {
        XCTAssertNil(LogMoment.choose(progress: nil))
        XCTAssertNil(LogMoment.choose(progress: LogHouseProgress(before: 57, after: 57, goal: 100)),
                     "work that doesn't count closes at once")
    }

    func testDurationsStayShort() {
        XCTAssertEqual(LogMoment.smallWin.duration, 1.0)
        XCTAssertLessThanOrEqual(LogMoment.houseMoment.duration, 2.5)
    }
}

final class LogEvenFlowTests: XCTestCase {
    /// Critic fix 3: "Today ⌄" never sits alone under a full line.
    func testMenusWrapEvenlyInsteadOfOrphaningTheLast() {
        let lines = LogEvenFlow.lines(widths: [120, 110, 60], width: 260, spacing: 16)
        XCTAssertEqual(lines.count, 2)
        XCTAssertNotEqual(lines.last?.count, 1, "greedy would leave Today alone: \(lines)")
    }

    func testAllOnOneLineWhenTheyFit() {
        XCTAssertEqual(LogEvenFlow.lines(widths: [80, 60, 50], width: 300, spacing: 16), [[0, 1, 2]])
    }

    func testAnItemWiderThanTheLineGetsItsOwnLine() {
        let lines = LogEvenFlow.lines(widths: [400, 60], width: 300, spacing: 16)
        XCTAssertEqual(lines, [[0], [1]])
    }
}

final class LogFootnoteTests: XCTestCase {
    func testOneLineNamingWhatWasAssumed() {
        XCTAssertEqual(LogFootnote.line(lead: .notInNote, parts: ["You", "Today"]), "Not in your note: You, Today.")
        XCTAssertEqual(LogFootnote.line(lead: .filledForYou, parts: ["Today"]), "Filled in for you: Today.")
        XCTAssertNil(LogFootnote.line(lead: .notInNote, parts: []))
    }
}

// MARK: - Coordinator r2: D6 seen ledger, the description ruling, the auto-fill gate

final class LogSeenMarkTests: XCTestCase {
    private var suite: String!
    private var ledger: HouseSeenLedger!
    private let year = 2026

    override func setUp() {
        super.setUp()
        suite = "LogSeenMarkTests.\(UUID().uuidString)"
        ledger = HouseSeenLedger(defaults: UserDefaults(suiteName: suite)!, userId: "test")
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testOnlyAnEndStateOnScreenCountsAsSeen() {
        XCTAssertTrue(LogSeenMark.shouldMark(.completed, momentShown: true, endStateLit: true), "the moment ran to its end")
        XCTAssertFalse(LogSeenMark.shouldMark(.dismissed, momentShown: true, endStateLit: true), "swiped away mid-moment: Today plays it")
        XCTAssertFalse(LogSeenMark.shouldMark(.backgrounded, momentShown: true, endStateLit: true), "backgrounded: Today plays it")
        XCTAssertFalse(LogSeenMark.shouldMark(.completed, momentShown: false, endStateLit: true), "Reduce Motion shows no moment")
    }

    func testASkipAfterTheEndStateIsLitMarks() {
        XCTAssertTrue(LogSeenMark.shouldMark(.skipped, momentShown: true, endStateLit: true),
                      "a tap after the end state rendered leaves it on screen: seen")
    }

    func testASkipBeforeTheEndStateIsLitDoesNotMark() {
        XCTAssertFalse(LogSeenMark.shouldMark(.skipped, momentShown: true, endStateLit: false),
                       "a tap in the first beat never showed the end state: Today replays it")
        XCTAssertFalse(LogSeenMark.shouldMark(.skipped, momentShown: false, endStateLit: false))
    }

    func testMarkTouchesOnlyTheRentalsPage() {
        let state = HouseSeenState(stage: .half, lit: true, hours: 60)
        LogSeenMark.mark(state, focus: "rental-1", year: year, ledger: ledger)
        XCTAssertEqual(ledger.seen(focus: "rental-1", year: year), state)
        XCTAssertNil(ledger.seen(focus: CraftDropLedger.allRentalsKey, year: year), "All rentals is never marked")
    }

    func testUndoRevertsToUnseen() {
        let mark = LogSeenMark.mark(HouseSeenState(stage: .half, lit: true, hours: 60), focus: "r", year: year, ledger: ledger)
        mark.revert(ledger: ledger)
        XCTAssertNil(ledger.seen(focus: "r", year: year))
    }

    func testUndoRestoresThePreviousState() {
        let before = HouseSeenState(stage: .framing, lit: false, hours: 30)
        ledger.markSeen(before, focus: "r", year: year)
        let other = HouseSeenState(stage: .framing, lit: false, hours: 10)
        ledger.markSeen(other, focus: "s", year: year)
        let mark = LogSeenMark.mark(HouseSeenState(stage: .half, lit: true, hours: 60), focus: "r", year: year, ledger: ledger)
        mark.revert(ledger: ledger)
        XCTAssertEqual(ledger.seen(focus: "r", year: year), before)
        XCTAssertEqual(ledger.seen(focus: "s", year: year), other, "other pages are untouched")
    }
}

final class LogBeamDescriptionTests: XCTestCase {
    private let pine = RentalProperty(name: "Pine Cabin", address: "88 Ridge Rd", propertyType: .str)

    private func rules(_ text: String) -> NoteReading {
        NoteRules.read(NoteReadRequest(text: text, properties: [pine], spouseTracking: false))
    }

    /// Ruling r2: Beam never saves model-written text the user has not seen.
    func testAModelFillSavesNoModelText() {
        var form = LogForm.starting(properties: [pine], entries: [])
        form.note = "fixed the sink, 2 hours"
        let r = rules(form.note)
        form.apply(r, source: .note, spouseTracking: false)
        var answer = r
        answer.category = .repairs
        answer.description = "Fixed the sink at Pine Cabin"
        form.apply(answer, source: .note, spouseTracking: false, tier: .model, rulesBaseline: r)
        XCTAssertEqual(form.recordDescription, "Fixed the sink at Pine Cabin", "the model did write one")
        XCTAssertNil(LogBeamDescription.toSave(form), "the record holds no model-authored text")
        XCTAssertEqual(form.trimmedNote, "fixed the sink, 2 hours", "the user's own note is what's saved")
    }

    /// Restored from the 2.2 UI test: the rules never write a description, so Beam has none to save.
    func testRulesNeverWriteADescription() {
        var form = LogForm.starting(properties: [pine], entries: [])
        let r = rules("fixed the sink at Pine Cabin, 2 hours")
        XCTAssertNil(r.description, "rules never write a description")
        form.apply(r, source: .note, spouseTracking: false)
        XCTAssertNil(form.recordDescription)
        XCTAssertNil(LogBeamDescription.toSave(form))
    }

    func testTheUsersOwnDescriptionIsKept() {
        var form = LogForm.starting(properties: [pine], entries: [])
        form.setDescription("My words")
        XCTAssertEqual(LogBeamDescription.toSave(form), "My words")
    }
}

final class LogReadGateTests: XCTestCase {
    func testEnterDetailsYourselfTurnsAutoFillOff() {
        XCTAssertTrue(LogReadGate.reads("fixed the sink", isLog: true, manual: false))
        XCTAssertFalse(LogReadGate.reads("fixed the sink", isLog: true, manual: true), "enter details yourself: nothing fills")
        XCTAssertFalse(LogReadGate.reads("sink", isLog: true, manual: false), "too short to read")
        XCTAssertFalse(LogReadGate.reads("fixed the sink", isLog: false, manual: false), "only Log time reads")
    }

    func testNothingCountsBeforeAKindIsChosen() {
        let year = Calendar.current.component(.year, from: Date())
        XCTAssertEqual(LogHouseProgress.countedHours(hours: 2, category: nil, participant: .selfParticipant, date: Date(),
                                                    goal: .mp100, repsParticipant: .selfParticipant, spouseJointly: false,
                                                    year: year), 0)
    }
}

final class LogTileFitTests: XCTestCase {
    func testShortNamesKeepThreeToARow() {
        XCTAssertTrue(LogTileFit.fitsThree(["Pine Cabin", "Oak Street Duplex", "Elm Cottage"], width: 330, size: .large))
    }

    func testANameThatWouldTruncateDropsToTwo() {
        XCTAssertFalse(LogTileFit.fitsThree(["Pine Cabin", "The Arroyo Seco Schoolhouse Lofts, Unit 4B"], width: 330, size: .xxLarge))
    }

    func testShortNamesKeepThreeAtXXL() {
        XCTAssertEqual(LogTileFit.perRow(["Pine Cabin", "Oak Street Duplex", "Elm Cottage"], width: 330, size: .xxLarge), 3)
    }

    func testAVeryLongNameAtXXLGetsAWholeRow() {
        XCTAssertEqual(LogTileFit.perRow(["Pine Cabin", "Oak Street Duplex", "The Arroyo Seco Schoolhouse Lofts, Unit 4B"], width: 330, size: .xxLarge), 1)
    }

    func testAXStartsAtTwo() {
        XCTAssertEqual(LogTileFit.perRow(["Pine Cabin", "Elm Cottage"], width: 330, size: .accessibility3), 2)
    }

    func testUnmeasuredWidthKeepsThree() {
        XCTAssertTrue(LogTileFit.fitsThree(["The Arroyo Seco Schoolhouse Lofts, Unit 4B"], width: 0, size: .large))
    }
}
