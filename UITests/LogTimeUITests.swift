import XCTest

/// 2.0 Log time and the timer: journeys (type → auto-fill → save, Undo, voice denied, the timer,
/// a failed save, the keyboard) and capture frames for every state, light and dark, at the
/// default size, XXL and AX3. Frames go to `LH_CAPTURE_DIR` (`TEST_RUNNER_LH_CAPTURE_DIR=<dir>`).
final class LogTimeUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        UITestIsolation.resetStoreKit()
        continueAfterFailure = false
        app = XCUIApplication()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Any element whose label contains `text`.
    private func shows(_ text: String) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.waitForExistence(timeout: 3)
    }

    /// The Log button's words (non-breaking spaces read as spaces).
    private var saveLabel: String { app.buttons["log.save"].label }

    private func waitEnabled(_ element: XCUIElement, timeout: TimeInterval = 6) {
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    // MARK: Journeys

    /// "+", the note, type and Return, Log: four taps. Return grows the note into the record card.
    func testTypeAutoFillSaveInUnderFourTaps() {
        launch(seed: "four", extra: [])
        var taps = 0
        app.buttons["tab.logTime"].tap(); taps += 1
        let note = element("log.note")
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        note.tap(); taps += 1
        note.typeText("Fixed the sink at Pine Cabin, 1 hour\n"); taps += 1   // Return = Next
        XCTAssertTrue(element("log.card").waitForExistence(timeout: 6), "the note becomes the record card")
        XCTAssertEqual(element("log.readback").label, "Fixed the sink at Pine Cabin.", "read back once, the duration dropped")
        let property = app.buttons["log.property"]
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Pine Cabin"), evaluatedWith: property)
        waitForExpectations(timeout: 6)
        XCTAssertTrue(app.buttons["log.category"].label.contains("Repairs"), app.buttons["log.category"].label)
        let save = app.buttons["log.save"]
        XCTAssertEqual(save.label, "Log 1h at Pine Cabin")
        XCTAssertTrue(save.isHittable)
        save.tap(); taps += 1
        let toast = element("shell.toast")
        XCTAssertTrue(toast.waitForExistence(timeout: 6), "the small win, then the toast")
        XCTAssertTrue(app.staticTexts["Logged 1h at Pine Cabin"].exists)
        XCTAssertLessThanOrEqual(taps, 4)
        // Undo deletes the entry again.
        app.buttons["inbox.undo"].tap()
        XCTAssertTrue(toast.waitForNonExistence(timeout: 3))
    }

    /// Beam replaced the fill caption's Undo: the pencil takes you back to your words, and the Log
    /// button names what is missing and is never dead.
    func testThePencilReturnsToTheNoteAndTheButtonNamesTheGap() {
        launch(seed: "four", extra: [])
        app.buttons["tab.logTime"].tap()
        let note = element("log.note")
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        note.tap()
        note.typeText("Fixed the sink for 2 hours\n")
        XCTAssertTrue(element("log.rentalQuestion").waitForExistence(timeout: 6), "Which rental?")
        XCTAssertEqual(saveLabel, "Pick a rental to log", "the button names the gap")
        XCTAssertTrue(app.buttons["log.save"].isEnabled)
        app.buttons["log.save"].tap()
        XCTAssertTrue(app.buttons["log.pick.property.0"].waitForExistence(timeout: 4))
        XCTAssertFalse(element("shell.toast").exists, "a gap never logs")
        element("log.readback").tap()
        XCTAssertTrue(note.waitForExistence(timeout: 4), "the card shrinks back into the field")
        XCTAssertTrue(element("log.card").waitForNonExistence(timeout: 4), "the note is shown once")
        XCTAssertTrue((note.value as? String ?? "").contains("Fixed the sink"), "\(String(describing: note.value))")
        Thread.sleep(forTimeInterval: 0.8)
        note.typeText(" at Oak St\n")
        XCTAssertTrue(element("log.card").waitForExistence(timeout: 6))
        expectation(for: NSPredicate(format: "label BEGINSWITH %@", "Log 2h at Oak Street Duplex"), evaluatedWith: app.buttons["log.save"])
        waitForExpectations(timeout: 6)
        XCTAssertFalse(element("log.rentalQuestion").exists)
    }

    // MARK: Apple's model fills the note (NoteReaderChain; -LHNoteModel scripts the model tier)

    func testModelFillsEveryField() {
        launch(seed: "four", extra: ["-LHNoteModel", "fake"])
        app.buttons["tab.logTime"].tap()
        let note = element("log.note")
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        note.tap()
        note.typeText("fixed the sink at Oak St with Mike, about 2 hours yesterday\n")
        XCTAssertTrue(element("log.card").waitForExistence(timeout: 6))
        expectation(for: NSPredicate(format: "label BEGINSWITH %@", "Log 2h at Oak Street Duplex"), evaluatedWith: app.buttons["log.save"])
        waitForExpectations(timeout: 8)
        XCTAssertTrue(app.buttons["log.property"].label.contains("Oak Street Duplex"), app.buttons["log.property"].label)
        XCTAssertTrue(app.buttons["log.category"].label.contains("Repairs"), app.buttons["log.category"].label)
        XCTAssertTrue(app.buttons["log.date"].label.contains("Yesterday"), app.buttons["log.date"].label)
        XCTAssertFalse(element("log.readback").label.contains("2 hours"), element("log.readback").label)
    }

    func testTwoRentalsLeaveThePropertyForTheUser() {
        launch(seed: "four", extra: ["-LHNoteModel", "fake"])
        app.buttons["tab.logTime"].tap()
        let note = element("log.note")
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        note.tap()
        note.typeText("Fixed the sink at Pine Cabin and mowed at Maple Court, 2 hours\n")
        XCTAssertTrue(element("log.propertyHint").waitForExistence(timeout: 8))
        XCTAssertTrue(shows("mentions 2 rentals"))
        XCTAssertTrue(element("log.rentalQuestion").exists)
        XCTAssertEqual(saveLabel, "Pick a rental to log")
    }

    func testWithoutAModelTheRulesStillFill() {
        launch(seed: "four", extra: ["-LHNoteModel", "unavailable"])
        app.buttons["tab.logTime"].tap()
        let note = element("log.note")
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        note.tap()
        note.typeText("fixed the sink at Oak St with Mike, about 2 hours yesterday\n")
        XCTAssertTrue(element("log.card").waitForExistence(timeout: 6))
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Oak Street Duplex"), evaluatedWith: app.buttons["log.property"])
        waitForExpectations(timeout: 6)
        XCTAssertTrue(saveLabel.hasPrefix("Log 2h at Oak Street Duplex"), saveLabel)
        XCTAssertFalse(element("log.reading").exists, "no drafting line without a model")
    }

    func testWhileTheModelThinksTheRulesHaveFilledAndLogStillWorks() {
        launch(seed: "four", extra: ["-LHNoteModel", "thinking"])
        app.buttons["tab.logTime"].tap()
        let note = element("log.note")
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        note.tap()
        note.typeText("fixed the sink at Oak St, 2 hours\n")
        XCTAssertTrue(element("log.reading").waitForExistence(timeout: 6), "the drafting line while Apple's model reads")
        XCTAssertTrue(app.buttons["log.property"].label.contains("Oak Street Duplex"), "the rules filled first")
        let save = app.buttons["log.save"]
        XCTAssertTrue(saveLabel.hasPrefix("Log 2h at Oak Street Duplex"), saveLabel)
        XCTAssertTrue(save.isEnabled, "the UI never blocks on the model")
        save.tap()
        XCTAssertTrue(element("shell.toast").waitForExistence(timeout: 6), "Log cancels the read and logs what is on screen")
    }

    /// "Read my notes with Apple's model" off: no model runs, the rules still fill.
    func testWithTheModelSwitchOffTheRulesStillFillAndSayWhere() {
        launch(seed: "four", extra: ["-LHNoteModel", "off"])
        app.buttons["tab.logTime"].tap()
        let note = element("log.note")
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        note.tap()
        note.typeText("fixed the sink at Oak St, 2 hours\n")
        XCTAssertTrue(element("log.card").waitForExistence(timeout: 6))
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Oak Street Duplex"), evaluatedWith: app.buttons["log.property"])
        waitForExpectations(timeout: 6)
        XCTAssertFalse(element("log.reading").exists)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(element("log.reading").exists, "no model ever reads")
    }

    /// The manual door: every field, no reading, no hours assumed.
    func testEnterDetailsYourselfNeedsNoNote() {
        launch(seed: "four", extra: [])
        app.buttons["tab.logTime"].tap()
        let enter = app.buttons["log.enterDetails"]
        XCTAssertTrue(enter.waitForExistence(timeout: 8))
        XCTAssertTrue(enter.isHittable, "the door sits in the footer, above the keyboard")
        enter.tap()
        XCTAssertTrue(element("log.card").waitForExistence(timeout: 4))
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 1), "manual entry drops the note keyboard")
        XCTAssertFalse(element("log.rentalQuestion").exists, "the door starts on the rental last logged")
        XCTAssertTrue(element("log.footnote").label.contains("(last used)"), element("log.footnote").label)
        XCTAssertTrue(element("log.hoursQuestion").waitForExistence(timeout: 4), "no hours are assumed")
        XCTAssertEqual(saveLabel, "Set the time to log")
        app.buttons["log.chip.2h"].tap()
        XCTAssertTrue(saveLabel.hasPrefix("Log 2h at"), saveLabel)
    }

    /// Zero rentals: one field, then Log creates the rental and the entry together.
    func testFirstLogCreatesTheRentalAndTheEntry() {
        launch(seed: "empty", extra: [])
        app.buttons["tab.logTime"].tap()
        let name = element("log.rentalName")
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        XCTAssertEqual(saveLabel, "Name your rental")
        name.tap()
        name.typeText("Pine Cabin")
        let note = element("log.note")
        note.tap()
        note.typeText("fixed the sink, 1 hour")
        XCTAssertTrue(element("log.fill.caption").waitForExistence(timeout: 6))
        XCTAssertTrue(saveLabel.hasPrefix("Add Pine Cabin and log 1h"), saveLabel)
        app.buttons["log.save"].tap()
        XCTAssertTrue(element("shell.toast").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Pine Cabin added · Logged 1h"].exists)
    }

    func testVoiceDeniedOffersSettingsAndDimsTheMic() {
        launch(seed: "four", extra: ["-LHVoiceDenied"])
        app.buttons["tab.logTime"].tap()
        let mic = app.buttons["log.mic"]
        XCTAssertTrue(mic.waitForExistence(timeout: 8))
        mic.tap()
        XCTAssertTrue(element("log.voice.denied").waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Turn on the microphone in Settings to talk instead of type."].exists)
        XCTAssertTrue(app.buttons["log.voice.openSettings"].isHittable)
        XCTAssertFalse(element("log.listening").exists, "nothing records")
        // Typing still works.
        element("log.note").tap()
        element("log.note").typeText("Fixed the sink at Pine Cabin, 1 hour\n")
        XCTAssertTrue(element("log.card").waitForExistence(timeout: 6))
    }

    func testVoiceFirstUseExplainsBeforeTheSystemAsks() {
        launch(seed: "four", extra: ["-LHVoiceFirstUse"])
        app.buttons["tab.logTime"].tap()
        let mic = app.buttons["log.mic"]
        XCTAssertTrue(mic.waitForExistence(timeout: 8))
        mic.tap()
        XCTAssertTrue(element("log.voice.intro").waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["log.voice.start"].isHittable)
    }

    func testTimerStartStopReviewAndLog() {
        launch(seed: "limit", extra: [])
        app.buttons["tab.logTime"].tap()
        let toTimer = app.buttons["log.startTimer"]
        XCTAssertTrue(toTimer.waitForExistence(timeout: 8))
        // Only the primary is pinned (standard §S7): the timer link scrolls with the body, so drop the
        // note's keyboard and bring the link on screen before tapping it.
        if app.buttons["log.done"].exists { app.buttons["log.done"].tap() }
        // With the keyboard up the pinned footer bar (and its 24pt fade) sits over the body's foot,
        // so scroll the link clear of it, as a person would, before tapping.
        let door = app.buttons["log.enterDetails"]
        func clear() -> Bool { toTimer.isHittable && (!door.exists || toTimer.frame.maxY <= door.frame.minY - 8 - 24) }
        let tip = app.buttons["Continue"]   // the keyboard's one-time slide-to-type card
        if tip.waitForExistence(timeout: 2) { tip.tap(); Thread.sleep(forTimeInterval: 0.6) }
        var swipes = 0
        let header = app.staticTexts["Log again"]
        while !clear() && swipes < 4 {
            // Drag the body from the "Log again" header, not the note (whose text view would scroll).
            let from = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -160)))
            swipes += 1
        }
        XCTAssertTrue(clear(), "the timer link is reachable in the body")
        toTimer.tap()
        let start = app.buttons["timer.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 4))
        XCTAssertTrue(start.isEnabled, "the only rental is preselected")
        start.tap()
        XCTAssertTrue(element("timer.card").waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Keeps running if you close this. You\u{2019}ll see it on your Lock Screen."].exists)
        // Close: it keeps running, and Today shows it.
        app.buttons["sheet.close"].tap()
        let todayStop = app.buttons["today.timer.stop"]
        XCTAssertTrue(todayStop.waitForExistence(timeout: 5), "Today's timer card replaces the floating banner")
        Thread.sleep(forTimeInterval: 61)   // run past the one-minute floor
        todayStop.tap()
        let ran = element("log.timer.ran")
        XCTAssertTrue(ran.waitForExistence(timeout: 6))
        XCTAssertTrue(shows("Timer ran 1m"), ran.label)
        XCTAssertEqual(saveLabel, "Log 15m at Pine Cabin", "a minute's run logs the 15-minute floor")
        XCTAssertTrue(shows("logging 15m"), ran.label)
        app.buttons["log.save"].tap()
        XCTAssertTrue(element("shell.toast").waitForExistence(timeout: 5))
        XCTAssertFalse(todayStop.exists)
        XCTAssertFalse(element("today.timerDraft").exists, "logged, so no draft waits")
    }

    /// Owner decision 2026-12-14: the review and the Log button show the same rounded hours, the exact
    /// run stays in the caption, and an edit to How long overrides both.
    func testTimerReviewShowsTheRoundedHoursBesideTheExactRun() {
        launch(seed: "four", extra: ["-LHOpenLog", "timerReview"])
        let save = app.buttons["log.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        let ran = element("log.timer.ran")
        XCTAssertTrue(ran.waitForExistence(timeout: 4))
        func plain(_ s: String) -> String { s.replacingOccurrences(of: "\u{00A0}", with: " ") }
        XCTAssertTrue(plain(ran.label).contains("Timer ran 1h 14m · logging 1h 15m"), ran.label)
        XCTAssertTrue(plain(save.label).hasPrefix("Log 1h 15m"), save.label)
        let howLong = element("log.hours")
        XCTAssertTrue(howLong.waitForExistence(timeout: 4))
        if !howLong.isHittable { app.swipeUp() }
        howLong.tap()
        let twoHours = app.buttons["log.chip.2h"]
        XCTAssertTrue(twoHours.waitForExistence(timeout: 4))
        twoHours.tap()
        XCTAssertTrue(plain(save.label).hasPrefix("Log 2h"), save.label)
        XCTAssertTrue(shows("logging 2h"), "the caption follows the edit")
        XCTAssertTrue(plain(ran.label).contains("Timer ran 1h 14m"), "the exact run stays")
    }

    func testDiscardingARunningTimerCanBeUndone() {
        launch(seed: "limit", extra: ["-LHOpenLog", "timerRunning"])
        let discard = app.buttons["timer.discard"]
        XCTAssertTrue(discard.waitForExistence(timeout: 10))
        discard.tap()
        XCTAssertTrue(app.staticTexts["Timer discarded"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["today.timer.stop"].exists)
        app.buttons["inbox.undo"].tap()
        XCTAssertTrue(app.buttons["today.timer.stop"].waitForExistence(timeout: 4), "the same timer is back")
    }

    func testStoppedTimerWaitsOnTodayAndLogsInOneTap() {
        launch(seed: "limit", extra: ["-LHTodayTimer", "draft"])
        let primary = app.buttons["draft.primary"]
        XCTAssertTrue(primary.waitForExistence(timeout: 10))
        XCTAssertEqual(primary.label, "Log 1h 15m", "1h 12m rounds to the nearest 15 minutes")
        XCTAssertTrue(shows("Timer ran 1h 12m at Pine Cabin"), element("draft.summary").label)
        primary.tap()
        XCTAssertTrue(app.staticTexts["Logged 1h 15m at Pine Cabin"].waitForExistence(timeout: 4))
        XCTAssertTrue(primary.waitForNonExistence(timeout: 3))
    }

    func testAFailedSaveIsSurfacedAndTheSheetStays() {
        launch(seed: "four", extra: ["-LHOpenLog", "filled", "-LHFailNextSave"])
        let save = app.buttons["log.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        save.tap()
        let error = element("log.saveError")
        XCTAssertTrue(error.waitForExistence(timeout: 4))
        XCTAssertTrue(shows("Couldn’t save this"), error.label)
        XCTAssertTrue(save.exists, "the sheet stays open with the note")
        XCTAssertFalse(element("shell.toast").exists)
        save.tap()   // the next try works
        XCTAssertTrue(element("shell.toast").waitForExistence(timeout: 5))
    }

    func testNotCountedWorkSaysSoAndStillLogs() {
        launch(seed: "four", extra: ["-LHOpenLog", "notCounted"])
        let line = element("log.notCounted")
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        XCTAssertTrue(shows("Financing doesn\u{2019}t count toward your hours."), line.label)
        XCTAssertTrue(app.buttons["log.save"].isEnabled)
    }

    func testKindOfWorkEditorGroupsTheWorkThatDoesntCount() {
        launch(seed: "four", extra: ["-LHOpenLog", "nfModel"])
        let row = app.buttons["log.category"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Doesn\u{2019}t count toward your hours")).firstMatch.waitForExistence(timeout: 4))
        // Beam: the card's "Kind of work" menu opens the full picker sheet.
        for kind in ["investing", "financing", "negotiation"] {
            XCTAssertTrue(element("picker.category.\(kind)").exists, kind)
        }
        element("picker.category.investing").tap()
        XCTAssertTrue(element("log.notCounted").waitForExistence(timeout: 4))
    }

    /// Free plan, one rental: the card says logging stays free; the rental menu's "Add a rental"
    /// carries the lock and opens the paywall.
    func testAtTheFreeLimitTheRentalEditorShowsTheLock() {
        launch(seed: "limit", extra: ["-LHOpenLog", "nfModel"])
        let row = app.buttons["log.property"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(element("log.freeLine").exists, "Free covers one rental. Your hours here stay free.")
        row.tap()
        let unlock = app.buttons["Add a rental \u{00B7} Pro"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 6))
        unlock.tap()
        XCTAssertTrue(element("paywall.secondProperty").waitForExistence(timeout: 8))
    }

    func testTheKeyboardNeverCoversTheFocusedField() {
        for size in [nil, "ax3"] as [String?] {
            app.terminate()
            launch(seed: "four", extra: sizeArgs(size))
            app.buttons["tab.logTime"].tap()
            let note = element("log.note")
            XCTAssertTrue(note.waitForExistence(timeout: 8))
            note.tap()
            note.typeText("Met the HVAC tech at Oak Street, walked through the duplex and then")
            let keyboard = app.keyboards.firstMatch
            XCTAssertTrue(keyboard.waitForExistence(timeout: 4))
            Thread.sleep(forTimeInterval: 1)
            XCTAssertLessThanOrEqual(note.frame.maxY, keyboard.frame.minY, "note clears the keyboard (\(size ?? "default"))")
            let next = app.buttons["log.next"]
            XCTAssertLessThanOrEqual(next.frame.maxY, keyboard.frame.minY, "Next rides on the keyboard (\(size ?? "default"))")
            XCTAssertFalse(app.buttons["tab.today"].isHittable, "the sheet covers the tab bar")
        }
    }

    /// 2.3 care plan: a care row opens Log time with the rental and kind filled and How long EMPTY;
    /// the Log button asks for the hours instead of logging a guess; one chip tap sets them.
    func testCarePrefillLeavesHowLongEmptyUntilAChipIsTapped() {
        launch(seed: "four", extra: ["-LHFixedNow", "2026-10-31T09:41", "-LHCareOpen", "log"])
        XCTAssertTrue(element("log.sheet").waitForExistence(timeout: 10))
        let hours = app.buttons["log.hours"]
        XCTAssertTrue(hours.waitForExistence(timeout: 4))
        XCTAssertTrue(hours.label.contains("not chosen"), hours.label)
        XCTAssertFalse(app.buttons["log.property"].label.contains("not chosen"), app.buttons["log.property"].label)
        XCTAssertFalse(app.buttons["log.category"].label.contains("not chosen"), app.buttons["log.category"].label)
        XCTAssertFalse(element("log.hoursDefault").exists, "no made-up 1h with a caution line")
        let before = app.buttons["log.save"].label
        app.buttons["log.save"].tap()
        XCTAssertFalse(element("shell.toast").waitForExistence(timeout: 1.5), "a gap never logs")
        XCTAssertEqual(app.buttons["log.save"].label, before)
        XCTAssertTrue(element("log.careChips").exists, "the chips stay; the generic editor doesn't replace them")
        let chip = app.buttons["log.careChip.fixed-60"]
        XCTAssertTrue(chip.waitForExistence(timeout: 4))
        chip.tap()
        XCTAssertNotEqual(app.buttons["log.save"].label, before, "the button now names what it will log")
        app.buttons["log.save"].tap()
        XCTAssertTrue(element("shell.toast").waitForExistence(timeout: 5))
    }

    func testPlusRouteFromOtherSurfacesOpensTheSheet() {
        launch(seed: "four", extra: [], tab: "2")
        XCTAssertTrue(app.buttons["sheet.close"].waitForExistence(timeout: 8), "the old Track tab index opens the sheet")
        app.buttons["sheet.close"].tap()
        XCTAssertTrue(app.buttons["tab.today"].isHittable)
    }

    // MARK: Retired 2.1/2.2 frames and scripts (coordinator r2, item 1)
    //
    // Beam replaced the note-first rows (DESIGN-STANDARD §1.29). Every capture or script below that
    // drove a removed element is retired here with its reason or its Beam equivalent; none is a
    // silent delete.
    //
    // - testCapture{Light,Dark}{Default,XXL,AX3}, testCaptureV2Extras, testCaptureExtras*,
    //   testCaptureFixups, testCaptureEFinal, testCaptureWhoOnly: the 2.2 rows' frames. Beam's are
    //   `testCaptureBeam*`; the states that are not Log time's card (timer, pickers, Today's timer
    //   card, the failed save, the denied mic) keep their frames in `testCaptureOtherStates*` below.
    //   - log-typed / log-filled / log-voice-filled / log-quick / log-invalid / log-keyboard: the card
    //     states `beam-typing`, `beam-review`, `beam-howLong`, `beam-question`.
    //   - log-filled-spouse ("Spouse segment"): Beam has no Who segment; Who is a card menu
    //     (`log.who`), covered by testTypeAutoFillSaveInUnderFourTaps's menus.
    //   - log-not-counted: testNotCountedWorkSaysSoAndStillLogs.
    // - testCaptureNoteFirst* (nfShots 01-12): the 2.1 prototype's 17 states; superseded by the
    //   approved round-4 Beam frames (`beam-*`). 10-enter-details-yourself → `beam-manual`, and
    //   "auto-fill turns off" is LogReadGateTests.testEnterDetailsYourselfTurnsAutoFillOff.
    // - testCaptureAIFill*, ai-*: the fill caption and the description row (`log.fill.caption`,
    //   `log.description`) are gone. The model fill is testModelFillsEveryField; "a model-written
    //   description is never saved unseen" is LogBeamDescriptionTests; "rules never write a
    //   description" is LogBeamDescriptionTests.testRulesNeverWriteADescription.
    // - testCapturePaneProbe: the 2.2 pane layout probe; Beam has no pane placement.
    // - testScriptedModelSwapShowsTheRowsOwnUndo: the row's own "updated" Undo has no Beam
    //   equivalent (no rows). Its Beam form is testALateModelAnswerUpdatesTheCard below: the late
    //   answer lands on the card's work menu, which is the edit.

    /// The post-log handoff for screen recordings: types a note into the real sheet, waits for the
    /// rules and the scripted model, taps Log (Beam). `-LHLogScript` drives it.
    func testScriptedUnfoldAndLog() {
        launch(seed: "four", scheme: "dark", extra: ["-LHNoteModel", "fake", "-LHLogScript", "full"])
        XCTAssertTrue(element("shell.toast").waitForExistence(timeout: 40), "the script logs the entry")
    }

    /// Beam form of the 2.2 "row's own Undo": a late model answer (another kind of work) lands on
    /// the card the user is reviewing; the work menu shows it and stays the way to change it.
    func testALateModelAnswerUpdatesTheCard() {
        launch(seed: "four", scheme: "light", extra: ["-LHNoteModel", "swap", "-LHLogScript", "swap", "-LHLogNoLog", "1"])
        let kind = element("log.category")
        XCTAssertTrue(kind.waitForExistence(timeout: 20), "the card shows the work menu")
        let first = kind.label
        let changed = NSPredicate(format: "label != %@", first)
        expectation(for: changed, evaluatedWith: kind)
        waitForExpectations(timeout: 12)
        XCTAssertTrue(kind.isHittable, "the menu is the edit")
    }

    /// Item 5: a swipe down during the moment must not lose the toast or its Undo.
    func testDismissingMidMomentStillShowsTheUndo() {
        launch(seed: "layouts3", extra: ["-LHOpenLog", "bCelebrate", "-LHPropertiesGoal", "mp100", "-LHHoldMoment"])
        let save = app.buttons["log.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 15))
        save.tap()
        XCTAssertTrue(element("log.houseMoment").waitForExistence(timeout: 4), "a stage-crossing entry plays the moment")
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        top.press(forDuration: 0.05, thenDragTo: bottom, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(element("shell.toast").waitForExistence(timeout: 6), "the toast shows after a swipe away")
        XCTAssertTrue(element("inbox.undo").waitForExistence(timeout: 2), "with its Undo")
    }

    // MARK: Other states' frames (not Log time's card)

    private struct Shot {
        let name: String
        let seed: String
        var extra: [String] = []
        let waitFor: String
        var settle: Double = 1.2
    }

    private let shots: [Shot] = [
        Shot(name: "log-save-failed", seed: "four", extra: ["-LHOpenLog", "saveFailed"], waitFor: "log.saveError"),
        Shot(name: "log-voice-denied", seed: "four", extra: ["-LHOpenLog", "voiceDenied", "-LHVoiceDenied"], waitFor: "log.mic"),
        Shot(name: "timer-idle", seed: "four", extra: ["-LHOpenLog", "timerIdle"], waitFor: "timer.start"),
        Shot(name: "timer-running", seed: "four", extra: ["-LHOpenLog", "timerRunning"], waitFor: "timer.card"),
        Shot(name: "timer-review", seed: "four", extra: ["-LHOpenLog", "timerReview"], waitFor: "log.save"),
        Shot(name: "picker-category", seed: "four", extra: ["-LHOpenLog", "pickerCategory"], waitFor: "picker.category", settle: 2),
        Shot(name: "picker-property", seed: "four", extra: ["-LHOpenLog", "pickerProperty"], waitFor: "picker.property", settle: 2),
        Shot(name: "today-timer-running", seed: "four", extra: ["-LHTodayTimer", "running"], waitFor: "today.timer.stop", settle: 2),
        Shot(name: "today-timer-draft", seed: "four", extra: ["-LHTodayTimer", "draft"], waitFor: "today.timerDraft", settle: 2),
        Shot(name: "today-timer-discarded", seed: "four", extra: ["-LHTodayTimer", "discarded"], waitFor: "shell.toast", settle: 1),
    ]

    func testCaptureOtherStatesLight() { for size in [nil, "xxl", "ax3"] as [String?] { captureAll(scheme: "light", size: size) } }
    func testCaptureOtherStatesDark() { for size in [nil, "xxl", "ax3"] as [String?] { captureAll(scheme: "dark", size: size) } }

    private func captureAll(scheme: String, size: String?) {
        continueAfterFailure = true
        for shot in shots {
            app.terminate()
            launch(seed: shot.seed, scheme: scheme, extra: shot.extra + sizeArgs(size))
            XCTAssertTrue(element(shot.waitFor).waitForExistence(timeout: 15), "\(shot.name): \(shot.waitFor)")
            Thread.sleep(forTimeInterval: shot.settle)
            capture("\(shot.name)-\(scheme)\(size.map { "-\($0)" } ?? "")")
            // At AX Today's timer card sits below the fold, so the plain frame matches its neighbour;
            // scroll the card on screen for a frame that shows it (gate r3).
            if size == "ax3", shot.name == "today-timer-running" || shot.name == "today-timer-draft" {
                let card = element(shot.waitFor)
                var swipes = 0
                while !card.isHittable && swipes < 6 { app.swipeUp(); swipes += 1 }
                Thread.sleep(forTimeInterval: 0.8)
                XCTAssertTrue(card.isHittable, "\(shot.name): the card is on screen after scrolling")
                capture("\(shot.name)-\(scheme)-ax3-scrolled")
            }
        }
    }

    private func sizeArgs(_ size: String?) -> [String] {
        switch size {
        case "xxl": return ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXL"]
        case "xxxl": return ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        case "ax3": return ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        case "ax5": return ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        default: return []
        }
    }

    // MARK: Beam frames (Log time v2, 2026-12-12)
    //
    // The baseline's states as the real sheet: `beam-<state>-<scheme>-<def|xxl|xxxl|ax3>.png`.
    // Bursts: `beam-logged-*` (the small win) and `beam-celebrate-*` (the house moment) capture a and b
    // frames after Log, then the toast.

    private struct BeamShot {
        let name: String
        let state: String
        let waitFor: String
        var seed = "four"
        var extra: [String] = []
        /// Taps Log, then captures these offsets (seconds after the tap) as a burst.
        var burst: [Double]? = nil
    }

    private let beamShots: [BeamShot] = [
        BeamShot(name: "entry", state: "bEntry", waitFor: "log.note"),
        BeamShot(name: "typing", state: "bTyping", waitFor: "log.note"),
        BeamShot(name: "review", state: "bReview", waitFor: "log.card"),
        BeamShot(name: "question", state: "bQuestion", waitFor: "log.rentalQuestion"),
        BeamShot(name: "howLong", state: "bHowLong", waitFor: "log.hoursQuestion"),
        BeamShot(name: "manual", state: "bManual", waitFor: "log.card"),
        BeamShot(name: "freeRental", state: "bFreeRental", waitFor: "log.freeLine", seed: "limit"),
        BeamShot(name: "logged", state: "bWin", waitFor: "log.card", burst: [0.25, 0.7, 1.6]),
        BeamShot(name: "celebrate", state: "bCelebrate", waitFor: "log.card", seed: "layouts3",
                 extra: ["-LHPropertiesGoal", "mp100", "-LHHoldMoment"], burst: [0.35, 1.2]),
    ]

    func testCaptureBeamLightDefault() { captureBeam(scheme: "light", size: nil) }
    func testCaptureBeamDarkDefault() { captureBeam(scheme: "dark", size: nil) }
    func testCaptureBeamLightXXL() { captureBeam(scheme: "light", size: "xxl") }
    func testCaptureBeamDarkXXL() { captureBeam(scheme: "dark", size: "xxl") }
    func testCaptureBeamLightXXXL() { captureBeam(scheme: "light", size: "xxxl") }
    func testCaptureBeamDarkXXXL() { captureBeam(scheme: "dark", size: "xxxl") }
    func testCaptureBeamLightAX3() { captureBeam(scheme: "light", size: "ax3", only: ["entry", "typing", "review", "howLong"]) }
    func testCaptureBeamDarkAX3() { captureBeam(scheme: "dark", size: "ax3", only: ["entry", "typing", "review", "howLong"]) }

    /// Gate r3 B-A1: at AX the entry's footer is empty, and its padding alone painted a 32pt band of
    /// the page over the first "Log again" row. The row's fill must run unbroken across its width.
    func testLogAgainRowFillIsContinuousAtAX() {
        continueAfterFailure = true
        for scheme in ["light", "dark"] {
            for (state, extra) in [("voiceDenied", ["-LHVoiceDenied"]), ("bEntry", [])] {
                app.terminate()
                launch(seed: "four", scheme: scheme, extra: ["-LHOpenLog", state] + extra + sizeArgs("ax3"))
                let row = app.buttons.matching(identifier: "log.recent").firstMatch
                XCTAssertTrue(row.waitForExistence(timeout: 15), "\(state) \(scheme): a Log again row")
                Thread.sleep(forTimeInterval: 1.2)
                let gaps = fillBreaks(in: row.frame)
                XCTAssertTrue(gaps.isEmpty, "\(state) \(scheme): the row's fill breaks at x \(gaps) (frame \(row.frame))")
            }
        }
    }

    /// Samples one line 3pt inside the row's top edge, 16pt in from each side (clear of the corner
    /// radius and the text), and returns the x positions (pt) whose colour leaves the row's fill.
    private func fillBreaks(in frame: CGRect) -> [Int] {
        let shot = XCUIScreen.main.screenshot().image
        guard let cg = shot.cgImage, let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return [-1] }
        let scale = CGFloat(cg.width) / shot.size.width
        let bpp = cg.bitsPerPixel / 8, row = cg.bytesPerRow
        let y = Int((frame.minY + 3) * scale)
        guard y >= 0, y < cg.height else { return [-2] }
        func px(_ x: Int) -> (Int, Int, Int) {
            let o = y * row + x * bpp
            return (Int(bytes[o]), Int(bytes[o + 1]), Int(bytes[o + 2]))
        }
        let x0 = Int((frame.minX + 16) * scale), x1 = Int((frame.maxX - 16) * scale)
        let ref = px(x0)
        var breaks: [Int] = []
        for x in stride(from: x0, through: min(x1, cg.width - 1), by: 1) {
            let p = px(x)
            if abs(p.0 - ref.0) > 6 || abs(p.1 - ref.1) > 6 || abs(p.2 - ref.2) > 6 {
                let pt = Int(CGFloat(x) / scale)
                if breaks.last != pt { breaks.append(pt) }
            }
        }
        return breaks
    }

    /// Tap-to-skip at runtime. XCUITest waits for the app to idle before a tap, which is after the
    /// 1.0 s win, so a timed race cannot show it. Instead the win is held (`-LHHoldMoment`: it never
    /// ends by itself) and must still be on screen 2.5 s after Log; one tap then closes the sheet.
    /// Frames: the held win before the tap, and Today after it.
    func testCaptureATapShortensTheSmallWin() {
        continueAfterFailure = true
        for scheme in ["light", "dark"] {
            app.terminate()
            launch(seed: "four", scheme: scheme, extra: ["-LHOpenLog", "bWin", "-LHHoldMoment"])
            let save = app.buttons["log.save"]
            XCTAssertTrue(save.waitForExistence(timeout: 15))
            Thread.sleep(forTimeInterval: 1.4)
            save.tap()
            Thread.sleep(forTimeInterval: 2.5)
            let card = element("log.card")
            XCTAssertTrue(card.exists, "held, the win is still on the card 2.5 s after Log (\(scheme))")
            XCTAssertFalse(element("shell.toast").exists, "no toast before the win ends (\(scheme))")
            capture("skip-win-\(scheme)-a-held")
            let tapAt = Date()
            // The win's overlay covers the sheet (a clear layer, not an accessibility element).
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
            expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: card)
            waitForExpectations(timeout: 3)
            XCTAssertTrue(element("shell.toast").waitForExistence(timeout: 2), "the toast with Undo shows (\(scheme))")
            let line = String(format: "SKIPWIN %@ tap→sheet gone %.2f s (held win: never ends untapped)", scheme, Date().timeIntervalSince(tapAt))
            print(line)
            let note = XCTAttachment(string: line); note.name = "skip-win-\(scheme)"; note.lifetime = .keepAlways; add(note)
            capture("skip-win-\(scheme)-b-closed")
        }
    }

    /// The entry state as it opens for real: the note takes focus and the keyboard fills the band
    /// above "Enter details yourself" (the density exemption's proof).
    func testCaptureBeamEntryKeyboard() {
        continueAfterFailure = true
        for scheme in ["light", "dark"] {
            for size in [nil, "xxl"] as [String?] {
                app.terminate()
                launch(seed: "four", scheme: scheme, extra: sizeArgs(size))
                app.buttons["tab.logTime"].tap()
                XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8), "the note takes focus on open")
                // The keyboard's one-time "slide to type" card would sit over it.
                let tip = app.buttons["Continue"]
                if tip.waitForExistence(timeout: 2) { tip.tap(); Thread.sleep(forTimeInterval: 0.6) }
                let enter = app.buttons["log.enterDetails"]
                XCTAssertTrue(enter.waitForExistence(timeout: 4))
                XCTAssertLessThanOrEqual(enter.frame.maxY, app.keyboards.firstMatch.frame.minY, "the door sits above the keyboard")
                Thread.sleep(forTimeInterval: 1.2)
                capture("beam-entryKeyboard-\(scheme)-\(size ?? "def")")
            }
        }
    }

    /// Re-capture one state at every size (after a fix to that state).
    func testCaptureBeamQuestionLight() { for size in [nil, "xxl", "xxxl"] as [String?] { captureBeam(scheme: "light", size: size, only: ["question"]) } }
    func testCaptureBeamQuestionDark() { for size in [nil, "xxl", "xxxl"] as [String?] { captureBeam(scheme: "dark", size: size, only: ["question"]) } }

    private func captureBeam(scheme: String, size: String?, only: Set<String>? = nil) {
        continueAfterFailure = true
        let tag = size ?? "def"
        for shot in beamShots where only?.contains(shot.name) ?? true {
            app.terminate()
            launch(seed: shot.seed, scheme: scheme, extra: ["-LHOpenLog", shot.state] + shot.extra + sizeArgs(size))
            XCTAssertTrue(element(shot.waitFor).waitForExistence(timeout: 15), "\(shot.name): \(shot.waitFor)")
            let tip = app.buttons["Continue"]
            if tip.exists { tip.tap(); Thread.sleep(forTimeInterval: 0.6) }
            Thread.sleep(forTimeInterval: 1.4)
            let base = "beam-\(shot.name)-\(scheme)-\(tag)"
            guard let burst = shot.burst else {
                capture(base)
                continue
            }
            let save = app.buttons["log.save"]
            XCTAssertTrue(save.isHittable, "\(shot.name): Log")
            let start = Date()
            save.tap()
            for (i, offset) in burst.enumerated() {
                let wait = offset - Date().timeIntervalSince(start)
                if wait > 0 { Thread.sleep(forTimeInterval: wait) }
                if i == burst.count - 1 && !shot.extra.contains("-LHHoldMoment") {
                    // The last frame is Today with the toast: wait until the sheet has fully gone.
                    XCTAssertTrue(element("log.sheet").waitForNonExistence(timeout: 8), "\(shot.name): the sheet closes")
                    Thread.sleep(forTimeInterval: 1.0)
                }
                capture(i == 0 ? base : "\(base)-\(Character(UnicodeScalar(97 + i)!))")
            }
        }
    }

    // MARK: Helpers

    private func launch(seed: String, scheme: String = "light", extra: [String], tab: String = "0") {
        app.launchArguments = [
            UITestIsolation.resetProfilesArgument,
            "-LHMockScenario", "occasional",
            "-LHPropertiesSeed", seed,
            "-LHInitialTab", tab,
            "-LHColorScheme", scheme,
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
        ] + extra
        app.launch()
        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 15) || app.buttons["sheet.close"].waitForExistence(timeout: 25)
                      || element("shell.toast").exists)   // the toast state logs and dismisses the sheet before the bar is reachable
        Thread.sleep(forTimeInterval: 2.5)
        let tip = app.buttons["Continue"]
        if tip.exists { tip.tap() }
    }

    private func capture(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["LH_CAPTURE_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }
}
