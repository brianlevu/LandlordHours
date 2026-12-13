import XCTest

/// Drives Dormer's share extension from the system share sheet and captures its sheet, its failure
/// state, and the real drain: after Done the app goes to the background and comes back (no
/// relaunch, so the seed survives), the outbox drains on becoming active, and the shared item is in
/// the Inbox. Writes PNGs and a UI-tree dump per step to `TEST_RUNNER_LH_CAPTURE_DIR`.
/// `LH_SCHEME` light/dark, `LH_SIZE` names the frames (the content size is set system-wide with
/// `simctl ui content_size` before the run), `LH_FAIL=1` shows the failure state instead.
final class ShareExtensionCaptureUITests: XCTestCase {
    private var out: URL!
    private var step = 0

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
        out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LH_CAPTURE_DIR"] ?? NSTemporaryDirectory())
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    }

    private func shot(_ name: String, app: XCUIApplication? = nil, settle: TimeInterval = 1.5) {
        Thread.sleep(forTimeInterval: settle)
        step += 1
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent("\(name).png"))
        if let app {
            try? app.debugDescription.write(to: out.appendingPathComponent(String(format: "%02d-%@.txt", step, name)),
                                            atomically: true, encoding: .utf8)
        }
    }

    func testShareFromNotes() {
        let env = ProcessInfo.processInfo.environment
        let scheme = env["LH_SCHEME"] ?? "light"
        let size = env["LH_SIZE"] ?? "default"
        let fail = env["LH_FAIL"] == "1"
        let dormer = XCUIApplication()
        // Host: Dormer itself presents the system share sheet (`-LHDebugShareSheet`, DEBUG only);
        // the slim simulator has no Notes or Safari to share from.
        dormer.launchArguments = InboxUITests.arguments(seed: "intake", scheme: scheme) + ["-LHDebugShareSheet"]
            + (fail ? ["-LHDebugShareFail"] : [])
        dormer.launch()
        Thread.sleep(forTimeInterval: 7)
        if !fail { shot("hostsheet-\(size)-\(scheme)", app: dormer) }
        let cell = dormer.cells.matching(identifier: "shareCell").matching(NSPredicate(format: "label == 'Dormer'")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 8), "Dormer in the share sheet")
        cell.tap()
        let message = dormer.descendants(matching: .any)["share.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 10), "share.message not found")
        shot("share-ext-\(fail ? "failed" : "sent")-\(size)-\(scheme)", app: dormer)
        let done = dormer.descendants(matching: .any)["share.done"]
        if done.waitForExistence(timeout: 3) { done.tap() }
        guard !fail else { return }

        // The real drain: leave the app and come back. Becoming active drains the outbox.
        Thread.sleep(forTimeInterval: 1.5)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        dormer.activate()
        XCTAssertTrue(dormer.tabBars.firstMatch.waitForExistence(timeout: 10))
        let row = dormer.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'inbox.row.share:' AND label CONTAINS 'roofer'")).firstMatch
        // The list is lazy: at AX sizes the row exists only once it is scrolled near the screen.
        let drained = row.waitForExistence(timeout: 6)
        shot("inbox-after-share-\(size)-\(scheme)", app: dormer, settle: 2.5)
        var n = 0
        let tabTop = dormer.tabBars.firstMatch.frame.minY
        while (!row.exists || !row.isHittable || row.frame.maxY > tabTop - 8) && n < 12 { dormer.swipeUp(velocity: .slow); n += 1 }
        XCTAssertTrue(drained || row.exists, "the shared item is in the Inbox after the drain")
        shot("inbox-after-share-row-\(size)-\(scheme)", app: dormer, settle: 2.5)
    }
}
