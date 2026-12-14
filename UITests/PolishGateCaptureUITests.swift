import XCTest

/// Frames for the visual gates of the Log time v2 polish round (AX titles, Settings hairlines after an
/// in-app theme switch, the timer, Today at AX, one mic button, stay copy, stacked segmented tint,
/// the onboarding stay step). Gated on `LH_CAPTURE_DIR`, so a plain test run skips it.
///
/// The host sets the look with `xcrun simctl ui <udid> appearance light|dark` and
/// `simctl ui <udid> content_size <category>`; the app follows the system.
/// Env: `TEST_RUNNER_LH_CAPTURE_DIR=<dir>`, `TEST_RUNNER_LH_CAPTURE_MODE=light|dark`,
/// `TEST_RUNNER_LH_CAPTURE_SIZE=default|ax3|ax5`. Writes `<screen>-<mode>-<size>[-<state>].png`.
final class PolishGateCaptureUITests: XCTestCase {
    private var app: XCUIApplication!
    private let env = ProcessInfo.processInfo.environment

    private var mode: String { env["LH_CAPTURE_MODE"] ?? "light" }
    private var size: String { env["LH_CAPTURE_SIZE"] ?? "default" }

    override func setUpWithError() throws {
        try super.setUpWithError()
        guard let dir = env["LH_CAPTURE_DIR"], !dir.isEmpty else { throw XCTSkip("LH_CAPTURE_DIR not set") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        UITestIsolation.resetStoreKit()
        continueAfterFailure = true
        app = XCUIApplication()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    // MARK: Tab and collection roots: at rest and with the compact bar

    func testTabRoots() {
        let roots: [(String, [String])] = [
            ("today", ["-LHMockScenario", "frequent", "-LHInitialTab", "0"]),
            ("inbox", ["-LHMockScenario", "frequent", "-LHSeedSuggestions", "inbox", "-LHInitialTab", "5",
                       "-LHFixedNow", "2026-10-16T15:00"]),
            ("records", ["-LHMockScenario", "frequent", "-LHInitialTab", "6"]),
            ("rentals", ["-LHMockScenario", "occasional", "-LHPropertiesSeed", "four", "-LHInitialTab", "1"]),
            ("reports", ["-LHMockScenario", "frequent", "-LHInitialTab", "3"]),
            ("settings", ["-LHMockScenario", "frequent", "-LHInitialTab", "4"]),
        ]
        for (name, args) in roots {
            launch(args)
            _ = element("screen.header").waitForExistence(timeout: 25)
            Thread.sleep(forTimeInterval: 2)
            capture(name)
            // The compact bar: scroll until the header has left.
            let compact = element("screen.compactTitle")
            var swipes = 0
            while !compact.exists && swipes < 4 { app.swipeUp(velocity: .slow); swipes += 1 }
            capture(name, state: "compact")
        }
    }

    // MARK: Record edit (title and the stacked Who control)

    func testRecordEdit() {
        launch(["-LHMockScenario", "frequent", "-LHInitialTab", "6"])
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "records.row.")).firstMatch
        _ = row.waitForExistence(timeout: 40)
        var swipes = 0
        while !row.isHittable && swipes < 4 { app.swipeUp(); swipes += 1 }
        row.tap()
        let edit = app.buttons["entry.edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        edit.tap()
        _ = app.buttons["entry.save"].waitForExistence(timeout: 8)
        capture("record-edit")
        let spouse = app.buttons["Spouse"]
        guard scrollTo(spouse) else { return XCTFail("Who segments not reachable") }
        capture("record-edit", state: "who")
        if tapUnselected([app.buttons["Me"], spouse]) { capture("record-edit", state: "who-alt") }
    }

    // MARK: Onboarding first rental: the stay control clears the pinned footer

    func testOnboardingStay() {
        launch(["-LHOnboardingStep", "property", "-LHOnbRental", "both", "-LHFakeCalendar", "granted",
                "-LHFakeNotifications", "granted"])
        let kind = element("property-kind")
        XCTAssertTrue(kind.waitForExistence(timeout: 25))
        Thread.sleep(forTimeInterval: 2)
        capture("onboarding-stay")
        let last = kind.buttons.element(boundBy: max(0, kind.buttons.count - 1))
        scrollTo(last)
        // Scroll to the end of the page: the whole control and its footnote must clear the footer.
        app.swipeUp(velocity: .slow); app.swipeUp(velocity: .slow)
        capture("onboarding-stay", state: "scrolled")
    }

    // MARK: Edit rental: title at rest, the stay control scrolled into view

    func testRentalEdit() {
        launch(["-LHMockScenario", "occasional", "-LHPropertiesSeed", "four", "-LHInitialTab", "1", "-LHOpenFirstPropertyEdit"])
        let stay = element("property.stay")
        XCTAssertTrue(stay.waitForExistence(timeout: 25))
        Thread.sleep(forTimeInterval: 1.5)
        capture("rental-edit")
        guard scrollTo(stay.buttons.element(boundBy: max(0, stay.buttons.count - 1))) else { return XCTFail("Stay not reachable") }
        capture("rental-edit", state: "stay")
    }

    // MARK: Settings: switch Appearance in-app (no relaunch) and look at the hairlines

    func testSettingsAppearanceSwitch() {
        launch(["-LHMockScenario", "frequent", "-LHInitialTab", "4"])
        let auto = app.buttons["Auto"]
        guard scrollTo(auto) else { return XCTFail("Appearance not reachable") }
        if !auto.isSelected { auto.tap() }
        capture("settings-switch", state: "before")
        // Light system → pick Dark; dark system → pick Light.
        let target = mode == "dark" ? "Light" : "Dark"
        app.buttons[target].tap()
        Thread.sleep(forTimeInterval: 1)
        capture("settings-switch", state: "to-\(target.lowercased())")
        // Scroll the rest of the list under the new theme, then back, so every hairline is seen.
        app.swipeUp(velocity: .slow)
        capture("settings-switch", state: "to-\(target.lowercased())-scrolled")
        app.swipeDown(velocity: .slow)
        if app.buttons["Auto"].exists { app.buttons["Auto"].tap() }   // restore
    }

    // MARK: Timer: idle, running, review

    func testTimerStates() {
        for (state, ready) in [("timerIdle", "timer.start"), ("timerRunning", "timer.stop"), ("timerReview", "log.save")] {
            launch(["-LHMockScenario", "frequent", "-LHInitialTab", "0", "-LHOpenLog", state])
            XCTAssertTrue(app.buttons[ready].waitForExistence(timeout: 12), state)
            Thread.sleep(forTimeInterval: 1.5)
            capture("timer", state: state.replacingOccurrences(of: "timer", with: "").lowercased())
            if state == "timerReview" && size != "default" {
                // At AX the review scrolls: Who, "Receipt or photo" and Discard sit at the very end.
                let discard = app.buttons["log.discard"]
                for _ in 0..<10 where !(discard.exists && discard.isHittable) {
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                        .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
                }
                // One more drag settles the scroll view at its end.
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
                XCTAssertTrue(discard.isHittable, "Discard is reachable at the end of the review")
                capture("timer", state: "review-scrolled")
            }
            if state == "timerIdle" && size != "default" {
                // At AX the 0:00 and "Log time instead" sit below the rows: show them scrolled.
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
                capture("timer", state: "idle-scrolled")
            }
            if state == "timerRunning" {
                // At AX the block is taller than the sheet: the meta line and the note scroll into view.
                let note = app.staticTexts["timer.keepsRunning"]
                XCTAssertTrue(note.waitForExistence(timeout: 5), "the note is in the running sheet at every size")
                if size != "default" {
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                        .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)))
                    capture("timer", state: "running-scrolled")
                }
            }
        }
    }

    /// Round 3: a timer at 23:59:59 (the widest clock, 10h and over) shows every digit, no "…".
    func testTimerLongRunning() {
        launch(["-LHMockScenario", "frequent", "-LHInitialTab", "0", "-LHOpenLog", "timerRunning", "-LHTimerElapsed", "86399"])
        XCTAssertTrue(app.buttons["timer.stop"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.descendants(matching: .any)["timer.clock"].waitForExistence(timeout: 5))
        let spoken = app.descendants(matching: .any)["timer.clock"].label
        XCTAssertTrue(spoken.hasPrefix("Running for 2"), "the seeded 23:59:59 reached the clock: \(spoken)")
        capture("timer", state: "running-235959")
    }

    // MARK: Log time main entry: the mic idle, listening, off in Settings

    func testLogMicStates() {
        let states: [(String, [String])] = [
            ("idle", ["-LHOpenLog", "bEntry"]),
            ("listening", ["-LHOpenLog", "nfListening"]),
            ("off", ["-LHOpenLog", "bEntry", "-LHVoiceDenied"]),
        ]
        for (name, args) in states {
            launch(["-LHMockScenario", "frequent", "-LHInitialTab", "0"] + args)
            XCTAssertTrue(app.descendants(matching: .any)["log.mic"].firstMatch.waitForExistence(timeout: 12), name)
            Thread.sleep(forTimeInterval: 1.5)
            capture("log-mic", state: name)
        }
        // The other mic site (the note card in timer review): one frame, the same button.
        launch(["-LHMockScenario", "frequent", "-LHInitialTab", "0", "-LHOpenLog", "timerReview"])
        XCTAssertTrue(app.descendants(matching: .any)["log.mic"].firstMatch.waitForExistence(timeout: 12))
        Thread.sleep(forTimeInterval: 1.5)
        capture("log-mic", state: "review")
    }

    // MARK: Today → Inbox → Today (the §H.4 page on Today only)

    func testTodayTabSwitch() {
        launch(["-LHMockScenario", "frequent", "-LHInitialTab", "0"])
        Thread.sleep(forTimeInterval: 3)
        capture("tabswitch", state: "1-today")
        app.tabBars.firstMatch.buttons["Inbox"].tap()
        Thread.sleep(forTimeInterval: 1.5)
        capture("tabswitch", state: "2-inbox")
        app.tabBars.firstMatch.buttons["Today"].tap()
        Thread.sleep(forTimeInterval: 1.5)
        capture("tabswitch", state: "3-today")
    }

    // MARK: Helpers

    private func launch(_ extra: [String]) {
        app.terminate()
        let args = [UITestIsolation.resetProfilesArgument, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments = args + extra
        app.launch()
        Thread.sleep(forTimeInterval: 3)   // the launch splash swallows taps until it fades
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @discardableResult
    private func scrollTo(_ target: XCUIElement, maxSwipes: Int = 12) -> Bool {
        _ = target.waitForExistence(timeout: 10)
        var swipes = 0
        while !(target.exists && target.isHittable) && swipes < maxSwipes {
            app.swipeUp(velocity: .slow)
            swipes += 1
        }
        if target.exists && target.isHittable && target.frame.maxY > app.frame.height * 0.75 { app.swipeUp(velocity: .slow) }
        return target.exists && target.isHittable
    }

    @discardableResult
    private func tapUnselected(_ candidates: [XCUIElement]) -> Bool {
        for candidate in candidates where candidate.exists && candidate.isHittable && !candidate.isSelected {
            candidate.tap()
            return true
        }
        XCTFail("no unselected segment to tap")
        return false
    }

    private func capture(_ screen: String, state: String? = nil) {
        Thread.sleep(forTimeInterval: 1.2)
        let name = "\(screen)-\(mode)-\(size)" + (state.map { "-\($0)" } ?? "")
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = env["LH_CAPTURE_DIR"], !dir.isEmpty {
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }
}
