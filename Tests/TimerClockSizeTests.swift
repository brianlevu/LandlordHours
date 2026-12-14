import XCTest
@testable import LandlordHours

/// The timer clock never truncates (round 3: width / 4.4 showed "…" at 10h and over).
final class TimerClockSizeTests: XCTestCase {
    private func width(_ text: String, size: CGFloat) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: LHFont.timerClockUIFont(size: size)]).width
    }

    func testTheWidestClockFitsEveryColumn() {
        // From a narrow iPad window to a Pro Max column, both clock columns (idle and running).
        for column in stride(from: CGFloat(240), through: 440, by: 1) {
            let size = LHFont.timerClockSize(columnWidth: column)
            for text in ["23:59:59", "24:00:00", "10:00:00", "00:00:00", "1:14:07", "0:00"] {
                XCTAssertLessThanOrEqual(width(text, size: size), column, "\(text) at \(size)pt in a \(column)pt column")
            }
        }
    }

    func testTheClockIsLargeOnEveryIPhone() {
        // iPhone SE (375 − 40 gutter − 32 block padding) up to the Pro Max.
        for column in [CGFloat(303), 330, 358] {
            XCTAssertGreaterThanOrEqual(LHFont.timerClockSize(columnWidth: column), 64, "\(column)")
        }
        XCTAssertEqual(LHFont.timerClockSize(columnWidth: 2000), LHFont.timerClockMaxSize)
    }

    func testTheMeasuredRatioMatchesTheFont() {
        XCTAssertEqual(LHFont.timerClockWidthPerPoint, 4.42, accuracy: 0.1)
    }

    func testASeededLongTimerShowsAllItsDigits() {
        // The 24h cap, as the running sheet formats it.
        let text = LogTimeFormat.clock(TimerReviewMath.cap - 1)
        XCTAssertEqual(text.count, 8, text)
        let column: CGFloat = 330
        XCTAssertLessThanOrEqual(width(text, size: LHFont.timerClockSize(columnWidth: column)), column)
    }
}
