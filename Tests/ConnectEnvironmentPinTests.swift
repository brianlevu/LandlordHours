import XCTest
@testable import LandlordHours

/// A build pin keeps a test build on staging after iOS cold-launches it from a notification.
final class ConnectEnvironmentPinTests: XCTestCase {
    func testStagingPinNamesStaging() {
        XCTAssertEqual(ConnectEnvironment.pinned("staging"), .staging)
    }

    func testEmptyPinIsNoPin() {
        // Every Release build and an unpinned Debug build expand the key to "".
        XCTAssertNil(ConnectEnvironment.pinned(""))
        XCTAssertNil(ConnectEnvironment.pinned(nil))
    }

    func testUnknownPinIsIgnored() {
        XCTAssertNil(ConnectEnvironment.pinned("prod"))
    }

    func testUnpinnedTestHostStaysOnProduction() {
        // The unit-test host is built without DC_ENVIRONMENT_PIN.
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: ConnectEnvironment.pinKey) as? String, "")
    }
}
