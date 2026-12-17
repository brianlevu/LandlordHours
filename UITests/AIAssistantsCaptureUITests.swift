import XCTest

/// Visual-gate frames for the AI assistants screens (signed out, signed in) and the assistant's
/// review card with guessed details. Skipped unless `TEST_RUNNER_LH_CAPTURE_DIR` is set. Size and
/// appearance come from the simulator (`simctl ui <udid> content_size|appearance`); the run labels
/// frames with `TEST_RUNNER_LH_CAPTURE_MODE=light|dark` and `TEST_RUNNER_LH_CAPTURE_SIZE=default|ax3|ax5`.
/// Each screen is saved top to bottom, one frame per scroll, until the page stops moving.
final class AIAssistantsCaptureUITests: XCTestCase {
    private var app: XCUIApplication!
    private let env = ProcessInfo.processInfo.environment
    private var mode: String { env["LH_CAPTURE_MODE"] ?? "light" }
    private var size: String { env["LH_CAPTURE_SIZE"] ?? "default" }

    override func setUpWithError() throws {
        guard let dir = env["LH_CAPTURE_DIR"], !dir.isEmpty else { throw XCTSkip("LH_CAPTURE_DIR not set") }
        continueAfterFailure = true
        app = XCUIApplication()
    }

    private func launch(_ extra: [String]) {
        app.terminate()
        app.launchArguments = [UITestIsolation.resetProfilesArgument, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
        app.launch()
        Thread.sleep(forTimeInterval: 3)
    }

    func testCaptureSignedOut() {
        launch(["-LHMockScenario", "occasional", "-LHInitialTab", "4", "-LHOpenAssistants"])
        XCTAssertTrue(app.descendants(matching: .any)["assistants.signIn.apple"].waitForExistence(timeout: 8))
        captureScrolling("assistants-out")
    }

    func testCaptureSignedIn() {
        launch(["-LHMockScenario", "occasional", "-LHInitialTab", "4", "-LHOpenAssistants", "-DCDebugSignedIn", "google"])
        XCTAssertTrue(app.descendants(matching: .any)["assistants.login"].waitForExistence(timeout: 8))
        captureScrolling("assistants-in")
    }

    /// Signed in with no assistant connected yet.
    func testCaptureSignedInNone() {
        launch(["-LHMockScenario", "occasional", "-LHInitialTab", "4", "-LHOpenAssistants", "-DCDebugSignedIn", "google",
                "-DCDebugConnections", "0"])
        XCTAssertTrue(app.descendants(matching: .any)["assistants.login"].waitForExistence(timeout: 8))
        captureScrolling("assistants-in0")
    }

    /// Signed in with one assistant connected (Claude, used 2h ago).
    func testCaptureSignedInOne() {
        launch(["-LHMockScenario", "occasional", "-LHInitialTab", "4", "-LHOpenAssistants", "-DCDebugSignedIn", "apple",
                "-DCDebugConnections", "1"])
        XCTAssertTrue(app.descendants(matching: .any)["assistants.login"].waitForExistence(timeout: 8))
        captureScrolling("assistants-in1")
    }

    /// Two connections of one assistant: "Claude" and "Claude · 2", each its own row.
    func testCaptureSignedInTwoOfOne() {
        launch(["-LHMockScenario", "occasional", "-LHInitialTab", "4", "-LHOpenAssistants", "-DCDebugSignedIn", "apple",
                "-DCDebugConnections", "3"])
        XCTAssertTrue(app.descendants(matching: .any)["assistants.login"].waitForExistence(timeout: 8))
        captureScrolling("assistants-in3")
    }

    /// A not-connected row's sheet: ChatGPT's three steps and Copy link.
    func testCaptureConnectSheet() { captureSheet("chatgpt", connections: "1", name: "assistants-sheet") }

    /// Each assistant's sheet with nothing connected, so every header tile (logo or monogram) is seen.
    func testCaptureConnectSheetClaude() { captureSheet("claude", connections: "0", name: "assistants-sheet-claude") }
    func testCaptureConnectSheetChatGPT() { captureSheet("chatgpt", connections: "0", name: "assistants-sheet-chatgpt") }
    func testCaptureConnectSheetGrok() { captureSheet("grok", connections: "0", name: "assistants-sheet-grok") }

    private func captureSheet(_ id: String, connections: String, name: String) {
        launch(["-LHMockScenario", "occasional", "-LHInitialTab", "4", "-LHOpenAssistants", "-DCDebugSignedIn", "google",
                "-DCDebugConnections", connections])
        let row = app.descendants(matching: .any)["assistants.row.\(id)"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        if !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.buttons["assistants.copyLink"].waitForExistence(timeout: 5))
        captureScrolling(name, maxFrames: 4)
    }

    /// A connected row's detail: last used and Disconnect.
    func testCaptureConnectedDetail() {
        launch(["-LHMockScenario", "occasional", "-LHInitialTab", "4", "-LHOpenAssistants", "-DCDebugSignedIn", "google",
                "-DCDebugConnections", "1"])
        let row = app.descendants(matching: .any)["assistants.row.claude"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["assistants.detail.disconnect"].waitForExistence(timeout: 5))
        captureScrolling("assistants-detail", maxFrames: 4)
    }

    /// Grok connected (`-DCDebugConnections grok`): its detail page, so the inset Grok tile is seen large.
    func testCaptureGrokDetail() {
        launch(["-LHMockScenario", "occasional", "-LHInitialTab", "4", "-LHOpenAssistants", "-DCDebugSignedIn", "google",
                "-DCDebugConnections", "grok"])
        let row = app.descendants(matching: .any)["assistants.row.grok"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        if !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["assistants.detail.disconnect"].waitForExistence(timeout: 5))
        captureScrolling("assistants-detail-grok", maxFrames: 4)
    }

    func testCaptureGuessedCard() {
        launch(["-LHMockScenario", "emptyMainTabs", "-LHSeedSuggestions", "agent", "-LHInitialTab", "5",
                "-LHInboxOpenSheet", "0002"])
        XCTAssertTrue(app.buttons["confirm.log"].waitForExistence(timeout: 10))
        captureScrolling("agent-card")
    }

    func testCaptureInboxRow() {
        launch(["-LHMockScenario", "emptyMainTabs", "-LHSeedSuggestions", "agent", "-LHInitialTab", "5"])
        XCTAssertTrue(app.descendants(matching: .any)["inbox.row.agent:0000c001-0000-4000-8000-000000000001"].waitForExistence(timeout: 10))
        capture("agent-inbox", 0)
    }

    /// Row budget: long sentences from Siri, Share and an assistant, each with a tag.
    func testCaptureLongSentRows() {
        launch(["-LHMockScenario", "emptyMainTabs", "-LHSeedSuggestions", "sent-long", "-LHInitialTab", "5"])
        XCTAssertTrue(app.descendants(matching: .any)["inbox.row.share:0000d001-0000-4000-8000-000000000002"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        captureScrolling("sent-long", maxFrames: 4)
    }

    /// The shared row on Today: calendar items next to sent ones (Siri, Share), for the AX layout.
    func testCaptureTodayRows() {
        launch(["-LHMockScenario", "emptyMainTabs", "-LHSeedSuggestions", "intake", "-LHInitialTab", "0"])
        XCTAssertTrue(app.descendants(matching: .any)["today.confirm.card"].waitForExistence(timeout: 12))
        Thread.sleep(forTimeInterval: 1)
        captureScrolling("today-rows", maxFrames: 5)
    }

    private func captureScrolling(_ screen: String, maxFrames: Int = 8) {
        var last = Data()
        for index in 0..<maxFrames {
            let shot = capture(screen, index)
            // The status bar is pinned, so a page that stopped moving repeats exactly: drop that frame.
            if shot == last {
                let name = "\(screen)-\(mode)-\(size)-\(index).png"
                if let dir = env["LH_CAPTURE_DIR"] { try? FileManager.default.removeItem(atPath: dir + "/" + name) }
                break
            }
            last = shot
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30)))
        }
    }

    @discardableResult
    private func capture(_ screen: String, _ index: Int) -> Data {
        Thread.sleep(forTimeInterval: 1.2)
        let name = "\(screen)-\(mode)-\(size)-\(index)"
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let png = shot.pngRepresentation
        if let dir = env["LH_CAPTURE_DIR"], !dir.isEmpty {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
        return png
    }
}
