import XCTest

/// Drives the recorded connector run on a staging simulator. Skipped unless `TEST_RUNNER_LH_E2E` is
/// set. `testStageGoogleSignIn` opens Google's sign-in page and stops there: a person types their own
/// credentials. `testConfirmPushedCard` runs after a push arrives: it opens the notification, checks
/// the filled review card and confirms it. Neither test types or reads credentials.
final class ConnectorE2EUITests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["LH_E2E"] != nil else { throw XCTSkip("LH_E2E not set") }
        continueAfterFailure = false
    }

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// The app is launched beforehand with `simctl launch` (staging, Settings → AI assistants) so it
    /// keeps running after the test ends; the test only attaches to it.
    func testStageGoogleSignIn() {
        app.activate()
        let google = any("assistants.signIn.google")
        XCTAssertTrue(google.waitForExistence(timeout: 15))
        google.tap()
        // The system asks to use accounts.google.com to sign in; Continue opens Google's page.
        let cont = springboard.buttons["Continue"]
        XCTAssertTrue(cont.waitForExistence(timeout: 10), "system sign-in prompt")
        cont.tap()
        let page = app.webViews.firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 20) || springboard.webViews.firstMatch.waitForExistence(timeout: 5),
                      "Google's sign-in page")
        Thread.sleep(forTimeInterval: 4)
    }

    /// Allows notifications on the system prompt that follows sign-in, then goes to the Home Screen
    /// so the push shows as a banner.
    func testAllowNotificationsThenHome() {
        app.activate()
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        Thread.sleep(forTimeInterval: 1)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1)
    }

    func testConfirmPushedCard() {
        // Tap the notification, as a banner or on the cover sheet, by its text.
        let match = NSPredicate(format: "label CONTAINS[c] 'waiting to confirm'")
        var banner = springboard.descendants(matching: .any).matching(match).firstMatch
        if !banner.waitForExistence(timeout: 45) {
            let start = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.001))
            start.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)))
            banner = springboard.descendants(matching: .any).matching(match).firstMatch
            XCTAssertTrue(banner.waitForExistence(timeout: 8), "the Dormer notification")
        }
        banner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        if !app.wait(for: .runningForeground, timeout: 5) {
            // On the cover sheet a tap can leave the notification waiting for the unlock swipe.
            let bottom = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.995))
            bottom.press(forDuration: 0.05, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "Dormer opens from the notification")
        let log = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Log 2'")).firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: 20), "the filled review card")
        Thread.sleep(forTimeInterval: 3)
        log.tap()
        Thread.sleep(forTimeInterval: 4)
    }

    /// Device run for the cold-start finding: goes Home, waits for the real push, taps it and checks
    /// the filled review card opens. It never confirms: the card stays open with nothing logged.
    /// Only Dormer's own window is captured (`app.screenshot()`), never the Home Screen.
    func testOpenPushedCardWithoutConfirming() {
        XCUIDevice.shared.press(.home)
        let match = NSPredicate(format: "label CONTAINS[c] 'waiting to confirm'")
        var banner = springboard.descendants(matching: .any).matching(match).firstMatch
        if !banner.waitForExistence(timeout: 120) {
            let start = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.001))
            start.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)))
            banner = springboard.descendants(matching: .any).matching(match).firstMatch
            XCTAssertTrue(banner.waitForExistence(timeout: 8), "the Dormer notification")
        }
        banner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "Dormer opens from the notification")
        let log = app.buttons.matching(NSPredicate(format: "label MATCHES 'Log [0-9].*'")).firstMatch
        let opened = log.waitForExistence(timeout: 30)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = opened ? "review-card" : "no-review-card"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(opened, "the filled review card")
    }

    /// Shows Today after the confirm, for the recording.
    func testShowToday() {
        app.activate()
        let today = app.buttons["Today"].firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 10))
        today.tap()
        Thread.sleep(forTimeInterval: 6)
    }
}
