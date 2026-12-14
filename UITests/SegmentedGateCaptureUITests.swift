import XCTest

/// Frames of every `LHSegmented` caller for the visual gate of the segmented-control restyle (the
/// selected segment filled with action blue). Gated on `LH_CAPTURE_DIR`, so a plain test run skips it.
///
/// The host sets the look with `xcrun simctl ui <udid> appearance light|dark` and
/// `simctl ui <udid> content_size <category>`; the app follows the system (no `-LHColorScheme`).
/// Env: `TEST_RUNNER_LH_CAPTURE_DIR=<dir>`, `TEST_RUNNER_LH_CAPTURE_MODE=light|dark`,
/// `TEST_RUNNER_LH_CAPTURE_SIZE=default|ax5`. Writes `<screen>-<mode>-<size>.png`, plus `-alt.png`
/// with a non-first segment selected where that is cheap. One test per screen.
final class SegmentedGateCaptureUITests: XCTestCase {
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

    // MARK: Screens

    /// SettingsView.swift:811, Appearance (Auto / Light / Dark).
    func testSettingsAppearance() {
        launch(["-LHMockScenario", "frequent", "-LHInitialTab", "4"])
        let auto = app.buttons["Auto"]
        guard scrollTo(auto) else { return XCTFail("Appearance segments not reachable") }
        // A choice from an earlier run can persist: start every frame from Auto.
        if !auto.isSelected { auto.tap() }
        capture("settings-appearance")
        // Alt: pick the theme that differs from the system look, so the whole screen visibly changes.
        let other = app.buttons[mode == "dark" ? "Light" : "Dark"]
        other.tap()
        capture("settings-appearance", alt: true)
        auto.tap()   // restore
    }

    /// SettingsView.swift:1077, Filing and goal, Add rental sheet, Type.
    func testFilingAddRental() {
        launch(["-LHMockScenario", "frequent", "-LHInitialTab", "4", "-LHOpenFilingFromSettings"])
        XCTAssertTrue(element("taxProfile.screen").waitForExistence(timeout: 25))
        let add = element("taxProfile.addRental")
        guard scrollTo(add) else { return XCTFail("Add rental not reachable") }
        add.tap()
        XCTAssertTrue(element("taxProfile.addRental.save").waitForExistence(timeout: 8))
        capture("filing-add-rental")
        // At AX5 the second row sits under the sheet's footer: scroll the sheet until it can be tapped.
        let short = app.buttons["Short stays"]
        var pulls = 0
        while short.exists && !short.isHittable && pulls < 4 { app.swipeUp(velocity: .slow); pulls += 1 }
        if tapUnselected([app.buttons["Long stays"], short]) { capture("filing-add-rental", alt: true) }
    }

