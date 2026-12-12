import XCTest

/// Frames for the intake lane's visual gate: Inbox rows with the source tag, the confirm sheet
/// ("From Siri · …" line, Me / Spouse unpicked for a spouse-off item). One theme per boot: pin the
/// simulator appearance first, then run `testCaptureLight` or `testCaptureDark` with
/// `TEST_RUNNER_LH_CAPTURE_DIR` set. PNGs go to that directory.
final class IntakeCaptureUITests: XCTestCase {
    private var app: XCUIApplication!
    private var out: URL!

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
        app = XCUIApplication()
        let dir = ProcessInfo.processInfo.environment["LH_CAPTURE_DIR"] ?? ""
        out = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    }

    func testCaptureLight() { capture(scheme: "light") }
    func testCaptureDark() { capture(scheme: "dark") }

    /// `settle`: after a swipe, long enough for the scroll to stop (r1's AX3 "-scrolled" frames were
    /// taken mid-deceleration).
    private func write(_ name: String, settle: TimeInterval = 1.2) {
        Thread.sleep(forTimeInterval: settle)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent("\(name).png"))
        // The UI tree beside each frame, so a gate can check element frames without guessing.
        try? app.debugDescription.write(to: out.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
    }

    private func launch(scheme: String, category: String?) {
        app.terminate()
        var args = InboxUITests.arguments(seed: "intake", scheme: scheme)
        if let category { args += ["-UIPreferredContentSizeCategoryName", category] }
        app.launchArguments = args
        app.launch()
    }

    private func row(_ n: Int) -> XCUIElement {
        let key = n < 3 ? "intent:0000a001-0000-4000-8000-00000000000\(n)" : "share:0000a001-0000-4000-8000-000000000003"
        return app.descendants(matching: .any)["inbox.row.\(key)"]
    }

    /// Scrolls to the top, then down until the row exists, is hittable and clears the tab bar.
    private func reveal(_ element: XCUIElement) -> Bool {
        for _ in 0..<6 { app.swipeDown(velocity: .fast) }
        Thread.sleep(forTimeInterval: 1.0)
        let tabTop = app.tabBars.firstMatch.frame.minY
        var n = 0
        while (!element.exists || !element.isHittable || element.frame.maxY > tabTop - 8) && n < 14 {
            app.swipeUp(velocity: .slow); n += 1
        }
        return element.exists && element.isHittable
    }

    private func closeSheet() {
        app.swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 1.0)
    }

    private func capture(scheme: String) {
        let sizes: [(String, String?)] = [("default", nil), ("xxl", "UICTContentSizeCategoryXXL"),
                                          ("ax3", "UICTContentSizeCategoryAccessibilityXL")]
        // `TEST_RUNNER_LH_ONLY=ax3:share-spouse` captures one state (a quick probe).
        let only = ProcessInfo.processInfo.environment["LH_ONLY"].map { $0.split(separator: ":").map(String.init) }
        for (size, category) in sizes where only == nil || only?[0] == size {
            launch(scheme: scheme, category: category)
            XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30))
            Thread.sleep(forTimeInterval: 6)
            write("inbox-\(size)-\(scheme)")
            app.swipeUp(velocity: .slow)
            write("inbox-\(size)-\(scheme)-scrolled", settle: 3)
            for (n, name) in [(1, "siri-hours"), (2, "siri-nohours"), (3, "share-spouse")]
                where only == nil || only?.last == name {
                guard reveal(row(n)) else { XCTFail("reveal \(name) \(size) \(scheme)"); continue }
                row(n).tap()
                XCTAssertTrue(app.buttons["confirm.log"].waitForExistence(timeout: 8), "sheet \(name) \(size) \(scheme)")
                write("confirm-\(name)-\(size)-\(scheme)")
                if size != "default" {
                    app.descendants(matching: .any)["confirm.sheet"].firstMatch.swipeUp(velocity: .slow)
                    write("confirm-\(name)-\(size)-\(scheme)-scrolled", settle: 3)
                }
                if name == "share-spouse" && size == "default" {
                    // Pick Me, to show the picked state after the unpicked frame above.
                    let me = app.descendants(matching: .any)["confirm.who"].buttons.firstMatch
                    if me.exists { me.tap(); write("confirm-share-spouse-picked-me-\(size)-\(scheme)") }
                }
                closeSheet()
            }
        }
    }
}
