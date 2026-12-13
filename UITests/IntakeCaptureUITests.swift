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

    /// Measures the Me / Spouse hit area against the visible pill (light mode). The selected pill's
    /// height comes from the screenshot's pixels (the action-filled thumb); then taps just outside the
    /// pill but inside the claimed 44pt box (top and bottom) must select, and a tap 2pt beyond the
    /// 44pt box must not. The numbers go to `segmented-hit-area.txt` beside the frames.
    func testSegmentedHitArea() {
        launch(scheme: "light", category: nil)
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 4)
        guard reveal(row(3)) else { return XCTFail("reveal share-spouse") }
        row(3).tap()
        XCTAssertTrue(app.buttons["confirm.log"].waitForExistence(timeout: 8))
        let who = app.descendants(matching: .any)["confirm.who"]
        let me = who.buttons.element(boundBy: 0), spouse = who.buttons.element(boundBy: 1)
        XCTAssertTrue(spouse.waitForExistence(timeout: 4))
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func tap(_ x: CGFloat, _ y: CGFloat) { origin.withOffset(CGVector(dx: x, dy: y)).tap(); Thread.sleep(forTimeInterval: 0.8) }

        // Select Spouse, then find its pill's top and bottom in a column clear of the label.
        spouse.tap(); Thread.sleep(forTimeInterval: 1.0)
        XCTAssertTrue(spouse.isSelected)
        let f = spouse.frame
        guard let pill = Self.darkRun(in: XCUIScreen.main.screenshot().image, x: f.minX + 20,
                                      from: f.minY - 16, to: f.maxY + 16, screenWidth: app.frame.width) else {
            return XCTFail("no pill found")
        }
        let center = (pill.top + pill.bottom) / 2
        let boxTop = center - 22, boxBottom = center + 22

        func selectsSpouse(atY y: CGFloat) -> Bool {
            tap(me.frame.midX, me.frame.midY)                 // reset to Me
            XCTAssertTrue(me.isSelected)
            tap(f.midX, y)
            return spouse.isSelected
        }
        let topInside = selectsSpouse(atY: boxTop + 2)        // above the pill, inside 44
        let bottomInside = selectsSpouse(atY: boxBottom - 2)  // below the pill, inside 44
        let aboveOutside = selectsSpouse(atY: boxTop - 2)     // 2pt beyond the 44pt box
        let belowOutside = selectsSpouse(atY: boxBottom + 2)
        // How far past the 44pt box a tap still lands, for the segment and for a stock control on the
        // same sheet (the stepper's "More" button, a plain 44pt `LHButton.icon` with no added hit
        // area). iOS gives synthesized and real touches a contact radius, so any control answers a
        // little outside its frame; the segment must add nothing beyond that.
        // Measured upward, toward plain labels ("Who did the work", "Hours"), at most 16pt, so a probe
        // never lands on another control.
        var k: CGFloat = 2
        while k <= 16, selectsSpouse(atY: boxTop - k) { k += 2 }
        let segmentReach = k - 2
        let more = app.buttons["More"].firstMatch, less = app.buttons["Less"].firstMatch, log = app.buttons["confirm.log"]
        func moreAnswers(atY y: CGFloat) -> Bool {
            let before = log.label
            tap(more.frame.midX, y)
            let changed = log.label != before
            if changed { tap(less.frame.midX, less.frame.midY) }
            return changed
        }
        var stockReach: CGFloat = -1
        if more.exists {
            k = 2
            while k <= 16, moreAnswers(atY: more.frame.minY - k) { k += 2 }
            stockReach = k - 2
        }
        let line = """
        element frame \(f); visible pill \(pill.top)-\(pill.bottom) = \(pill.bottom - pill.top)pt; 44pt box \(boxTop)-\(boxBottom)
        tap box top+2 (\(boxTop + 2)): \(topInside); box bottom-2 (\(boxBottom - 2)): \(bottomInside)
        tap 2pt above box (\(boxTop - 2)): \(aboveOutside); 2pt below box (\(boxBottom + 2)): \(belowOutside)
        reach past the box: segment \(segmentReach)pt; stock 44pt icon button (More) past its frame \(stockReach)pt

        """
        try? line.write(to: out.appendingPathComponent("segmented-hit-area.txt"), atomically: true, encoding: .utf8)
        XCTAssertLessThan(pill.bottom - pill.top, 40, "the visible pill is shorter than the hit area: \(line)")
        XCTAssertLessThan(boxTop + 2, pill.top, "the top probe is outside the pill: \(line)")
        XCTAssertGreaterThan(boxBottom - 2, pill.bottom, "the bottom probe is outside the pill: \(line)")
        XCTAssertTrue(topInside, line)
        XCTAssertTrue(bottomInside, line)
        XCTAssertGreaterThanOrEqual(stockReach, 0, "the stock control was measured: \(line)")
        XCTAssertLessThanOrEqual(segmentReach, stockReach, "the segment adds no hit area past 44pt beyond the system's own: \(line)")
    }

    /// The longest run of dark pixels (the action-filled thumb in light mode) down one column, in points.
    private static func darkRun(in image: UIImage, x: CGFloat, from y0: CGFloat, to y1: CGFloat,
                                screenWidth: CGFloat) -> (top: CGFloat, bottom: CGFloat)? {
        guard let cg = image.cgImage, let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return nil }
        let scale = CGFloat(cg.width) / screenWidth
        let bpp = cg.bitsPerPixel / 8, row = cg.bytesPerRow
        let px = Int(x * scale)
        var best: (Int, Int)? = nil, start: Int? = nil
        let first = max(0, Int(y0 * scale)), last = min(cg.height - 1, Int(y1 * scale))
        for py in first...last {
            let o = py * row + px * bpp
            // Channel order varies (BGRA / ARGB); the opaque alpha (255) is taken out of the sum.
            let sum = (0..<bpp).reduce(0) { $0 + Int(bytes[o + $1]) } - (bpp == 4 ? 255 : 0)
            if sum < 360 {
                if start == nil { start = py }
            } else if let s = start {
                if best == nil || py - s > best!.1 - best!.0 { best = (s, py) }
                start = nil
            }
        }
        if let s = start, best == nil || last - s > best!.1 - best!.0 { best = (s, last) }
        guard let b = best, b.1 - b.0 > Int(10 * scale) else { return nil }
        return (CGFloat(b.0) / scale, CGFloat(b.1) / scale)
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
                if size == "ax3" {
                    // The bottom of the scroll: the reason line, Me / Spouse and the secondary under
                    // the content, with only the primary pinned.
                    for _ in 0..<4 { app.descendants(matching: .any)["confirm.sheet"].firstMatch.swipeUp(velocity: .fast) }
                    write("confirm-\(name)-\(size)-\(scheme)-bottom", settle: 3)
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