    /// TimeEntryDetailView.swift:273, record edit, Who.
    func testRecordEditWho() {
        launch(["-LHMockScenario", "frequent", "-LHInitialTab", "6"])
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "records.row.")).firstMatch
        _ = row.waitForExistence(timeout: 40)   // slow to appear at AX sizes; the later steps fail loudly if it never does
        var swipes = 0
        while !row.isHittable && swipes < 4 { app.swipeUp(); swipes += 1 }
        row.tap()
        let edit = app.buttons["entry.edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        edit.tap()
        // The Save button sits under the title at AX sizes; the Who segments are what the frame is for.
        _ = app.buttons["entry.save"].waitForExistence(timeout: 8)
        let spouse = app.buttons["Spouse"]
        guard scrollTo(spouse) else { return XCTFail("Who segments not reachable") }
        capture("record-edit-who")
        // The seeded record is Spouse's: the alt frame selects Me (the segment that is not selected).
        if tapUnselected([app.buttons["Me"], spouse]) { capture("record-edit-who", alt: true) }
    }

    /// SuggestionConfirmSheet.swift:318, Inbox confirm sheet, Who.
    func testInboxConfirmWho() {
        launch(["-LHMockScenario", "emptyMainTabs", "-LHSeedSuggestions", "inbox", "-LHInitialTab", "5",
                "-LHFixedNow", "2026-10-16T15:00"])
        let plumber = element("inbox.row.cal:debug-plumber")
        XCTAssertTrue(plumber.waitForExistence(timeout: 25))
        Thread.sleep(forTimeInterval: 2)
        var swipes = 0
        while !plumber.isHittable && swipes < 6 { app.swipeUp(velocity: .slow); swipes += 1 }
        plumber.tap()
        XCTAssertTrue(app.buttons["confirm.log"].waitForExistence(timeout: 8))
        let spouse = element("confirm.who").buttons["Spouse"]
        guard scrollTo(spouse) else { return XCTFail("Who segments not reachable") }
        capture("inbox-confirm-who")
        spouse.tap()
        capture("inbox-confirm-who", alt: true)
    }

    /// ReportsView.swift:233, Reports, Goal.
    func testReportsGoal() {
        launch(["-LHMockScenario", "frequent", "-LHInitialTab", "3"])
        let goal = element("reports.goal")
        XCTAssertTrue(goal.waitForExistence(timeout: 25))
        Thread.sleep(forTimeInterval: 1)
        capture("reports-goal")
        let buttons = goal.buttons
        if buttons.count > 1 { buttons.element(boundBy: 1).tap(); capture("reports-goal", alt: true) }
    }

    /// RentalEditSheet.swift:220, Edit rental, How guests stay (stacked options at AX sizes).
    func testRentalEditStay() {
        launch(["-LHMockScenario", "occasional", "-LHPropertiesSeed", "four", "-LHInitialTab", "1", "-LHOpenFirstPropertyEdit"])
        let stay = element("property.stay")
        XCTAssertTrue(stay.waitForExistence(timeout: 25))
        guard scrollTo(stay) else { return XCTFail("Stay question not reachable") }
        capture("rental-edit-stay")
        let options = stay.buttons
        if options.count > 1, tapUnselected([options.element(boundBy: 0), options.element(boundBy: 1)]) { capture("rental-edit-stay", alt: true) }
    }

    /// LHComponentSheet.swift:176, the component board, page 3 (Me / Spouse).
    func testComponentBoardSegmented() {
        launch(["-LHMockScenario", "frequent", "-LHInitialTab", "0", "-LHComponentSheet", "3"])
        XCTAssertTrue(element("lh.componentSheet.3").waitForExistence(timeout: 25))
        let spouse = app.buttons["Spouse"]
        guard scrollTo(spouse) else { return XCTFail("Segmented not reachable on the board") }
        capture("component-board-segmented")
        spouse.tap()
        capture("component-board-segmented", alt: true)
    }

    /// OnboardingSteps.swift:453, Onboarding, first rental, Which kind is this one?
    func testOnboardingPropertyKind() {
        launch(["-LHOnboardingStep", "property", "-LHOnbRental", "both", "-LHFakeCalendar", "granted", "-LHFakeNotifications", "granted"])
        let kind = element("property-kind")
        XCTAssertTrue(kind.waitForExistence(timeout: 25))
        Thread.sleep(forTimeInterval: 2)
        // At AX5 the page is taller than the screen: bring the control into view first.
        scrollTo(kind.buttons.firstMatch)
        capture("onboarding-property-kind")
        let long = app.buttons["Long stays"]
        if long.exists { long.tap(); capture("onboarding-property-kind", alt: true) }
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
            // A drag from low on the screen, not `swipeUp`: at AX5 the filing screen ignored the
            // synthesized swipe from the centre while a plain drag scrolled it (2026-12-13).
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            swipes += 1
        }
        // Nudge the control clear of the tab bar and the home indicator.
        if target.exists && target.isHittable && target.frame.maxY > app.frame.height * 0.8 { app.swipeUp(velocity: .slow) }
        return target.exists && target.isHittable
    }

    /// Taps the first of `candidates` that exists and is not selected, so an alt frame always changes the
    /// selection whatever the seed started on. Returns false when nothing could be tapped.
    @discardableResult
    private func tapUnselected(_ candidates: [XCUIElement]) -> Bool {
        for candidate in candidates where candidate.exists && candidate.isHittable && !candidate.isSelected {
            candidate.tap()
            return true
        }
        XCTFail("no unselected segment to tap")
        return false
    }

    private func capture(_ screen: String, alt: Bool = false) {
        Thread.sleep(forTimeInterval: 1.2)
        let name = "\(screen)-\(mode)-\(size)\(alt ? "-alt" : "")"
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
