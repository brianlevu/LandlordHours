import XCTest

/// Visual-gate frames for WP3 (attachments; exported from the xcresult). Run one theme per boot:
/// `-only-testing:LandlordHoursUITests/InboxCaptureUITests/testCaptureLight` with the simulator
/// appearance pinned to light, then the dark one.
final class InboxCaptureUITests: XCTestCase {
    private var app: XCUIApplication!

    /// `TEST_RUNNER_LH_CAPTURE_DIR` when the runner sets it; otherwise the test's temp folder, so
    /// a plain run drives the same flows and passes without needing the variable.
    private func captureDirectory() -> URL {
        if let dir = ProcessInfo.processInfo.environment["LH_CAPTURE_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: dir)
        }
        return URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("inbox-capture")
    }

    override func setUp() {
        super.setUp()
        UITestIsolation.resetStoreKit()
        continueAfterFailure = true
        app = XCUIApplication()
    }

    func testCaptureLight() { capture(scheme: "light") }
    func testCaptureDark() { capture(scheme: "dark") }

    /// Integration frames: the Inbox and its confirm sheet at default and XXL, light and dark,
    /// written as PNGs to `TEST_RUNNER_LH_CAPTURE_DIR` (`inbox-<size>-<scheme>.png`).
    func testCaptureSizesToDirectory() {
        let out = captureDirectory()
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        func write(_ name: String) {
            Thread.sleep(forTimeInterval: 1.2)
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent("\(name).png"))
        }
        for (size, category) in [("default", nil), ("xxl", "UICTContentSizeCategoryXXL")] as [(String, String?)] {
            for scheme in ["light", "dark"] {
                let sizeArgs = category.map { ["-UIPreferredContentSizeCategoryName", $0] } ?? []
                launch(seed: "inbox", scheme: scheme, extra: sizeArgs)
                let showing = app.descendants(matching: .any)["inbox.row.cal:debug-showing"]
                XCTAssertTrue(showing.waitForExistence(timeout: 20))
                write("inbox-\(size)-\(scheme)")
                app.swipeUp()
                write("inbox-\(size)-\(scheme)-scrolled")
                app.swipeDown(); app.swipeDown()
                Thread.sleep(forTimeInterval: 1.0)
                showing.tap()
                if app.buttons["confirm.log"].waitForExistence(timeout: 5) {
                    write("inbox-confirm-sheet-\(size)-\(scheme)")
                    app.swipeUp()
                    write("inbox-confirm-sheet-\(size)-\(scheme)-scrolled")
                } else {
                    XCTFail("confirm sheet \(size) \(scheme)")
                }
            }
        }
    }

    /// The free-limit confirm sheet (conversion path) at default, XXL and AX3, light and dark:
    /// `limit-sheet-<size>-<scheme>.png` plus a scrolled frame, to `TEST_RUNNER_LH_CAPTURE_DIR`.
    func testCaptureFreeLimitSheetToDirectory() {
        let out = captureDirectory()
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        func write(_ name: String) {
            Thread.sleep(forTimeInterval: 1.2)
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent("\(name).png"))
        }
        let sizes: [(String, String?)] = [("default", nil), ("xxl", "UICTContentSizeCategoryXXL"),
                                          ("ax3", "UICTContentSizeCategoryAccessibilityXL")]
        for (size, category) in sizes {
            for scheme in ["light", "dark"] {
                let sizeArgs = category.map { ["-UIPreferredContentSizeCategoryName", $0] } ?? []
                launch(seed: "limit", scheme: scheme, extra: sizeArgs)
                let row = app.buttons["inbox.row.cal:debug-limit-showing"]
                XCTAssertTrue(row.waitForExistence(timeout: 20), "limit row \(size) \(scheme)")
                Thread.sleep(forTimeInterval: 1.0)
                row.tap()
                let unlock = app.buttons["confirm.unlockPro"]
                XCTAssertTrue(unlock.waitForExistence(timeout: 5), "pinned Unlock Pro \(size) \(scheme)")
                write("limit-sheet-\(size)-\(scheme)")
                // The back-out: pinned above the primary below AX, after the content at AX.
                let keep = app.buttons["confirm.keepForPro"]
                var swipes = 0
                while !(keep.exists && keep.isHittable) && swipes < 8 {
                    app.descendants(matching: .any)["confirm.sheet"].firstMatch.swipeUp(velocity: .slow); swipes += 1
                }
                XCTAssertTrue(keep.isHittable, "Keep it in my inbox reachable \(size) \(scheme)")
                XCTAssertTrue(unlock.isHittable, "Unlock Pro stays pinned \(size) \(scheme)")
                if swipes > 0 { write("limit-sheet-\(size)-\(scheme)-scrolled") }
            }
        }
    }

    /// Swipe-right log + Undo, then swipe-left dismiss, for the 30 fps video. The run script
    /// records the simulator and trims to the VIDEO_MARK lines, so the clip starts on the inbox.
    func testRecordSwipeLogUndo() {
        // The Showing is at Oak Street Duplex, the second rental: view-only on the 2.3 free plan
        // (logging there needs Pro), so the recording runs as a Pro owner, like InboxUITests.
        launch(seed: "inbox", scheme: "light", extra: ["-LHPlanFounding"])
        let showing = app.descendants(matching: .any)["inbox.row.cal:debug-showing"]
        XCTAssertTrue(showing.waitForExistence(timeout: 20))
        let tab = app.tabBars.firstMatch.buttons["Inbox"]
        // 8 seeded, 2 of them "Not sure" (2.3 F): the badge counts the 6 likely items only.
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH '6'"), object: tab)
        XCTAssertEqual(XCTWaiter().wait(for: [settled], timeout: 10), .completed)
        Thread.sleep(forTimeInterval: 1.0)
        print("VIDEO_MARK_START \(Date().timeIntervalSince1970)")
        Thread.sleep(forTimeInterval: 1.0)

        // Swipe right: log (saved at once, Undo for 8 s, §1.19).
        drag(showing, right: true)
        let undo = app.buttons["inbox.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "Swipe-right logged")
        Thread.sleep(forTimeInterval: 1.8)
        undo.tap()
        XCTAssertTrue(showing.waitForExistence(timeout: 5), "Undo brought it back")
        Thread.sleep(forTimeInterval: 1.8)

        // Swipe left: not rental work, on the Not sure item (2.3 F: it sits behind the Not sure row).
        openNotSure()
        let sam = app.descendants(matching: .any)["inbox.row.cal:debug-call-sam"]
        XCTAssertTrue(sam.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1.0)
        drag(sam, right: false)
        XCTAssertTrue(app.staticTexts["Marked not rental work"].waitForExistence(timeout: 3), "Swipe-left dismissed")
        Thread.sleep(forTimeInterval: 2.0)
        print("VIDEO_MARK_END \(Date().timeIntervalSince1970)")
    }

    /// 2.3 F: "Not sure" items sit behind one collapsed row under the To confirm card.
    private func openNotSure() {
        let maybe = app.descendants(matching: .any)["inbox.maybe.row"]
        let tabTop = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY : app.frame.maxY
        for _ in 0..<8 where !(maybe.exists && maybe.isHittable && maybe.frame.maxY < tabTop - 8) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(maybe.exists, "The Not sure row is under the To confirm card")
        maybe.tap()
        XCTAssertTrue(app.descendants(matching: .any)["inbox.maybe.screen"].waitForExistence(timeout: 5))
    }

    private func drag(_ element: XCUIElement, right: Bool) {
        let from = element.coordinate(withNormalizedOffset: CGVector(dx: right ? 0.08 : 0.92, dy: 0.5))
        let to = element.coordinate(withNormalizedOffset: CGVector(dx: right ? 1.1 : -0.1, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0)
    }

    private func launch(seed: String, scheme: String, extra: [String] = [], tab: String = "5") {
        app.terminate()
        var args = InboxUITests.arguments(seed: seed, scheme: scheme, extra: extra)
        if let index = args.firstIndex(of: "-LHInitialTab") { args[index + 1] = tab }
        app.launchArguments = args
        app.launch()
    }

    private func shoot(_ name: String, _ scheme: String) {
        Thread.sleep(forTimeInterval: 1.2)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name)-\(scheme)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func capture(scheme: String) {
        // 1. Inbox with items.
        launch(seed: "inbox", scheme: scheme)
        XCTAssertTrue(app.descendants(matching: .any)["inbox.row.cal:debug-showing"].waitForExistence(timeout: 20))
        shoot("inbox", scheme)
        app.swipeUp()
        shoot("inbox-scrolled", scheme)

        // 2. Confirm sheet (scheduled hours, spouse on).
        app.swipeDown()
        let plumber = app.descendants(matching: .any)["inbox.row.cal:debug-plumber"]
        if plumber.waitForExistence(timeout: 5) {
            Thread.sleep(forTimeInterval: 1.0)
            for _ in 0..<4 where !plumber.isHittable { app.swipeDown() }
            plumber.tap()
        }
        XCTAssertTrue(app.buttons["confirm.log"].waitForExistence(timeout: 5))
        shoot("confirm-sheet", scheme)

        // 2b. Confirm sheet for a not-sure, no-property item.
        launch(seed: "inbox", scheme: scheme)
        let sam = app.descendants(matching: .any)["inbox.row.cal:debug-call-sam"]
        // 2.3 F: a Not sure item sits behind the Not sure row, so open it first.
        XCTAssertTrue(app.descendants(matching: .any)["inbox.row.cal:debug-showing"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 2.0)
        openNotSure()
        XCTAssertTrue(sam.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1.0)
        sam.tap()
        XCTAssertTrue(app.buttons["confirm.log"].waitForExistence(timeout: 5))
        shoot("confirm-sheet-notsure", scheme)

        // 3. Empty inbox (calendar on).
        launch(seed: "empty", scheme: scheme)
        XCTAssertTrue(app.descendants(matching: .any)["inbox.empty"].waitForExistence(timeout: 20))
        shoot("inbox-empty", scheme)

        // 4. What's new (upgraders): the house, then the calendar ask.
        launch(seed: "backfill", scheme: scheme, extra: ["-LHShowWhatsNew", "-LHFakeCalendar", "granted", "-LHHoldBackfillScan"], tab: "0")
        XCTAssertTrue(app.descendants(matching: .any)["onb.whatsNew"].waitForExistence(timeout: 20))
        shoot("whatsnew", scheme)
        app.buttons["onb-primary"].tap()
        Thread.sleep(forTimeInterval: 2.0)
        shoot("whatsnew-calendar", scheme)

        // 5. Backfill: streaming in the Inbox (held halfway), then the reveal and the list.
        app.buttons["onb-primary"].tap()                       // Look at my calendar (fake allow, held scan)
        XCTAssertTrue(app.buttons["onb-secondary"].waitForExistence(timeout: 5))
        app.buttons["onb-secondary"].tap()                     // visit-end note: Not now → Today
        app.tabBars.firstMatch.buttons["Inbox"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["inbox.backfill.header"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5)
        shoot("backfill-scanning", scheme)
        launch(seed: "backfill", scheme: scheme, extra: ["-LHFakeCalendar", "granted"])
        let setup = app.buttons["inbox.empty.setup"]
        XCTAssertTrue(setup.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 2.0)
        setup.tap()
        XCTAssertTrue(app.buttons["capture.priming.continue"].waitForExistence(timeout: 5))
        app.descendants(matching: .any)["capture.toggle.calendar"].tap()
        Thread.sleep(forTimeInterval: 1.0)
        app.buttons["capture.priming.continue"].tap()
        let review = app.buttons["backfill-review"]
        if review.waitForExistence(timeout: 15) {
            Thread.sleep(forTimeInterval: 2.8)
            shoot("backfill-reveal", scheme)
            review.tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["inbox.row.cal:debug-bf-0"].waitForExistence(timeout: 20))
        shoot("backfill-results", scheme)

        // 6. Onboarding priming (new users).
        app.terminate()
        app.launchArguments = [
            UITestIsolation.resetProfilesArgument,
            "-LHMockScenario", "firstTime",
            "-LHOnboardingStep", "calendar",
            "-LHColorScheme", scheme,
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        XCTAssertTrue(app.buttons["onb-primary"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 2.0)
        shoot("onboarding-priming", scheme)
    }
}
