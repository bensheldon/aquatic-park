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

    func testAJumpLoadsEveryDayInBetween() async {
        (24...29).forEach { publish(12, $0) }
        let loaded = await store.load(through: sf(12, 29, 14))
        XCTAssertTrue(loaded)
        XCTAssertGreaterThanOrEqual(store.current.last?.t ?? .distantPast, sf(12, 29, 14))
        let gaps = zip(store.current, store.current.dropFirst()).filter { $1.t.timeIntervalSince($0.t) != 3600 }
        XCTAssertTrue(gaps.isEmpty)
    }

    func testAJumpLoadsNothingIfADayInBetweenIsMissing() async {
        [24, 25, 27, 28].forEach { publish(12, $0) }
        let before = store.current
        let loaded = await store.load(through: sf(12, 28, 14))
        XCTAssertFalse(loaded)
        XCTAssertEqual(store.current, before)
    }

    func testACanceledJumpLoadsNothing() async {
        (24...28).forEach { publish(12, $0) }
        let before = store.current, store = store!, t = sf(12, 28, 14)
        let jump = Task { await store.load(through: t) }
        jump.cancel()
        let loaded = await jump.value
        XCTAssertFalse(loaded)
        XCTAssertEqual(store.current, before)
    }

    func testAJumpWorksOfflineWithSavedDays() async {
        (24...26).forEach { publish(12, $0) }
        for (file, json) in StubServer.files { ResponseCache.store("https://example.com/v1/days/\(file)", json) }
        StubServer.files = [:]
        let loaded = await store.load(through: sf(12, 26, 14))
        XCTAssertTrue(loaded)
    }

    func testARefreshKeepsTheDaysLoadedAhead() async {
        (24...28).forEach { publish(12, $0) }
        let loaded = await store.load(through: sf(12, 28, 14)), end = store.current.last?.t
        XCTAssertTrue(loaded)
        // Now latest.json is there too, and ends on Dec 24.
        let curve = hourly(from: sf(12, 22), to: sf(12, 24, 12)) { _ in 2 }.map { ["t": ISO8601DateFormatter().string(from: $0.t), "v": $0.v] as [String: Any] }
        StubServer.files["latest.json"] = try! JSONSerialization.data(withJSONObject: ["current": ["curve": curve]])
        await store.refresh()
        XCTAssertEqual(store.current.first?.v, 2, "it refreshed")
        XCTAssertEqual(store.current.last?.t, end)
    }

    func testTheDaysToLoadCountOnTheCalendar() {
        // Daylight saving time starts on Mar 14, 2027.
        XCTAssertEqual(DayFeed.days(from: sf(3, 13, 6), through: sf(3, 16, 0)), ["2027-03-13", "2027-03-14", "2027-03-15", "2027-03-16"])
        XCTAssertEqual(DayFeed.days(from: sf(3, 13, 23), through: sf(3, 14, 5)), ["2027-03-14"], "a day file starts at noon the day before")
        XCTAssertEqual(DayFeed.days(from: sf(3, 13, 6), through: sf(3, 13, 5)), [])
    }
}
