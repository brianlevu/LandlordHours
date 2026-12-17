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
        XCTAssertTrue(app.staticTexts["Log hours from a chat"].exists)
        XCTAssertFalse(any("assistants.copyLink").exists, "the link shows only in a connect sheet")
    }

    func testSignedInListsAssistantsAndCopiesTheLink() {
        launchSettings(["-LHOpenAssistants", "-DCDebugSignedIn", "google"])
        XCTAssertTrue(any("assistants.login").waitForExistence(timeout: 5))
        for id in ["claude", "chatgpt", "grok", "muse"] {
            XCTAssertTrue(any("assistants.row.\(id)").exists, "a row for \(id)")
        }
        let link = "https://dormer-connect.altaiventures.co/mcp"
        XCTAssertFalse(any("assistants.link").exists, "the link never shows on the main page")
        XCTAssertFalse(app.staticTexts[link].exists)

        // VoiceOver says the same word as the visible capsule.
        XCTAssertEqual(any("assistants.row.grok").value as? String, "Connect")

        // A not-connected row opens its sheet: three steps, the link, Copy link.
        any("assistants.row.grok").tap()
        XCTAssertTrue(any("assistants.sheet").waitForExistence(timeout: 3))
        XCTAssertTrue(any("assistants.sheet.step.2").exists)
        XCTAssertEqual(any("assistants.link").label, link)
        app.buttons["assistants.copyLink"].tap()
        XCTAssertTrue(app.buttons["Link copied"].waitForExistence(timeout: 2))
        app.buttons["sheet.close"].tap()

        // A connected row opens its detail; Disconnect asks first.
        let claude = any("assistants.row.claude")
        XCTAssertTrue(claude.waitForExistence(timeout: 3))
        claude.tap()
        let disconnect = any("assistants.detail.disconnect")
        XCTAssertTrue(disconnect.waitForExistence(timeout: 3))
        XCTAssertTrue(any("assistants.detail.lastUsed").exists)
        disconnect.tap()
        XCTAssertTrue(app.buttons["Disconnect"].waitForExistence(timeout: 3), "Disconnect asks first")
        XCTAssertTrue(app.staticTexts["Disconnect Claude?"].exists)
    }

    /// Muse (2026-12-16): its own row, and a sheet whose steps end in pasting a key from the web
    /// account page, with Open account page in place of the link and Copy link.
    func testMuseRowOpensItsAccountKeySheet() {
        launchSettings(["-LHOpenAssistants", "-DCDebugSignedIn", "google", "-DCDebugConnections", "1"])
        let muse = any("assistants.row.muse")
        XCTAssertTrue(muse.waitForExistence(timeout: 5))
        XCTAssertEqual(muse.label, "Muse")
        XCTAssertEqual(muse.value as? String, "Connect", "the key is not in the connections list, so Muse shows Connect")
        if !muse.isHittable { app.swipeUp() }
        muse.tap()
        XCTAssertTrue(any("assistants.sheet").waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Connect Muse"].exists)
        XCTAssertTrue(any("assistants.sheet.step.2").exists)
        XCTAssertTrue(app.staticTexts["Paste the key into Muse."].exists)
        XCTAssertTrue(app.buttons["assistants.openAccount"].exists)
        XCTAssertFalse(any("assistants.link").exists, "Muse has no link to paste")
        XCTAssertFalse(app.buttons["assistants.copyLink"].exists)
    }

    func testTwoConnectionsOfOneAssistantEachGetARow() {
        launchSettings(["-LHOpenAssistants", "-DCDebugSignedIn", "google", "-DCDebugConnections", "3"])
        XCTAssertTrue(any("assistants.row.claude").waitForExistence(timeout: 5))
        let second = any("assistants.row.claude.2")
        XCTAssertTrue(second.exists, "the second Claude connection has its own row")
        XCTAssertEqual(second.label, "Claude · 2")
        second.tap()
        let disconnect = any("assistants.detail.disconnect")
        XCTAssertTrue(disconnect.waitForExistence(timeout: 3), "the second connection opens its own detail")
        disconnect.tap()
        XCTAssertTrue(app.staticTexts["Disconnect Claude · 2?"].waitForExistence(timeout: 3))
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
