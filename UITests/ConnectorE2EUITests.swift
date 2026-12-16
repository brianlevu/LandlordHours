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

    func testConfirmPushedCard() {
        // Tap the banner if it is showing, else open it from Notification Center.
        var banner = springboard.otherElements["NotificationShortLookView"].firstMatch
        if !banner.waitForExistence(timeout: 8) {
            let start = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.001))
            start.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)))
            banner = springboard.otherElements["NotificationShortLookView"].firstMatch
            XCTAssertTrue(banner.waitForExistence(timeout: 8), "the Dormer notification")
        }
        banner.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        let log = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Log 2'")).firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: 20), "the filled review card")
        Thread.sleep(forTimeInterval: 3)
        log.tap()
        Thread.sleep(forTimeInterval: 4)
    }
}
