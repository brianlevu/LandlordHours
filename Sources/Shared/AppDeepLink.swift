import Foundation

/// The app's deep links. Every link the app makes uses `dormer://`; the 1.x/2.x scheme
/// `landlordhours://` keeps working for links already out in the world (placed widgets, saved
/// Shortcuts). Both go through one path: the scheme is normalised here, then the app's router maps
/// the destination (`LandlordHoursIntentDestination` raw values) to a tab.
///
/// Forms: `dormer://open?destination=inbox` (what the app makes) and `dormer://inbox` (host form).
/// Bundle ids, the iCloud container, the App Group and BGTask ids stay `com.openclaw.landlordhours*`.
enum AppDeepLink {
    /// The scheme every new link uses.
    static let scheme = "dormer"
    /// Schemes the app still opens.
    static let legacySchemes: Set<String> = ["landlordhours"]

    /// `dormer://open?destination=<destination>`.
    static func url(destination: String) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "destination", value: destination)]
        return components.url!
    }

    /// Whether the app handles this URL (either scheme, any case).
    static func isAppLink(_ url: URL) -> Bool {
        guard let s = url.scheme?.lowercased() else { return false }
        return s == scheme || legacySchemes.contains(s)
    }

    /// The destination a link names, or nil when the link names none (the router then opens Today).
    /// Call only after `isAppLink`.
    static func destination(of url: URL) -> String? {
        if url.host?.lowercased() == "open" {
            return URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?
                .first(where: { $0.name == "destination" })?
                .value
        }
        return url.host
    }
}
