import XCTest
@testable import AquaticPark

/// The privacy policy, support, credits and privacy manifest (ios/BEHAVIOR.md).
final class AboutTests: XCTestCase {
    func testThePrivacyPolicyAndSupportAreOnTheWebsite() {
        let site = Bundle.main.object(forInfoDictionaryKey: "APIBaseURL") as! String
        XCTAssertEqual(About.privacyURL.absoluteString, site + "/privacy")
        XCTAssertEqual(About.supportURL.absoluteString, site + "/support")
    }

    func testTheCreditsLinkToOpenMeteoAndItsLicense() {
        let links = About.credits.runs.compactMap(\.link?.host)
        XCTAssertEqual(links, ["open-meteo.com", "creativecommons.org"])
    }

    func testTheWebcamsRefererIsTheAppsOwnID() {
        XCTAssertEqual(YouTubeEmbed.referer, "https://com.bensheldon.aquaticpark")
    }

    /// App Store Connect refuses builds that use these APIs without saying why. The watch app compiles
    /// the same file.
    func testThePrivacyManifestIsInTheAppAndItsWidgets() throws {
        let plugIns = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let widgets = try XCTUnwrap(Bundle(url: plugIns.appendingPathComponent("AquaticParkWidgets.appex")))
        for bundle in [Bundle.main, widgets] {
            let url = try XCTUnwrap(bundle.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"), bundle.bundlePath)
            let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
            XCTAssertEqual(plist["NSPrivacyTracking"] as? Bool, false)
            let apis = try XCTUnwrap(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]]).compactMap { $0["NSPrivacyAccessedAPIType"] as? String }
            XCTAssertEqual(Set(apis), ["NSPrivacyAccessedAPICategoryUserDefaults", "NSPrivacyAccessedAPICategoryFileTimestamp"])
        }
    }
}
