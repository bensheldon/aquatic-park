import XCTest
@testable import AquaticPark

/// Loading the days after v1/latest.json ends. A stub server stands in for the API.
@MainActor final class DashboardStoreTests: XCTestCase {
    private let cal = Schedule.calendar
    private var store: DashboardStore!
    private var savedBase: Any?

    private func sf(_ m: Int, _ d: Int, _ h: Int = 0) -> Date { cal.date(from: DateComponents(year: m < 6 ? 2027 : 2026, month: m, day: d, hour: h))! }

    override func setUp() async throws {
        savedBase = UserDefaults.standard.object(forKey: "apiBaseURL")
        UserDefaults.standard.set("https://example.com", forKey: "apiBaseURL")
        ResponseCache.dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: ResponseCache.dir, withIntermediateDirectories: true)
        StubServer.reset()
        // Any file that a test didn't list is missing.
        StubServer.respond(404)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubServer.self]
        store = DashboardStore(session: URLSession(configuration: config))
        // What latest.json holds: the current until Dec 24, 6 am, and the cloud cover until Dec 28.
        store.current = hourly(from: sf(12, 21), to: sf(12, 24, 6)) { _ in 1 }
        store.skyCover = hourly(from: sf(12, 21), to: sf(12, 28)) { _ in 25 }
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(savedBase, forKey: "apiBaseURL")
    }

    private func hourly(from: Date, to: Date, _ v: (Date) -> Double) -> [Point] {
        stride(from: from, through: to, by: 3600).map { Point(t: $0, v: v($0)) }
    }

    /// Publishes a day's file, which runs from noon the day before to 11 am the day after.
    private func publish(_ m: Int, _ d: Int) {
        let start = sf(m, d)
        func json(_ v: Double) -> [[String: Any]] {
            hourly(from: start - 12 * 3600, to: start + 35 * 3600) { _ in v }.map { ["t": ISO8601DateFormatter().string(from: $0.t), "v": $0.v] }
        }
        let day: [String: Any] = ["current": ["curve": json(-1), "events": [Any]()], "weather": ["skyCover": json(90)]]
        StubServer.files["\(DayFeed.date(of: start)).json"] = try! JSONSerialization.data(withJSONObject: day)
    }

    func testLoadingTheNextDayKeepsTheCloudCoverOfTheDaysBefore() async throws {
        publish(12, 24)
        let before = store.skyCover, end = try XCTUnwrap(store.current.last?.t)
        // In 2026, whatever day the test runs.
        store.loadAhead(scrolledTo: end, now: sf(12, 21, 17))
        for _ in 0..<100 where store.current.last?.t == end { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertGreaterThan(try XCTUnwrap(store.current.last?.t), end, "the day loaded")
        XCTAssertTrue(store.skyCover.starts(with: before))
    }
}
