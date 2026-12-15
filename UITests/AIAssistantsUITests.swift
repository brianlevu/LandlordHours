import XCTest

/// AI assistants (agent connector spec §3.3, §6.2): the Settings page, and an assistant's items in
/// the Inbox. No network: `-DCDebugSignedIn` shows the signed-in page from fixtures, and the
/// `agent` Inbox seed sends two items through the real intake path.
final class AIAssistantsUITests: XCTestCase {
    private var app: XCUIApplication!
    private let exact = "agent:0000c001-0000-4000-8000-000000000001"
    private let guessed = "agent:0000c001-0000-4000-8000-000000000002"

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

    private func launchSettings(_ extra: [String] = []) {
        app.launchArguments = [
            UITestIsolation.resetProfilesArgument,
            "-LHMockScenario", "occasional",
            "-LHInitialTab", "4",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
        ] + extra
        app.launch()
    }

    private func launchInbox(_ extra: [String] = []) {
        app.launchArguments = [
            UITestIsolation.resetProfilesArgument,
            "-LHMockScenario", "emptyMainTabs",
            "-LHSeedSuggestions", "agent",
            "-LHInitialTab", "5",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
        ] + extra
        app.launch()
    }

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    // MARK: Settings

    func testSettingsRowOpensTheAssistantsPage() {
        launchSettings()
        let row = any("settings.assistants")
        for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(any("assistants.signIn.apple").waitForExistence(timeout: 5))
    }

    func testSignedOutShowsBothSignIns() {
        launchSettings(["-LHOpenAssistants"])
        XCTAssertTrue(any("assistants.signIn.apple").waitForExistence(timeout: 5))
        XCTAssertTrue(any("assistants.signIn.google").exists)
        XCTAssertTrue(app.staticTexts["Tell an AI assistant like Claude what you did. You confirm it here in your Inbox."].exists)
        XCTAssertFalse(any("assistants.copyLink").exists, "How to connect shows once signed in")
    }

    func testSignedInListsAssistantsAndCopiesTheLink() {
        launchSettings(["-LHOpenAssistants", "-DCDebugSignedIn", "google"])
        XCTAssertTrue(any("assistants.login").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Claude"].exists)
        XCTAssertTrue(app.staticTexts["ChatGPT"].exists)
        XCTAssertTrue(app.staticTexts["https://dormer-connect.altaiventures.co/mcp"].exists)

        let copy = app.buttons["assistants.copyLink"]
        for _ in 0..<4 where !copy.isHittable { app.swipeUp() }
        copy.tap()
        XCTAssertTrue(app.buttons["Link copied"].waitForExistence(timeout: 2))

        for _ in 0..<4 where !any("assistants.connection.0").isHittable { app.swipeDown() }
        any("assistants.connection.0").tap()
        let disconnect = app.buttons["Disconnect"]
        XCTAssertTrue(disconnect.waitForExistence(timeout: 3), "Disconnect asks first")
        XCTAssertTrue(app.staticTexts["Disconnect Claude?"].exists)
    }

    // MARK: Inbox

    func testCompleteItemLogsInOneTap() {
        launchInbox()
        let row = any("inbox.row.\(exact)")
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        let log = app.buttons["confirm.log"]
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        XCTAssertTrue(log.isEnabled)
        XCTAssertEqual(log.label, "Log 2h")
        XCTAssertFalse(any("confirm.guessLine").exists, "nothing was guessed")
        log.tap()
        XCTAssertTrue(app.buttons["inbox.undo"].waitForExistence(timeout: 5))
        XCTAssertFalse(any("inbox.row.\(exact)").exists)
    }

    func testGuessedItemIsOutlinedAndStillOneTap() {
        launchInbox(["-LHInboxOpenSheet", "0002"])
        XCTAssertTrue(any("confirm.guessLine").waitForExistence(timeout: 8), "the guessed details are called out")
        let property = any("confirm.property")
        XCTAssertTrue(property.exists)
        let log = app.buttons["confirm.log"]
        XCTAssertTrue(log.isEnabled, "a best guess still logs in one tap")
        XCTAssertEqual(log.label, "Log 1h 30m")
        log.tap()
        XCTAssertTrue(app.buttons["inbox.undo"].waitForExistence(timeout: 5))
        XCTAssertFalse(any("inbox.row.\(guessed)").exists)
    }
}
