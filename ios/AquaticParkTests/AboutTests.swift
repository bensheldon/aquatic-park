import XCTest
@testable import AquaticPark

/// What the app says about its data, and what App Review looks for (ios/BEHAVIOR.md, "Data").
final class AboutTests: XCTestCase {
    func testTheNoticeSaysTheAppCantTellIfItsSafe() {
        XCTAssertTrue(About.notice.contains("can’t tell you whether it’s safe to swim"))
        XCTAssertTrue(About.notice.contains("wrong, late or missing"))
        XCTAssertTrue(About.short.contains("Check the beach first"))
    }

    func testThePrivacyPolicyAndSupportAreOnTheWebsite() {
        let site = Bundle.main.object(forInfoDictionaryKey: "APIBaseURL") as! String
        XCTAssertEqual(About.privacyURL.absoluteString, site + "/privacy")
        XCTAssertEqual(About.supportURL.absoluteString, site + "/support")
    }

    func testTheCreditsLinkToTheSourcesTerms() {
        let links = About.credits.runs.compactMap(\.link?.host)
        XCTAssertEqual(links, ["open-meteo.com", "creativecommons.org", "www.youtube.com", "policies.google.com"])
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
