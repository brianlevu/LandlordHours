import XCTest

/// Drives Apple Notes to share plain text to Dormer's share extension, and captures the sheet and
/// its success state. Writes PNGs and a UI-tree dump per step to `TEST_RUNNER_LH_CAPTURE_DIR`.
final class ShareExtensionCaptureUITests: XCTestCase {
    private var out: URL!
    private var step = 0

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
        out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LH_CAPTURE_DIR"] ?? "/tmp/lh-share")
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    }

    private func shot(_ name: String, app: XCUIApplication? = nil) {
        Thread.sleep(forTimeInterval: 1.0)
        step += 1
        let tag = String(format: "%02d-%@", step, name)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent("\(tag).png"))
        if let app { try? app.debugDescription.write(to: out.appendingPathComponent("\(tag).txt"), atomically: true, encoding: .utf8) }
    }

    func testShareFromNotes() {
        let scheme = ProcessInfo.processInfo.environment["LH_SCHEME"] ?? "light"
        // Install state: launch Dormer once so the extension is registered.
        let dormer = XCUIApplication()
        dormer.launchArguments = InboxUITests.arguments(seed: "intake", scheme: scheme)
        dormer.launch()
        Thread.sleep(forTimeInterval: 4)

        // Host: Dormer itself presents the system share sheet (`-LHDebugShareSheet`, DEBUG only);
        // the slim simulator has no Notes or Safari to share from.
        dormer.terminate()
        dormer.launchArguments = InboxUITests.arguments(seed: "intake", scheme: scheme) + ["-LHDebugShareSheet"]
        dormer.launch()
        Thread.sleep(forTimeInterval: 7)
        shot("sharesheet-open", app: dormer)
        let size = ProcessInfo.processInfo.environment["LH_SIZE"] ?? "default"
        shot("sharesheet-\(size)-\(scheme)")
        let cell = dormer.cells.matching(identifier: "shareCell").matching(NSPredicate(format: "label == 'Dormer'")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 5), "Dormer in the share sheet")
        cell.tap()
        // The extension's own view: success state ("Sent to your Inbox") with the shared words.
        let message = dormer.descendants(matching: .any)["share.message"]
        if !message.waitForExistence(timeout: 10) { XCTFail("share.message not found") }
        shot("share-extension-sent-\(size)-\(scheme)", app: dormer)
        let done = dormer.descendants(matching: .any)["share.done"]
        if done.waitForExistence(timeout: 3) { done.tap() }
        // Back in Dormer: the outbox drains on becoming active; the shared text is now an Inbox item.
        Thread.sleep(forTimeInterval: 6)
        shot("inbox-after-share-\(size)-\(scheme)", app: dormer)
    }
}
