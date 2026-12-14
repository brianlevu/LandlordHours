import XCTest
@testable import LandlordHours

/// `dormer://` (new) and `landlordhours://` (legacy) resolve through one path to the same place,
/// and every link the app makes uses `dormer://`.
final class DeepLinkTests: XCTestCase {
    func testEveryRouteResolvesTheSameUnderBothSchemes() {
        for destination in LandlordHoursIntentDestination.allCases {
            let raw = destination.rawValue
            let forms = [
                "dormer://open?destination=\(raw)", "landlordhours://open?destination=\(raw)",
                "dormer://\(raw)", "landlordhours://\(raw)",
                "Dormer://open?destination=\(raw)", "LANDLORDHOURS://\(raw)",
            ]
            for form in forms {
                XCTAssertEqual(DeepLinkRoute(URL(string: form)!), .destination(destination), form)
            }
        }
    }

    func testUnknownOrMissingDestinationOpensTodayUnderBothSchemes() {
        for scheme in ["dormer", "landlordhours"] {
            XCTAssertEqual(DeepLinkRoute(URL(string: "\(scheme)://open")!), .today)
            XCTAssertEqual(DeepLinkRoute(URL(string: "\(scheme)://open?destination=nowhere")!), .today)
            XCTAssertEqual(DeepLinkRoute(URL(string: "\(scheme)://nowhere")!), .today)
        }
    }

    func testOtherSchemesAreNotAppLinks() {
        XCTAssertNil(DeepLinkRoute(URL(string: "https://altaiventures.co/products/dormer/")!))
        XCTAssertNil(DeepLinkRoute(URL(string: "dormers://open?destination=inbox")!))
    }

    func testGeneratedLinksUseDormerScheme() {
        let made = [WidgetLinks.today, WidgetLinks.inbox, WidgetLinks.logTime, WidgetLinks.addProperty]
            + LandlordHoursIntentDestination.allCases.map { AppDeepLink.url(destination: $0.rawValue) }
        for url in made {
            XCTAssertEqual(url.scheme, "dormer", url.absoluteString)
            XCTAssertNotNil(DeepLinkRoute(url), url.absoluteString)
        }
        XCTAssertEqual(WidgetLinks.inbox.absoluteString, "dormer://open?destination=inbox")
        XCTAssertEqual(DeepLinkRoute(WidgetLinks.logTime), .destination(.track))
        XCTAssertEqual(DeepLinkRoute(WidgetLinks.addProperty), .destination(.properties))
        XCTAssertEqual(DeepLinkRoute(WidgetLinks.today), .destination(.home))
    }

    func testAppRegistersBothSchemes() throws {
        // Unit tests run inside the app, so the main bundle is the app's.
        let types = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]])
        let schemes = Set(types.flatMap { ($0["CFBundleURLSchemes"] as? [String]) ?? [] })
        XCTAssertTrue(schemes.isSuperset(of: ["dormer", "landlordhours"]), "\(schemes)")
    }
}
